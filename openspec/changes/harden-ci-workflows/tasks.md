# Tasks

Gates of every section: `task check`, `task ci:lint` and `task workflows:scan:test` green, and
`git status --porcelain` empty apart from the files of the section. No section changes a file under
`site/`, so the site build gate runs once, in section 4 (`task bundles:pull ci`); nothing visual
changes, so `task qa` does not apply. Docker is needed for every gate but `task check`.

## 1. The workflow scan and its tests

- [x] 1.1 In `Taskfile.yml`, add the var `ZIZMOR_IMAGE` and the tasks `workflows:scan` and `workflows:scan:test`, as the section "The scan" of `design.md` shows, beside `ci:lint` and with a comment in its form (what the task is the gate for, that it reads only and runs with no network, how extra flags pass). Verify: `task workflows:scan` on the repository fails and its output names exactly two findings, `dangerous-triggers` at `.github/workflows/pr-title.yml` and `adhoc-packages` at `.github/workflows/site.yml`.
- [x] 1.2 Write `.tasks/workflows-scan-test.sh` in the form of `.tasks/openspec-check-test.sh`, with the six scan cases of `design.md` ("The scanner tests") and the four file cases that the table gives to S1: no scanner config, no ignore comment, the images are pinned, CI runs the scanner tests. Each scan case builds its tree in a temp folder and runs `task workflows:scan DIR=<tree>`; the script removes the temp folder and leaves the checkout as it found it. Verify: with task 1.3 done, `task workflows:scan:test` prints its `OK` line with ten cases; with the `ZIZMOR_IMAGE` digest removed in a scratch copy of the repo, the case of the pinned images prints `FAIL`.
- [x] 1.3 In `.github/workflows/site.yml`, add the step "Workflow scanner tests" (`task workflows:scan:test`) to the `build` job, right after "Lint the workflows". Add no step that scans the repository yet. Verify: `task ci:lint` is green.
- [x] 1.4 Land the durable decision of the scan: in `README.md` ("CI"), a row for the scanner tests in the step table and a bullet that names the scanner, its image pin, the rule that the repo has no scanner exception and how one is made, and that the scan stands outside `task check` and `task ci`; in `AGENTS.md`, the rows `task workflows:scan` and `task workflows:scan:test` in the command table. Say that the scan of the repository joins CI when the last finding is fixed. Verify: `task check` is green.
- [x] 1.5 Run the gates of the section. Verify: all green, and `task workflows:scan` still fails with exactly the two findings of task 1.1.

## 2. The title check runs on pull_request

- [x] 2.1 In `.tasks/workflows-scan-test.sh`, add the file case of the title check trigger, as the table of `design.md` gives it to S2. Verify: `task workflows:scan:test` names the case.
- [x] 2.2 In `.github/workflows/pr-title.yml`, change the trigger to `pull_request` with the same four types, and rewrite the header comment as the section "The title check" of `design.md` says. Change nothing else in the file. Verify: `task workflows:scan` on the repository fails with exactly one finding, `adhoc-packages` at `.github/workflows/site.yml`; `task ci:lint` is green.
- [x] 2.3 Land the durable decision of the trigger: rewrite the "Pull request titles" bullet of `README.md` ("CI") for `pull_request`, with the reason. Verify: `grep -n pull_request_target README.md .github/workflows/pr-title.yml` prints at most the sentence that says why the trigger is not used.
- [x] 2.4 Run the gates of the section. Verify: all green.

## 3. Dependabot proposes action updates after seven days

- [x] 3.1 In `.tasks/workflows-scan-test.sh`, add the file case of the Dependabot entry, as the table of `design.md` gives it to S3. Verify: `task workflows:scan:test` names the case.
- [x] 3.2 Add `.github/dependabot.yml` as the section "The Dependabot file" of `design.md` shows. Verify: `task workflows:scan` on the repository names no finding in `dependabot.yml`, and still fails only for `adhoc-packages`.
- [x] 3.3 Land the durable decision of the Dependabot file: in the "Pins" bullet of `README.md` ("CI"), say that Dependabot proposes action updates weekly after a cooldown of seven days, and that it leaves the `.github` pin (moved by hand with `CITE_LINT_REF`) and npm alone. Verify: `task check` is green.
- [x] 3.4 Run the gates of the section. Verify: all green.

## 4. The OpenSpec CLI comes from a lockfile, and CI scans the repository

- [ ] 4.1 In `Taskfile.yml`, add the var `NODE_IMAGE` and the task `openspec:lock`, as the section "The lockfile of the OpenSpec CLI" of `design.md` shows, and extend the comment above `openspec:check` that says why there is no install task. Add `.tasks/openspec/package.json` with the one dependency at exactly 2.1.1, then write `.tasks/openspec/package-lock.json` with `task openspec:lock`, never with npm on the host. Verify: `jq '.packages["node_modules/@fission-ai/openspec"].version' .tasks/openspec/package-lock.json` prints `"2.1.1"`, and `git status --porcelain` shows no `node_modules`.
- [ ] 4.2 In `.tasks/workflows-scan-test.sh`, add the five file cases that the table of `design.md` gives to S4: the CLI version is exact, the lockfile is in step, every package has a hash, CI installs from the lockfile, CI scans the repository. Verify: `task workflows:scan:test` names the five cases; with the version in a scratch copy of `package.json` changed to `^2.1.1`, the case of the exact version prints `FAIL`.
- [ ] 4.3 In `.github/workflows/site.yml`, replace the run line of the step "Install openspec" with the four lines of `design.md` and a comment that says what `npm ci` guarantees, and add the step "Scan the workflows" (`task workflows:scan`) after "Workflow scanner tests". Change no other step. Verify: `task workflows:scan` on the repository exits 0, and `task ci:lint` is green.
- [ ] 4.4 Land the durable decision of the lockfile: in `README.md` ("CI"), the row "Scan the workflows" in the step table, and in the "Pins" bullet the lockfile, `task openspec:lock` and the places that a bump of the CLI touches; in `AGENTS.md`, the row `task openspec:lock` in the command table. Remove the words of section 1 that say that the scan of the repository joins CI later. Verify: `grep -n 'npm install' README.md .github/workflows/site.yml` prints nothing.
- [ ] 4.5 Run the gates of the section and the site build gate, `task bundles:pull ci`. Verify: all green, `task workflows:scan` exits 0, and `git status --porcelain` is empty after the commit of the section's files.
