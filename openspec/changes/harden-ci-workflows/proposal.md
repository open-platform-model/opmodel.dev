## Why

The first run of a workflow scanner on this repo reports two findings: the pull request title check
runs on `pull_request_target`, and the `build` job installs the OpenSpec CLI with `npm install -g`,
which pins the CLI and none of the 66 packages below it. The repo also has no Dependabot file, so
nothing proposes an update of a pinned action. The owner decided that every scanner finding is fixed
before the 1.0.0 releases, one change per repo, and that the scanner then runs on every pull request,
so that a finding cannot come back unseen. The tracker of that work is
open-platform-model/.github#38.

## What Changes

- **A workflow scan.** `task workflows:scan` runs the scanner zizmor 1.33.1 over `.github/`, from
  its official image pinned by tag and digest, with no network. Any finding fails it.
  `task workflows:scan:test` proves the scan on small failing cases and checks the files that no
  scanner rule covers. The `build` job of the `Site` workflow runs both, right after the step that
  lints the workflows.
- **The title check moves to `pull_request`.** `pr-title.yml` keeps its four event types, its
  read-only grant and its action. Only the trigger and the header comment change.
- **The OpenSpec CLI of a CI runner comes from a lockfile.** `.tasks/openspec/package.json` names
  the CLI at exactly 2.1.1, and `.tasks/openspec/package-lock.json` pins every package below it with
  its hash. The `build` job installs with `npm ci --ignore-scripts`, in a folder outside the
  checkout. `task openspec:lock` rewrites the lockfile with npm in a Node image pinned by digest, so
  npm still never runs on a developer's host. The CLI version does not change.
- **A Dependabot file.** `.github/dependabot.yml` has one entry, for GitHub Actions: weekly, with a
  seven-day cooldown. It leaves the pin of the `.github` repo alone, because that pin moves by hand
  together with `CITE_LINT_REF`.
- **No exception.** The repo has no scanner config file and no ignore comment, and a test refuses
  both. A later exception is a pull request that changes that test.
- **Docs.** `README.md` ("CI") and `AGENTS.md` (the command table) name the new tasks, the new pins
  and the new trigger.

Out of scope:

- The Node version of the `build` job (`node-version: '24'`). The scanner reports nothing for it.
- The two low findings that only the stricter levels of the scanner report on `pr-title.yml` (no
  concurrency group, a permission with no comment).
- A required check on `main`, and the default workflow token of the repo. Both are settings of the
  owner on GitHub (see Impact).
- The deploy jobs of the active change `deploy-site`.

## Before / After

**Before**

```text
.github/
  workflows/
    pr-title.yml        on: pull_request_target
    site.yml            build: npm install -g --ignore-scripts @fission-ai/openspec@2.1.1
                               task ci:lint
.tasks/
  openspec-check.sh
  openspec-check-test.sh
Taskfile.yml            vars: CITE_LINT_REF
                        tasks: ... ci:lint, openspec:check, check, check:commit
```

**After**

```text
.github/
  dependabot.yml        github-actions, weekly, cooldown 7 days, ignores open-platform-model/.github*
  workflows/
    pr-title.yml        on: pull_request
    site.yml            build: npm ci --ignore-scripts (from .tasks/openspec/, outside the checkout)
                               task ci:lint
                               task workflows:scan:test
                               task workflows:scan
.tasks/
  openspec-check.sh
  openspec-check-test.sh
  openspec/
    package.json        "@fission-ai/openspec": "2.1.1"
    package-lock.json   67 entries, each with its hash
  workflows-scan-test.sh
Taskfile.yml            vars: CITE_LINT_REF, ZIZMOR_IMAGE, NODE_IMAGE
                        tasks: ... ci:lint, workflows:scan, workflows:scan:test, openspec:lock,
                               openspec:check, check, check:commit
```

```yaml
# Taskfile.yml
vars:
  ZIZMOR_IMAGE: ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516
  NODE_IMAGE: node:24-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8
```

There is no `.github/zizmor.yml`, before or after.

## Impact

- **Files:** `.github/workflows/pr-title.yml`, `.github/workflows/site.yml` (the install step and
  the lint steps of `build`), `.github/dependabot.yml` (new), `.tasks/workflows-scan-test.sh` (new),
  `.tasks/openspec/package.json` and `package-lock.json` (new), `Taskfile.yml`, `README.md`,
  `AGENTS.md`.
- **Build inputs:** the site build gains and loses none: no file under `site/` changes. CI and the
  Taskfile gain two pinned images, the scanner and Node. The scanner image is pulled at the first
  scan, and the scan itself runs with no network.
- **Source repos:** none has to change a page, its front matter or a link.
- **Published URLs and site versions:** none. The docs versioning question of enhancement 0021 is
  not touched.
- **Security:** the change decides what the title check runs with (the workflow of the pull
  request and a read-only token, in place of the workflow of `main`), and it puts a gate on every
  later workflow edit. The design names what its checks catch and what they miss.
- **The owner's settings, not changed here:** `main` requires no check of this repo, so a red
  `Build and test` job holds the publish of the site but does not block the merge button. The
  default workflow token of the repo is read and write; both workflows set their own grant, and the
  scanner reports a workflow that sets none.
- **The active change `deploy-site`:** it adds jobs to `site.yml` and removes the Pages pieces. The
  two changes share no line. Whichever lands second rebases, and runs `task workflows:scan` on its
  own workflow edits.
- Depends on: nothing.

## User stories

- As a maintainer, I want a pull request that adds a risky workflow pattern to fail, so that a
  finding cannot come back unseen.
- As a maintainer, I want a CI runner to install the same packages of the OpenSpec CLI on every
  run, so that a new release of a package below the CLI cannot change a build.
- As a contributor, I want to run the same scan locally with one task, so that I see a finding
  before I push.

## Enhancement

None.
