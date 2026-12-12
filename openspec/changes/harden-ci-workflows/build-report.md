# Build report: harden-ci-workflows

Base: main

The repo has no specs, so no tests were written first: each slice has one code commit, made after
its "Done when" line was shown to hold. No commit carries a `Tests-For` trailer.

## Slices

| Slice | Commit | Title |
| --- | --- | --- |
| S1: The workflow scan and its tests | `8470a68` | ci: add the workflow scan and its tests |
| S2: The title check runs on pull_request | `644beba` | ci: run the title check on pull_request |
| S3: Dependabot proposes action updates after seven days | `5bd79f8` | ci: add the dependabot file for github actions |
| S4: The OpenSpec CLI comes from a lockfile, and CI scans the repository | `93a9785` | ci: install the openspec cli from a lockfile and scan the repo |

What the checks printed when each slice closed:

- S1 (shown again by the run that resumed, on the committed tree): `task workflows:scan:test`
  passes with 10 cases, `task ci:lint` exits 0, and `task workflows:scan` on the repository fails
  with exactly two findings, `dangerous-triggers` at `pr-title.yml:16` and `adhoc-packages` at
  `site.yml:94`.
- S2: `task workflows:scan:test` passes with 11 cases, `task ci:lint` and `task check` exit 0, and
  `task workflows:scan` fails with exactly one finding, `adhoc-packages` at `site.yml:94`.
- S3: `task workflows:scan:test` passes with 12 cases, `task ci:lint` and `task check` exit 0, and
  `task workflows:scan` reports nothing in `dependabot.yml` and still fails only for
  `adhoc-packages`. On a scratch copy with `default-days: 3`, the scanner tests print
  `FAIL The Dependabot entry` and exit 1.
- S4: `task workflows:scan:test` passes with 17 cases, `task workflows:scan` on the repository
  exits 0 ("No findings to report"), `task ci:lint` exits 0, and the site build gate
  `task bundles:pull ci` exits 0 (its last line: `check-two-versions: 25 passed, 0 failed`). The
  lockfile holds 66 packages below the root, each with `integrity`, and none with an install
  script.

The scanner prints "(2 suppressed)" beside each result. The count is the scanner's own: the two
findings belong to its stricter levels, which the default level does not show. The first scanner
run of the plan shows the same count, and the repo holds no scanner config and no ignore comment.

## Stops

- One stop. The first build session ended on 2026-12-12 after the code commit of S1: the account
  of the session changed, and the agent could send nothing more. The cause was not in the work.
  A second run resumed the build at S2, at the code writer step. S1 and its commit come from git.
  This report does not hold the assumptions, the bugs and the failed checks of the first run.
- The first session left uncommitted edits of S2 in the tree (`.github/workflows/pr-title.yml`,
  `.tasks/workflows-scan-test.sh`, `README.md`). The second run saved them in the stash entry
  "leftover of the stopped build" and built S2 again with a fresh writer. No file of that entry is
  in a commit.

## Assumptions of the writers

S2:

- Does a comment line count for the rule that no line sets `pull_request_target`? No: the file case
  reads the workflow with its comment lines removed, so a comment may name the trigger.
- How strict is the check of the four types? An exact match, in the order of the design: `opened`,
  `edited`, `reopened`, `synchronize`.

S3:

- Does the file case read `dependabot.yml` with its comment lines removed, as the case of S2 does?
  Yes: a commented-out entry can neither satisfy nor break the case.
- Does the durable decision land in the "Pins" bullet of `README.md` only? Yes: the design names
  that bullet alone for it, and `AGENTS.md` does not change in S3.

S4:

- Where does the case "The CLI version is exact" read the version of the `openspec:check` message?
  From the first text `install the OpenSpec CLI <version>` in `Taskfile.yml`.
- Does the case "The lockfile is in step" compare with `package.json`? Yes: the root dependency of
  the lockfile and `node_modules/@fission-ai/openspec` must both equal the version in
  `package.json`.
- Does a comment that names `npm install` fail the case "CI installs from the lockfile"? No: the
  case reads `site.yml` with its comment lines removed.
- Does `package.json` carry a `name`? No: the design lists none. npm then names the lockfile root
  after the mount folder of the lock task, `work`. The lockfile of the evidence folder differs from
  the committed one only in that name and in a root `version` line.

Two choices that the writers reported as changes and not as assumptions, and that the session saw
in the diff:

- S3: `dependabot.yml` carries the comments of the proposed file in the evidence folder. They add
  one line on the cooldown and one sentence on the ignore to the text of the design. Every key and
  value equals the design.
- S4: `AGENTS.md` gains a layout line for the new folder `.tasks/openspec/`, and the line of
  `.tasks/` names the workflow scan test. No task asks for them: the repo guide asks for a layout
  line for each new directory.

## Bugs, fix slices and leads

None. No writer listed a bug fixed or a bug left, and the build added no fix slice.

## Disputed tests and guard tests

None. The repo has no specs, so the build has no tests commit, no red check and no test lock.

## Base failures, checkout failures and changed commands

None. Every command ran as `i2c.yaml` and `tasks.md` give it. The local Task is 3.52.0, while CI
pins 3.54.0.

## Failed checks

None in the second run.

## Rules and commands

Project rules: i2c.yaml repo.rules.commit, repo.rules.release, AGENTS.md ## Text rules

Check command: `task check:commit`, exit 0 before each code commit of S2, S3 and S4

## Docs

No doc changed in the docs pass. The docs writer read the diff from `main`, `README.md`,
`AGENTS.md`, `CONTEXT.md`, `CONSTITUTION.md`, `TODO.md`, the files under `references/` and the
comments of the Taskfile and the workflows, and found each doc true and complete: the slices
landed their own docs in `README.md` and `AGENTS.md`.

## Not proven by the build

- No workflow of the branch has run on GitHub with the code commits: only the plan commits are
  pushed. The first push after the result gate shows once that the title check runs on
  `pull_request`, that the `build` job installs the CLI with `npm ci` from the lockfile, and that
  the two scan steps run.
- A pull request from a fork under the new trigger is not proven by a run, as the design says.

## Fix round

The first verify pass (base `main`, verify rules `openspec/verify.md`) reported one fault, in two
findings, and nine leads. The check command, the code review, the check for unasked work and the
task hygiene check had no finding.

### Findings

- Docs check: `README.md` ("CI", the "Pins" bullet) and the comment above `openspec:lock` in
  `Taskfile.yml` say that the scanner tests fail while the three places of the CLI version differ
  (`package.json`, the message of `openspec:check`, `README.md`). The script compared
  `package.json`, the Taskfile message and the lockfile, and never read `README.md`: with
  `README.md` changed to another version, it passed with 17 cases.
- Comparison with the design: `design.md` states the same requirement in "The lockfile of the
  OpenSpec CLI" and in the interface sheet ("the scanner tests fail while those places disagree"),
  and the code did not meet it.

Route of both: fix. They cite a written requirement that the code did not meet, so the code moved
to the requirement and no sentence was weakened. No question went to the owner.

Outcome: the case "The CLI version is exact" of `.tasks/workflows-scan-test.sh` now also reads the
version that `README.md` names after the words "openspec CLI to", and fails when it differs from
`package.json` or is missing. The script keeps its 17 cases. `README.md`, `Taskfile.yml` and the
files of the plan did not change.

One thing the owner may want to settle: the table of file cases in `design.md` gives the case as
`package.json` against the Taskfile message, and does not name `README.md`, while two sentences of
the same design do. The plan was not edited. The other way to close the findings was to narrow the
sentences of `README.md`, of the Taskfile comment and of the design to the two places, and to keep
`README.md` a place that a person updates by hand. The check reads prose of `README.md`, so a
reworded sentence there fails the scanner tests until the case follows it.

### A failed check in the round

The session checked the first writer's fix before the commit, on a scratch copy, and found one more
fault in the same case, in code of slice S4: with a Taskfile message that names no version, the
script ended with exit 1 and printed nothing, where the interface sheet promises one `FAIL` line
for each case that does not hold. Cause: a search that finds nothing ended the script under
`set -e` and `pipefail`. A second, fresh code writer guarded that line. It read the whole script
and found no other line of that kind. Eight scratch runs then each ended as they must: the
unchanged copy passes with 17 cases; a Taskfile message with no version, that line removed, a
missing `README.md`, a missing `.tasks/openspec/`, a missing `dependabot.yml`, a missing
`pr-title.yml` and a `README.md` that names 2.1.2 each exit 1 with the `FAIL` line of each case
that reads the changed file, and reach the end of the script.

Bugs fixed: that one. Bugs left: none.

### Commit of the round

- `23729fa` ci: fail the scanner tests when the readme names another cli version

Before the commit: `task workflows:scan:test` passes with 17 cases, `task workflows:scan` exits 0
with no finding, and `task ci:lint` exits 0.

### Assumption of the writers

- Which text holds the version in `README.md`? The first match of "openspec CLI to" followed by a
  version, the search text that the `## Docs` section of the design names. A sentence dot after
  the version is cut off.

### Leads of the first pass

None cites a written rule, and none was changed.

- The header comment of `.tasks/workflows-scan-test.sh` says that the script needs Docker, Task
  and the scanner image. It needs jq too, as the Taskfile comment and `README.md` say.
- The comment above `file_case` in that script names two arguments. The function takes a third
  one, the message.
- The script reads a file with its comment lines removed in three places, with the same text each
  time.
- Nothing in `task workflows:scan` refuses a relative `DIR`. Docker reads a relative name before
  the colon of a mount as a named volume, not as a folder. The docs say that `DIR` is absolute.
- `README.md` (prerequisites) names jq for the dates of the site-owned pages and the two-version
  test. The scanner tests need it too.
- `AGENTS.md` says that only the image builds and the bundle pull use the network.
  `task openspec:lock` uses it too. It is no build, test or QA step, and `task cite-lint` was an
  exception before this change.
- `CONSTITUTION.md` lists the commit types without `ci` and `build`, while `openspec/config.yaml`,
  `i2c.yaml` and the title check allow them. This is older than the change.
- The file cases of the scanner tests have no committed failing case. Scratch copies showed each
  one by hand.
- The worktree holds an empty folder `openspec/specs/` that git does not track and no commit
  holds. The repo guide says that the repo has no such folder. It was left alone.

### Rules and commands

Project rules: i2c.yaml repo.rules.commit, repo.rules.release, AGENTS.md ## Text rules

Check command: `task check:commit`, exit 0 before the commit of the round

### Answers

None. The round put no question to the owner, so it holds no record line.
