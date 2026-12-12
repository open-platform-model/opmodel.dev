#!/usr/bin/env bash
set -euo pipefail

# workflows-scan-test.sh: test `task workflows:scan` on small trees, and check the facts of the
# workflow and config files that no scanner rule covers. Each scan case builds one tree in a temp
# folder and states whether the scan must pass or fail, and which audit it must name. The checkout
# is only read. Needs Docker, Task, jq and the pinned scanner image.

root="$(cd "$(dirname "$0")/.." && pwd)"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
n=0
bad=0

fail() {
  echo "workflows-scan-test: FAIL $1: $2" >&2
  bad=1
}

# A full commit SHA for an action pin; the scan reads no network, so any 40 hex digits do.
sha=0123456789abcdef0123456789abcdef01234567

# scan_case <name> <pass|fail> <audit or ""> <file under the tree> <file text>
# Builds one tree holding one file, scans it, and checks the result and the audit name.
scan_case() {
  local name="$1" want="$2" audit="$3" file="$4" text="$5" dir="$tmp/case$n"
  n=$((n + 1))
  mkdir -p "$dir/$(dirname "$file")"
  printf '%s\n' "$text" > "$dir/$file"
  local got=0 out
  out="$(cd "$root" && task workflows:scan DIR="$dir" 2>&1)" || got=$?
  if [ "$want" = pass ]; then
    if [ "$got" != 0 ]; then
      fail "$name" "want a pass, the scan failed (exit $got)"
      printf '%s\n' "$out" >&2
    fi
  elif [ "$got" = 0 ]; then
    fail "$name" "want a failure naming $audit, the scan passed"
  elif ! printf '%s\n' "$out" | grep -q "$audit"; then
    fail "$name" "the scan failed but its output does not name $audit"
    printf '%s\n' "$out" >&2
  fi
}

# file_case <name> <exit status of the check: 0 holds> <message of the FAIL line>
file_case() {
  n=$((n + 1))
  if [ "$2" != 0 ]; then fail "$1" "$3"; fi
}

workflow() { # workflow <on-block> <steps>
  printf 'name: t\non:\n%s\npermissions: {}\njobs:\n  j:\n    runs-on: ubuntu-latest\n    permissions: {}\n    steps:\n%s' "$1" "$2"
}

push_on='  push:'
checkout_sha="      - uses: actions/checkout@$sha # v7
        with:
          persist-credentials: false"

scan_case "A dangerous trigger" fail dangerous-triggers .github/workflows/t.yml \
  "$(workflow '  pull_request_target:' "$checkout_sha")"
scan_case "An action by tag" fail unpinned-uses .github/workflows/t.yml \
  "$(workflow "$push_on" '      - uses: actions/checkout@v7
        with:
          persist-credentials: false')"
scan_case "An install outside a lockfile" fail adhoc-packages .github/workflows/t.yml \
  "$(workflow "$push_on" '      - run: npm install -g --ignore-scripts left-pad@1.3.0')"
scan_case "An install from a lockfile" pass "" .github/workflows/t.yml \
  "$(workflow "$push_on" '      - run: npm ci --ignore-scripts --prefix "$RUNNER_TEMP/openspec"')"
scan_case "A Dependabot entry with no cooldown" fail dependabot-cooldown .github/dependabot.yml \
  'version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"'
scan_case "A clean tree" pass "" .github/workflows/t.yml \
  "$(workflow "$push_on" "$checkout_sha")"

# No scanner config: an exception is a new config file, made with the case changed.
cfg=0
for f in zizmor.yml zizmor.yaml .github/zizmor.yml .github/zizmor.yaml; do
  if [ -e "$root/$f" ]; then cfg=1; fi
done
file_case "No scanner config" "$cfg" "the repo holds a scanner config file"

# No ignore comment under .github/.
ign=0
if [ -d "$root/.github" ] && grep -rq 'zizmor: ignore' "$root/.github"; then ign=1; fi
file_case "No ignore comment" "$ign" "a file under .github/ holds a zizmor ignore comment"

# The images are pinned: each of ZIZMOR_IMAGE and NODE_IMAGE that exists ends with a digest.
pin=0
for v in ZIZMOR_IMAGE NODE_IMAGE; do
  while IFS= read -r line; do
    if ! printf '%s\n' "$line" | grep -Eq '@sha256:[0-9a-f]{64}[[:space:]]*$'; then pin=1; fi
  done < <(grep -E "^[[:space:]]*$v:" "$root/Taskfile.yml" || true)
done
if ! grep -Eq '^[[:space:]]*ZIZMOR_IMAGE:' "$root/Taskfile.yml"; then pin=1; fi
file_case "The images are pinned" "$pin" "an image var of Taskfile.yml does not end with @sha256: and 64 hex digits"

# CI runs the scanner tests.
ci=0
grep -Eq '^[[:space:]]*run:[[:space:]]+task workflows:scan:test[[:space:]]*$' "$root/.github/workflows/site.yml" || ci=1
file_case "CI runs the scanner tests" "$ci" "site.yml has no step that runs task workflows:scan:test"

# The title check runs on pull_request with its four types and a read-only grant, and no
# non-comment line sets pull_request_target.
pt=0
pr="$root/.github/workflows/pr-title.yml"
code="$(grep -v '^[[:space:]]*#' "$pr" || true)"
types="$(printf '%s\n' "$code" | awk '
  /^on:/ { inon = 1; next }
  /^[^[:space:]]/ { inon = 0; intypes = 0 }
  inon && /^  pull_request:[[:space:]]*$/ { inpr = 1; next }
  inon && /^  [^[:space:]]/ { inpr = 0; intypes = 0 }
  inpr && /^    types:[[:space:]]*$/ { intypes = 1; next }
  inpr && /^    [^[:space:]-]/ { intypes = 0 }
  intypes && /^      - / { sub(/^      - /, ""); sub(/[[:space:]]+$/, ""); print }
' | paste -sd, -)"
[ "$types" = "opened,edited,reopened,synchronize" ] || pt=1
printf '%s\n' "$code" | grep -Eq '^permissions:[[:space:]]*$' &&
  printf '%s\n' "$code" | awk '/^permissions:/ {p=1; next} p && /^[^[:space:]]/ {p=0} p' |
    grep -Eq '^  pull-requests:[[:space:]]+read[[:space:]]*$' || pt=1
if printf '%s\n' "$code" | grep -q 'pull_request_target'; then pt=1; fi
file_case "The title check trigger" "$pt" "pr-title.yml lacks the pull_request trigger with its four types, the pull-requests: read grant, or sets pull_request_target"

# The Dependabot entry: exactly one package-ecosystem, github-actions, with a cooldown of seven
# days, and the .github repo's workflow pin ignored.
db=0
dep="$root/.github/dependabot.yml"
if [ ! -f "$dep" ]; then
  db=1
else
  dcode="$(grep -v '^[[:space:]]*#' "$dep" || true)"
  [ "$(printf '%s\n' "$dcode" | grep -c 'package-ecosystem:')" = 1 ] || db=1
  printf '%s\n' "$dcode" | grep -Eq '^[[:space:]]*-[[:space:]]+package-ecosystem:[[:space:]]+"?github-actions"?[[:space:]]*$' || db=1
  printf '%s\n' "$dcode" | grep -Eq '^[[:space:]]+default-days:[[:space:]]+7[[:space:]]*$' || db=1
  printf '%s\n' "$dcode" | grep -Eq '^[[:space:]]*-[[:space:]]+dependency-name:[[:space:]]+"?open-platform-model/\.github\*"?[[:space:]]*$' || db=1
fi
file_case "The Dependabot entry" "$db" "dependabot.yml lacks the one github-actions entry with default-days 7 and the ignore of open-platform-model/.github*"

# The CLI version is exact: package.json names one dependency, @fission-ai/openspec, at a plain
# version with no range sign, equal to the version that the message of openspec:check names and to
# the version that the "Pins" bullet of README.md names ("openspec CLI to <version>").
pkg="$root/.tasks/openspec/package.json"
lock="$root/.tasks/openspec/package-lock.json"
ver=0
want_ver="$(jq -r '.dependencies["@fission-ai/openspec"] // ""' "$pkg" 2>/dev/null || true)"
msg_ver="$(grep -E 'install the OpenSpec CLI [0-9]' "$root/Taskfile.yml" | sed -E 's/.*OpenSpec CLI ([0-9][0-9A-Za-z.+-]*).*/\1/' | head -n 1 || true)"
readme_ver="$(grep -Eo 'openspec CLI to [0-9][0-9A-Za-z.+-]*' "$root/README.md" 2>/dev/null | head -n 1 | sed -E 's/^openspec CLI to //' | sed -E 's/\.$//' || true)"
[ "$(jq -r '.dependencies | length' "$pkg" 2>/dev/null || echo 0)" = 1 ] || ver=1
printf '%s\n' "$want_ver" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$' || ver=1
[ -n "$msg_ver" ] && [ "$want_ver" = "$msg_ver" ] || ver=1
[ -n "$readme_ver" ] && [ "$want_ver" = "$readme_ver" ] || ver=1
file_case "The CLI version is exact" "$ver" "package.json does not name @fission-ai/openspec alone at a plain version equal to the version in the message of openspec:check and to the version that README.md names after \"openspec CLI to\""

# The lockfile is in step: the same version for the root dependency and for the installed package.
ls=0
[ "$(jq -r '.packages[""].dependencies["@fission-ai/openspec"] // ""' "$lock" 2>/dev/null || true)" = "$want_ver" ] || ls=1
[ "$(jq -r '.packages["node_modules/@fission-ai/openspec"].version // ""' "$lock" 2>/dev/null || true)" = "$want_ver" ] || ls=1
[ -n "$want_ver" ] || ls=1
file_case "The lockfile is in step" "$ls" "package-lock.json names another version than package.json for the root dependency or for node_modules/@fission-ai/openspec"

# Every package has a hash: every entry of packages but the root has integrity.
hs=0
[ "$(jq -r '[.packages | to_entries[] | select(.key != "" and (.value.integrity // "") == "")] | length' "$lock" 2>/dev/null || echo 1)" = 0 ] || hs=1
[ "$(jq -r '.packages | length' "$lock" 2>/dev/null || echo 0)" -gt 1 ] || hs=1
file_case "Every package has a hash" "$hs" "an entry of package-lock.json other than the root has no integrity"

# CI installs from the lockfile: npm ci --ignore-scripts, and no npm install, in a non-comment line.
site="$root/.github/workflows/site.yml"
scode="$(grep -v '^[[:space:]]*#' "$site" || true)"
li=0
printf '%s\n' "$scode" | grep -q 'npm ci --ignore-scripts' || li=1
if printf '%s\n' "$scode" | grep -q 'npm install'; then li=1; fi
file_case "CI installs from the lockfile" "$li" "site.yml lacks npm ci --ignore-scripts or holds npm install"

# CI scans the repository: a step that runs task workflows:scan, after the step of the scanner tests.
sc=0
t_line="$(grep -En '^[[:space:]]*run:[[:space:]]+task workflows:scan:test[[:space:]]*$' "$site" | head -n 1 | cut -d: -f1 || true)"
s_line="$(grep -En '^[[:space:]]*run:[[:space:]]+task workflows:scan[[:space:]]*$' "$site" | head -n 1 | cut -d: -f1 || true)"
if [ -z "$t_line" ] || [ -z "$s_line" ] || [ "$s_line" -le "$t_line" ]; then sc=1; fi
file_case "CI scans the repository" "$sc" "site.yml has no step that runs task workflows:scan after the step of the scanner tests"

if [ "$bad" = 0 ]; then
  echo "OK: workflows-scan-test.sh passes its $n cases."
fi
exit "$bad"
