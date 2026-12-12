## Context

See `proposal.md` for the reason. This section holds only what shapes the approach.

- The repo has two workflows. `pr-title.yml` checks the title of a pull request with a third-party
  action, holds `pull-requests: read` and checks out no code. `site.yml` builds, tests and publishes
  the site; its `build` job installs Task and the OpenSpec CLI, lints the workflows with
  `task ci:lint`, then runs `task ci`.
- `task ci:lint` is the model for a workflow check here: actionlint from an image pinned by tag and
  digest, run by `docker run` with no network, as the calling user, over a read-only mount of the
  repo. It is a step of its own in CI and a task of its own locally, outside `task check` and
  `task ci`.
- The repo rules: every tool is pinned by version and checksum or digest in a Docker image; `npm`
  and `node` never run on the host; a check proves itself on a failing case; a new check or task
  must solve a real problem.
- `main` requires no check of this repo. The job that publishes the site waits for `build` and
  `browser`.
- The change touches no file under `site/`. The site build gains and loses no input.

## Goals / Non-Goals

**Goals:**

- The scan of the repository reports no finding, with no exception.
- A pull request that brings a finding fails the `build` job.
- A CI runner installs the OpenSpec CLI and every package below it from committed hashes.
- A contributor runs the same scan with one task.

**Non-Goals:**

- No change of the OpenSpec CLI version, of the Task version or of the Node major of the `build`
  job.
- No scan at the stricter levels of the scanner, and no online audit.
- No required check on `main` and no change of the default workflow token: both are settings of the
  owner.
- No change to `task check`, `task check:commit` or `task ci`.

## The scan

`task workflows:scan` MUST run the scanner from its image, pinned by tag and index digest in one
Taskfile var, in the way `task ci:lint` runs actionlint:

```yaml
vars:
  # The workflow scanner (zizmor), by tag and index digest. Bump both together.
  ZIZMOR_IMAGE: ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516

tasks:
  workflows:scan:
    desc: Scan the workflows and the Dependabot file with zizmor, in a pinned image; any finding fails
    vars:
      DIR: '{{.DIR | default .ROOT_DIR}}'
    cmds:
      - docker run --rm --network none --user "$(id -u):$(id -g)" --volume "{{.DIR}}:/repo:ro" --workdir /repo {{.ZIZMOR_IMAGE}} --offline --no-progress {{.CLI_ARGS}} .

  workflows:scan:test:
    desc: Prove the workflow scan on failing cases, and check the workflow, Dependabot and lockfile facts that no scanner rule covers
    cmds:
      - bash .tasks/workflows-scan-test.sh
```

- The scan MUST run at the default level of the scanner, with `--offline`, and MUST fail on any
  finding. The task adds no flag that lowers the level or hides a finding.
- `DIR` MUST be an absolute path. Its default is the repo root.
- The repo MUST NOT hold a scanner config file (`zizmor.yml` or `zizmor.yaml`, at the root or in
  `.github/`), and no file under `.github/` MAY hold a `zizmor: ignore` comment. An exception is
  made by a pull request that adds the config file with the reason beside the rule, and changes the
  test that refuses it.
- There is no install task. `docker run` pulls the image at the first scan.

The `build` job of `site.yml` gains two steps after "Lint the workflows". The second one is added
by the last slice, when the repository has no finding left:

```yaml
      - name: Lint the workflows
        run: task ci:lint
      - name: Workflow scanner tests
        run: task workflows:scan:test
      - name: Scan the workflows
        run: task workflows:scan
```

### The scanner tests

`.tasks/workflows-scan-test.sh` is one bash script in the form of `.tasks/openspec-check-test.sh`: a
list of named cases, one `FAIL` line for each case that does not hold, exit 1 when one failed, and
one `OK` line with the count otherwise. It MUST leave the checkout as it found it.

The scan cases build one small tree each in a temp folder and scan it with
`task workflows:scan DIR=<tree>`. No tree with a `.github` folder is committed: the scanner reads a
nested workflow tree whenever the scanned folder is not a git checkout.

| Case | Tree | The scan MUST |
| --- | --- | --- |
| A dangerous trigger | a workflow on `pull_request_target` | fail, and name `dangerous-triggers` |
| An action by tag | `actions/checkout` at `v7` | fail, and name `unpinned-uses` |
| An install outside a lockfile | a step `npm install -g <package>@<version>` | fail, and name `adhoc-packages` |
| An install from a lockfile | a step `npm ci --ignore-scripts --prefix <folder>` | pass |
| A Dependabot entry with no cooldown | a `dependabot.yml` with one entry and no `cooldown` | fail, and name `dependabot-cooldown` |
| A clean tree | a workflow with an action at a full commit SHA | pass |

The file cases read files of the repo as text, with grep, awk and jq (the host tools that the repo
already needs). Each slice adds the cases of its own files:

| Case | Added by | It holds when |
| --- | --- | --- |
| No scanner config | S1 | none of the four config paths exists |
| No ignore comment | S1 | no file under `.github/` holds `zizmor: ignore` |
| The images are pinned | S1 | each of `ZIZMOR_IMAGE` and `NODE_IMAGE` in `Taskfile.yml` that exists ends with `@sha256:` and 64 hex digits |
| CI runs the scanner tests | S1 | `site.yml` holds a step that runs `task workflows:scan:test` |
| The title check trigger | S2 | `pr-title.yml` has the trigger `pull_request` with the types `opened`, `edited`, `reopened` and `synchronize`, the grant `pull-requests: read`, and no line that sets `pull_request_target` |
| The Dependabot entry | S3 | `dependabot.yml` has exactly one `package-ecosystem`, `github-actions`, with `default-days: 7`, and ignores `open-platform-model/.github*` |
| The CLI version is exact | S4 | `package.json` names one dependency, `@fission-ai/openspec`, at a plain version with no range sign, equal to the version that the message of `openspec:check` in `Taskfile.yml` names |
| The lockfile is in step | S4 | `package-lock.json` names the same version for the root dependency and for `node_modules/@fission-ai/openspec` |
| Every package has a hash | S4 | every entry of `packages` but the root has `integrity` |
| CI installs from the lockfile | S4 | `site.yml` holds `npm ci --ignore-scripts` and no `npm install` |
| CI scans the repository | S4 | `site.yml` holds a step that runs `task workflows:scan`, after the step of the scanner tests |

## The title check

`pr-title.yml` MUST run on `pull_request`, with the event types it has today. Its grant, its job and
its action stay as they are. The header comment MUST say why: the job needs no secret and no write
scope, a pull request from a fork still gets a read-only token, and the workflow file then comes
from the pull request's merge commit, so an edit of the file applies to the pull request that makes
it.

```yaml
on:
  pull_request:
    types:
      - opened
      - edited
      - reopened
      - synchronize
```

## The lockfile of the OpenSpec CLI

```text
.tasks/openspec/
  package.json         private, one dependency: "@fission-ai/openspec": "2.1.1"
  package-lock.json    lockfileVersion 3, written by task openspec:lock
```

The `build` job installs outside the checkout, so that `node_modules` never stands in the tree and
the step "The build leaves the tree clean" stays true:

```yaml
      - name: Install openspec
        run: |
          mkdir -p "$RUNNER_TEMP/openspec"
          cp .tasks/openspec/package.json .tasks/openspec/package-lock.json "$RUNNER_TEMP/openspec/"
          npm ci --ignore-scripts --prefix "$RUNNER_TEMP/openspec"
          echo "$RUNNER_TEMP/openspec/node_modules/.bin" >> "$GITHUB_PATH"
```

- `npm ci` installs exactly the packages of the lockfile, checks each against its hash, and
  refuses to install when the lockfile and `package.json` disagree.
- No install script runs (`--ignore-scripts`). No package of the lockfile has one today.
- The lockfile MUST be written only by `task openspec:lock`, never by npm on the host:

```yaml
vars:
  # The Node image that writes the lockfile of the OpenSpec CLI; the Node major of the build job.
  NODE_IMAGE: node:24-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8

tasks:
  openspec:lock:
    desc: Rewrite .tasks/openspec/package-lock.json with npm in a pinned Node image (network)
    cmds:
      - docker run --rm --user "$(id -u):$(id -g)" --env HOME=/tmp --volume "{{.ROOT_DIR}}/.tasks/openspec:/work" --workdir /work {{.NODE_IMAGE}} npm install --package-lock-only --ignore-scripts --no-audit --no-fund
```

- A bump of the CLI is: the version in `package.json`, the version in the message of
  `openspec:check`, the version in `README.md`, then `task openspec:lock`. The scanner tests fail
  while the places disagree.
- The comment in `Taskfile.yml` that says why there is no `openspec:install` task stays true and
  gains the lockfile and the lock task.

## The Dependabot file

```yaml
version: 2
updates:
  - package-ecosystem: "github-actions"
    directory: "/"
    schedule:
      interval: "weekly"
    cooldown:
      default-days: 7
    ignore:
      # site.yml calls the reusable cite-lint.yml of the .github repo at one commit, and
      # CITE_LINT_REF in the Taskfile must equal the enh-ref default of that workflow at that
      # commit. The two move together by hand.
      - dependency-name: "open-platform-model/.github*"
    commit-message:
      prefix: "ci"
```

There is no npm entry: the CLI version moves by hand in every repo of the org together with the
generated skills. Dependabot alerts read the lockfile with no entry.

## Decisions

See `decisions.md` in this folder.

## Research & Decisions

### The first scanner run

**Context**: The findings of October came from reading the workflows. Nobody had run a scanner.
**Explored**: zizmor 1.33.1 from its image on `origin/main`, at three levels:
`evidence/01-scanner-run/README.md`.
**Decision**: See `decisions.md`, "What happens to each of the two findings".
**Rationale**: The default level reports two findings, the trigger of the title check (high) and
the install outside a lockfile (low). The second one was not on the October list in this form.

### The edits on a throwaway copy

**Context**: The design rests on what the scanner and npm do with the edited files.
**Explored**: `evidence/02-fixed-tree/check.sh`, with its output and the proposed files beside it.
**Decision**: See `decisions.md`, "How is the OpenSpec CLI of a CI runner pinned" and "Where do
the small trees of the scanner tests live".
**Rationale**: With the edits the scan reports nothing. `npm ci` installs CLI 2.1.1 from the
lockfile and refuses a lockfile that does not match. The scanner reads a nested workflow tree in a
plain folder and not in a git checkout, so the test trees are built in a temp folder.

### The scanner as a new tool

**Context**: The scanner is new to the repo.
**Explored**: its public facts and the reader's notes: `evidence/03-library-check-zizmor/`.
**Decision**: See `decisions.md`, "Which workflow scanner runs".
**Rationale**: The sheet has no flag: MIT licence, no known vulnerability at 1.33.1, the newest
release, three weeks old.

### Facts of GitHub and of the other change

**Context**: Where the scan runs, and what the title check needs, depend on settings and code
outside the repo.
**Explored**: read-only API calls and the source of the title check action:
`evidence/04-outside-facts/README.md`.
**Decision**: See `decisions.md`, "Where in CI does the scan run".
**Rationale**: `main` requires no check of this repo, and the publish waits for the `build` job.
The title check action reads the pull request with one read call. The active change `deploy-site`
edits other lines of `site.yml`.

## Risks / Trade-offs

- [A pull request from a fork fails the title check under the new trigger] -> The action needs one
  read call, and GitHub gives a fork's run a read-only token. No fork pull request exists to prove
  it. If one fails, the fix is one pull request that touches only `pr-title.yml`.
- [A red scan does not block a merge] -> It holds the publish of the site. The owner can require
  `Build and test` on `main`; the proposal names the setting.
- [A new scanner version reports a new finding] -> The version moves only by an edit of
  `ZIZMOR_IMAGE`, and that pull request shows the finding before it merges.
- [The image pull fails in CI] -> The `build` job fails before the site is built, as it does today
  when the actionlint image cannot be pulled. A rerun fixes it.
- [The packages below the CLI stay frozen] -> Dependabot alerts read the lockfile, and
  `task openspec:lock` rewrites it. Nothing proposes an update without an alert.
- [The file cases read YAML as text] -> A renamed step fails the test with no change of behaviour.
  The cases name the task lines, not the step names, to keep that rare.
- [The other active change lands first] -> `deploy-site` edits other lines of `site.yml`. This
  change rebases, and then scans the new jobs too.

Behaviours of the change that bear on security: the trigger of the title check decides whether a
third-party action runs with the workflow of `main` or of the pull request; the scan decides which
workflow edits can merge with a green `build` job; the lockfile decides which packages run on a CI
runner beside the build. The flow's mark for a critical behaviour names a requirement of a spec, and
this repo's changes have no spec, so `decisions.md` carries no mark. The scanner tests cover the
three: see the seam map.

## Durable decisions

- The workflow scan, its two tasks, the rule that the repo has no scanner exception and how one is
  made, and that the scan stands outside `task check` and `task ci`: lands in `README.md` ("CI", the
  step table and a bullet) and in `AGENTS.md` (the command table).
- The lockfile of the OpenSpec CLI, `task openspec:lock`, and the places that a bump of the CLI
  touches: lands in `README.md` ("CI", the "Pins" bullet) and in `AGENTS.md` (the command table).
- The title check runs on `pull_request`, and why: lands in `README.md` ("CI", the "Pull request
  titles" bullet).
- The Dependabot file, its cooldown, and why it leaves the `.github` pin and npm alone: lands in
  `README.md` ("CI", the "Pins" bullet).

## Seam map

Settled at Architecture design.

| Part | Its tests go through | Catches | Misses | Outside systems |
| --- | --- | --- | --- | --- |
| The workflow scan | `task workflows:scan`, on trees that `.tasks/workflows-scan-test.sh` builds in a temp folder and on the repository | That a dangerous trigger, an action by tag, an install outside a lockfile and a missing cooldown each fail the scan; that a clean tree and an install from a lockfile pass; that the repository has no finding | A finding that only an online audit of the scanner sees | The scanner: the real image, with no network. Docker: the real thing |
| The workflow and config files | The files as text, read by `.tasks/workflows-scan-test.sh` with grep and awk | A scan step that is gone from the `build` job; an image with no digest; a scanner config file or an ignore comment; a title check on another trigger or with another grant; a Dependabot entry with no cooldown | That GitHub runs the steps as written | None |
| The OpenSpec CLI lockfile | `package.json` and `package-lock.json`, read by `.tasks/workflows-scan-test.sh` with jq | A version that is a range; a lockfile or a Taskfile message that names another version; a package with no hash; an `npm install` in the workflow | The install itself, which needs the network: `npm ci` on the CI runner refuses a lockfile that does not match | None |
| What GitHub runs | Not proven by a test | Nothing. The pull request of the change shows once that the title check runs on the new trigger, that the `build` job installs the CLI from the lockfile and that the two scan steps run | No workflow runs before its branch is pushed, and a pull request from a fork cannot be made from this repo | GitHub Actions: the real thing, once |

## Interface sheet

Settled at Program design.

### The workflow scan

Names that a caller uses:

- `task workflows:scan [DIR=<absolute folder>] [-- <scanner flags>]`
- `task workflows:scan:test`

What a caller must know:

- `workflows:scan` reads the workflows and the Dependabot file under `DIR`, by default the repo
  root. It writes nothing.
- It exits 0 when the scanner reports no finding. It exits non-zero on any finding, and the output
  names the audit, the file and the line of each one.
- It needs Docker. The first run pulls the scanner image, which needs the network. The scan itself
  runs with no network.
- `workflows:scan:test` exits 0 and prints one `OK` line with the count of its cases. It exits 1
  and prints one `FAIL <case>` line for each case that does not hold. It needs Docker and jq.
- Errors: a Docker daemon that does not run, or an image that cannot be pulled, fails both tasks
  with Docker's own message.

What the part hides: the name and the flags of the scanner, the mount, and how a test tree is built.

### The workflow and config files

Names that a caller uses:

- `.github/workflows/pr-title.yml`: the trigger `pull_request`.
- `.github/dependabot.yml`: the one entry `github-actions`.
- The steps "Workflow scanner tests" and "Scan the workflows" of the `build` job in
  `.github/workflows/site.yml`.

What a caller must know:

- The title check of a pull request runs the copy of `pr-title.yml` that the pull request holds.
- Dependabot proposes an action update seven days after its release at the earliest, once a week,
  under the title prefix `ci`. It proposes no update of the `.github` repo's workflow pin.
- A finding in a pull request fails the `build` job at the step "Scan the workflows".
- An exception to a scanner rule is a new file `.github/zizmor.yml` with the reason, in a pull
  request that also changes the case "No scanner config" of the scanner tests.

What the part hides: nothing else. The files are the interface.

### The OpenSpec CLI lockfile

Names that a caller uses:

- `task openspec:lock`
- `.tasks/openspec/package.json` and `.tasks/openspec/package-lock.json`

What a caller must know:

- `openspec:lock` rewrites the lockfile from `package.json`, with npm in the pinned Node image. It
  needs Docker and the network. It installs nothing.
- The version in `package.json` is exact. A bump changes it together with the version in the
  message of `openspec:check` and in `README.md`, then runs `openspec:lock`.
- Errors: the scanner tests fail while those places disagree, and `npm ci` on a CI runner fails
  when the lockfile does not match `package.json`.
- A developer's own `openspec` is still installed outside the repo, as before.

What the part hides: the Node image and the npm flags.

## Libraries

Settled at Program design.

- cargo `zizmor` 1.33.1, new, `evidence/03-library-check-zizmor/sheet.md`. The repo runs its
  official container image `ghcr.io/zizmorcore/zizmor:1.33.1` by digest and builds nothing from the
  crate.
- npm `@fission-ai/openspec` 2.1.1, known: the version does not change. The lockfile newly pins the
  66 packages below it at the versions that npm resolved on 2026-12-12; they were not checked one
  by one.
- The Docker image `node:24-bookworm-slim`, by digest, new: not checked, because the check reads no
  container registry. It runs only in `task openspec:lock`.

## Docs

Settled at Slices and tests.

### New

- A reader must learn that `task workflows:scan` scans the workflows with a pinned scanner, that
  `task workflows:scan:test` proves it, and that both are steps of the `build` job: `README.md`
  ("CI", the step table) and `AGENTS.md` (the command table).
- A reader must learn that the repo has no scanner exception, and how one is made: `README.md`
  ("CI").
- A reader must learn that a CI runner installs the OpenSpec CLI from `.tasks/openspec/`, that
  `task openspec:lock` rewrites the lockfile, and which places a bump touches: `README.md` ("CI",
  "Pins") and `AGENTS.md` (the command table).
- A reader must learn that Dependabot proposes action updates after seven days and leaves the
  `.github` pin alone: `README.md` ("CI", "Pins").

### Changed

- The trigger of the title check. Search the docs for `pull_request_target` and
  `reads the workflow from`.
- How CI pins the OpenSpec CLI. Search the docs for `openspec CLI to` and `npm install`.
- The comment on the missing install task. Search `Taskfile.yml` for `No openspec:install task`.

### Retired

none

### Removed

none

## Slices

### S1: The workflow scan and its tests

Delivers: A dangerous trigger fails the scan; An action by tag fails the scan; An install outside a lockfile fails the scan; An install from a lockfile passes the scan; A Dependabot entry with no cooldown fails the scan; A clean tree passes the scan; The repo has no scanner config and no ignore comment; The scanner image is pinned by a digest; The build job runs the scanner tests
Seam: The workflow scan; The workflow and config files
May affect: none
Depends on: none
Done when: `task workflows:scan:test` passes, `task ci:lint` passes, and `task workflows:scan` on the repository fails with exactly two findings, `dangerous-triggers` in `pr-title.yml` and `adhoc-packages` in `site.yml`; a contributor can run the scan with that one task.
Evidence: evidence/01-scanner-run/README.md (outside tool: the findings of the scanner on today's tree); evidence/02-fixed-tree/README.md (outside tool: the six small trees, and that a nested tree is read only outside a git checkout)

### S2: The title check runs on pull_request

Delivers: The title check has the trigger pull_request, its four types and its read-only grant; The repository has no dangerous trigger
Seam: The workflow scan; The workflow and config files; What GitHub runs
May affect: none
Depends on: S1
Done when: `task workflows:scan:test` passes with the case of the title check, and `task workflows:scan` on the repository fails with exactly one finding, `adhoc-packages` in `site.yml`.
Evidence: evidence/04-outside-facts/README.md (what the title check action reads, and the token of a fork's run); evidence/02-fixed-tree/README.md (outside tool: the scan of the edited file)

### S3: Dependabot proposes action updates after seven days

Delivers: The Dependabot file has one entry, for GitHub Actions, with a cooldown of seven days; It leaves the pin of the .github repo alone
Seam: The workflow scan; The workflow and config files
May affect: none
Depends on: S1; S2
Done when: `task workflows:scan:test` passes with the case of the Dependabot entry, and `task workflows:scan` on the repository reports no finding in `dependabot.yml`.
Evidence: evidence/02-fixed-tree/README.md (outside tool: the scan of the proposed Dependabot file)

### S4: The OpenSpec CLI comes from a lockfile, and CI scans the repository

Delivers: The CLI version is exact and the same in every place; The lockfile is in step and every package has a hash; The build job installs the CLI from the lockfile; The repository has no finding; The build job scans the repository
Seam: The workflow scan; The workflow and config files; The OpenSpec CLI lockfile; What GitHub runs
May affect: none
Depends on: S1; S2; S3
Done when: `task workflows:scan` passes on the repository, `task workflows:scan:test` passes with the lockfile cases and the case that CI scans the repository, and `task bundles:pull ci` passes; a pull request with a new finding then fails the `build` job, and every run of that job installs the same packages of the CLI.
Evidence: evidence/02-fixed-tree/README.md (outside tool: the lockfile that npm writes, `npm ci` from it, and the scan of the edited tree)
