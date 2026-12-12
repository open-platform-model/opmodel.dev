#!/usr/bin/env bash
# A runnable check of the proposed edits, on a throwaway copy of the tree.
# Usage: check.sh <path of an opmodel.dev checkout>
# It needs Docker and the network (the two image pulls and the npm registry).
# It writes only under a temp folder, which it removes.
set -euo pipefail

src=${1:?usage: check.sh <opmodel.dev checkout>}
here=$(cd "$(dirname "$0")" && pwd)
ZIZMOR=ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516
NODE=node:24-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# scan <dir>: the scanner from its pinned image, with no network, as the
# calling user, over a read-only mount. Prints the exit code.
scan() {
  local code=0
  docker run --rm --network none --user "$(id -u):$(id -g)" \
    --volume "$1:/repo:ro,z" --workdir /repo "$ZIZMOR" --offline --no-progress . \
    >"$tmp/scan.out" 2>&1 || code=$?
  grep -E '^(error|warning|help|info)\[' "$tmp/scan.out" | sed 's/^/    /' || true
  grep -E 'No findings|findings' "$tmp/scan.out" | tail -n 1 | sed 's/^/    /' || true
  echo "    exit $code"
}

echo "== 1. today's tree"
mkdir -p "$tmp/tree/.github"
cp -R "$src/.github/workflows" "$tmp/tree/.github/"
scan "$tmp/tree"

echo "== 2. the lockfile of the OpenSpec CLI, written by npm in the pinned Node image"
mkdir -p "$tmp/cli"
cp "$here/proposed-package.json" "$tmp/cli/package.json"
docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp --env npm_config_update_notifier=false \
  --volume "$tmp/cli:/w:z" --workdir /w "$NODE" \
  npm install --package-lock-only --ignore-scripts --no-audit --no-fund >/dev/null
echo "    packages in the lockfile: $(jq '.packages | length' "$tmp/cli/package-lock.json")"
echo "    lockfileVersion: $(jq '.lockfileVersion' "$tmp/cli/package-lock.json")"
echo "    packages with an install script: $(jq '[.packages[] | select(.hasInstallScript)] | length' "$tmp/cli/package-lock.json")"
echo "    packages with no integrity hash: $(jq '[.packages | to_entries[] | select(.key != "" and (.value.integrity | not))] | length' "$tmp/cli/package-lock.json")"
cp "$tmp/cli/package-lock.json" "$here/proposed-package-lock.json"

echo "== 3. npm ci from that lockfile, outside the tree, then the CLI runs"
mkdir -p "$tmp/install"
cp "$tmp/cli/package.json" "$tmp/cli/package-lock.json" "$tmp/install/"
docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp --env npm_config_update_notifier=false \
  --volume "$tmp/install:/w:z" --workdir /w "$NODE" \
  sh -c 'npm ci --ignore-scripts --no-audit --no-fund >/dev/null && echo "    openspec --version: $(node_modules/.bin/openspec --version)"'

echo "== 4. npm ci refuses a lockfile that does not match package.json"
mkdir -p "$tmp/mismatch"
cp "$tmp/cli/package-lock.json" "$tmp/mismatch/"
sed 's/"2.1.1"/"2.2.0"/' "$tmp/cli/package.json" > "$tmp/mismatch/package.json"
code=0
docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp --env npm_config_update_notifier=false \
  --volume "$tmp/mismatch:/w:z" --workdir /w "$NODE" \
  npm ci --ignore-scripts --no-audit --no-fund >"$tmp/mismatch.out" 2>&1 || code=$?
echo "    exit $code: $(grep -m1 -E 'npm (error|ERR!)' "$tmp/mismatch.out" | cut -c1-120)"

echo "== 5. the tree with the proposed edits"
mkdir -p "$tmp/fixed/.github/workflows"
cp "$here/proposed-pr-title.yml" "$tmp/fixed/.github/workflows/pr-title.yml"
cp "$here/proposed-site.yml" "$tmp/fixed/.github/workflows/site.yml"
cp "$here/proposed-dependabot.yml" "$tmp/fixed/.github/dependabot.yml"
scan "$tmp/fixed"

echo "== 6. fixture trees, each scanned by its own path"
fixture() { # fixture <name> <file under .github> <text>
  mkdir -p "$tmp/fx/$1/.github/$(dirname "$2")"
  printf '%s\n' "$3" > "$tmp/fx/$1/.github/$2"
  echo "  $1"
  scan "$tmp/fx/$1"
}
SHA=3d3c42e5aac5ba805825da76410c181273ba90b1
fixture dangerous-trigger workflows/bad.yml "$(printf 'name: bad\non:\n  pull_request_target:\npermissions: {}\njobs:\n  j:\n    name: j\n    runs-on: ubuntu-latest\n    steps:\n      - run: echo hi\n')"
fixture action-by-tag workflows/bad.yml "$(printf 'name: bad\non:\n  pull_request:\npermissions: {}\njobs:\n  j:\n    name: j\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@v7\n        with:\n          persist-credentials: false\n')"
fixture package-outside-lockfile workflows/bad.yml "$(printf 'name: bad\non:\n  pull_request:\npermissions: {}\njobs:\n  j:\n    name: j\n    runs-on: ubuntu-latest\n    steps:\n      - run: npm install -g --ignore-scripts left-pad@1.3.0\n')"
fixture package-from-lockfile workflows/ok.yml "$(printf 'name: ok\non:\n  pull_request:\npermissions: {}\njobs:\n  j:\n    name: j\n    runs-on: ubuntu-latest\n    steps:\n      - run: npm ci --ignore-scripts --prefix "$RUNNER_TEMP/openspec"\n')"
fixture dependabot-no-cooldown dependabot.yml "$(printf 'version: 2\nupdates:\n  - package-ecosystem: "github-actions"\n    directory: "/"\n    schedule:\n      interval: "weekly"\n')"
fixture clean workflows/ok.yml "$(printf 'name: ok\non:\n  pull_request:\npermissions: {}\njobs:\n  j:\n    name: j\n    runs-on: ubuntu-latest\n    steps:\n      - uses: actions/checkout@%s # v7.0.1\n        with:\n          persist-credentials: false\n' "$SHA")"

echo "== 7. a workflow tree nested under the root: read in a plain folder, not read in a git checkout"
mkdir -p "$tmp/fixed/.tasks/workflows-scan/testdata/bad/.github/workflows"
cp "$tmp/fx/dangerous-trigger/.github/workflows/bad.yml" "$tmp/fixed/.tasks/workflows-scan/testdata/bad/.github/workflows/bad.yml"
echo "  a plain folder"
scan "$tmp/fixed"
echo "  the same folder after git init"
git -C "$tmp/fixed" init -q
scan "$tmp/fixed"
echo "  the same folder with a .git file, as a linked worktree has"
rm -rf "$tmp/fixed/.git"
echo "gitdir: /nonexistent" > "$tmp/fixed/.git"
scan "$tmp/fixed"
