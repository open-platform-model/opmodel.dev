# Decisions

The ledger tool printed this file from questions.yaml. Do not edit it: the next print writes it again.

## Least confident

### What happens to each of the two findings that the scanner reports in opmodel.dev?

> Both are fixed: the title check moves to the pull_request trigger, and the OpenSpec CLI is installed from a committed lockfile

**Doubt:** The README of the title check action says that a pull request from a fork fails under pull_request; the GitHub docs say that the read-only token is passed, and no fork pull request has shown which holds for this repo.

### Where does a scanner exception of this repo stand?

> The repo has no exception and no scanner config file; a test refuses a config file and an ignore comment

**Doubt:** A later scanner version can report a new finding that needs an exception at once, and the rule that no config file exists then forces a test edit in the same pull request.

### Where in CI does the scan run?

> As steps of the build job of the Site workflow, right after the step that lints the workflows

**Doubt:** The main branch requires no check of this repo, so a red scan holds the publish of the site but does not block the merge button.

### How is the OpenSpec CLI of a CI runner pinned with everything below it?

> A package.json with the exact version and its package-lock.json in the repo; the runner copies both to a temp folder and runs npm ci with no install scripts; a task writes the lockfile with npm in a Node image pinned by digest

**Doubt:** The lockfile freezes the 66 packages below the CLI until a person runs the lock task; nothing proposes an update, and only Dependabot alerts watch them.

### Test seam of the workflow and config files: where do their checks go?

> Through the files as text, read by the same test script: the build job holds the two scan steps, the scanner and Node images are pinned by a digest, no scanner config file and no ignore comment exists. Catches: a removed step, a pin with no digest, a quiet exception. Misses: that GitHub runs the steps as written

**Doubt:** The checks of the workflow file read it as text with grep, so a step that is renamed or moved to another job can fail the test with no change of behaviour, or pass it from a comment.

## Product design

| Decision | Decided | By |
| --- | --- | --- |
| Which workflow scanner findings are fixed before 1.0.0? | Every finding, as one change in each repo | owner |
| Do the hardening changes add a workflow scanner to CI? | Fixes, and the scanner as a check on every pull request | owner |
| Which workflow scanner runs? | zizmor 1.33.1, the scanner of the six hardening changes of the road | agent |
| How strict is the scan that runs on a pull request? | The default level, offline, and any finding fails | agent |
| What happens to each of the two findings that the scanner reports in opmodel.dev? | Both are fixed: the title check moves to the pull_request trigger, and the OpenSpec CLI is installed from a committed lockfile | agent |
| Where does a scanner exception of this repo stand? | The repo has no exception and no scanner config file; a test refuses a config file and an ignore comment | agent |
| What does the new Dependabot file hold? | One entry for GitHub Actions, weekly, with a seven-day cooldown, which leaves the pin of the .github repo alone; no entry for npm | agent |
| What does the change leave as it is? | The Node major of the build job (24, no exact version), the two low findings of the stricter levels, the rules of the main branch and the default workflow token | agent |

### Which workflow scanner findings are fixed before 1.0.0?

> Every finding, as one change in each repo

**Why:** Owner, 2026-12-11, on the gate list of the road: "I would also do the hardening pass." The plan of the road records it as: every CI scanner fix gates the tags, one change per repo.

**Not chosen:**

- Only the findings on the release path: Findings stay open in the repos that publish the docs of the release

---

### Do the hardening changes add a workflow scanner to CI?

> Fixes, and the scanner as a check on every pull request

**Why:** recommendation: A fix that no check holds comes back.

**Not chosen:**

- Fixes only: Nothing stops a finding from coming back

---

### Which workflow scanner runs?

> zizmor 1.33.1, the scanner of the six hardening changes of the road

**Why:** The six repos of the road take one scanner, so a rule learned in one repo holds in the others. Its check sheet has no flag, and actionlint stays beside it.

**Not chosen:**

- Only actionlint, which the repo runs already: actionlint checks the syntax and the shell of a workflow; it reports neither the trigger of the title check nor the install outside a lockfile

---

### How strict is the scan that runs on a pull request?

> The default level, offline, and any finding fails

**Why:** The default level reports exactly the two real findings of today, and a scan that fails on any finding needs no list of what counts.

**Not chosen:**

- The pedantic level: It adds two low findings on the title check (no concurrency group, a permission with no comment), which the October list does not hold
- Only findings of high severity fail: The install outside a lockfile is a low finding, and it is one of the two that this change fixes

---

### What happens to each of the two findings that the scanner reports in opmodel.dev?

> Both are fixed: the title check moves to the pull_request trigger, and the OpenSpec CLI is installed from a committed lockfile

**Why:** Both have a fix that is small and that the scanner then proves on every pull request.

**Not chosen:**

- The trigger is fixed, and the install is excepted, because its version is exact and no install script runs: Eleven of the thirteen direct dependencies of the CLI are ranges, so each run resolves them anew; the owner asked for every fix

---

### Where does a scanner exception of this repo stand?

> The repo has no exception and no scanner config file; a test refuses a config file and an ignore comment

**Why:** With no exception today, the strongest rule is that none exists. A later exception must then change the test, in a pull request that shows it.

**Not chosen:**

- An empty config file .github/zizmor.yml that says that there is no exception: A file with no rule is one more file to keep, and it makes the first exception a one-line edit that no test sees

---

### What does the new Dependabot file hold?

> One entry for GitHub Actions, weekly, with a seven-day cooldown, which leaves the pin of the .github repo alone; no entry for npm

**Why:** The October list asks for the file, the actions are the only pins that Dependabot can move on its own, and the cooldown is the rule that the scanner checks.

**Not chosen:**

- The same, and an npm entry for the lockfile of the OpenSpec CLI: The CLI version moves by hand in every repo of the org together with the generated skills, so an npm entry could only propose a bump that must be refused; Dependabot alerts read the lockfile without an entry

---

### What does the change leave as it is?

> The Node major of the build job (24, no exact version), the two low findings of the stricter levels, the rules of the main branch and the default workflow token

**Why:** The change fixes what the scanner reports and what the October list holds, and names the rest for the owner.

**Not chosen:**

- It also sets an exact Node version and adds a required check: The scanner reports no finding for the Node version and the October list does not hold it; a required check and the default token are settings of the owner on GitHub, not files of the repo

---

### Critical behaviours

No behaviour of this change is marked as critical.

## Architecture design

| Decision | Decided | By |
| --- | --- | --- |
| How does the scanner reach the machine that runs it? | As its official container image, pinned by tag and digest, run with no network through docker, as task ci:lint runs actionlint | rule |
| Where in CI does the scan run? | As steps of the build job of the Site workflow, right after the step that lints the workflows | agent |
| How is the OpenSpec CLI of a CI runner pinned with everything below it? | A package.json with the exact version and its package-lock.json in the repo; the runner copies both to a temp folder and runs npm ci with no install scripts; a task writes the lockfile with npm in a Node image pinned by digest | agent |
| Test seam of the workflow scan: where do its checks go? | Through task workflows:scan, on small trees that the test script builds in a temp folder, one per rule, and on the repository itself. Catches: that a dangerous trigger, an action by tag, an install outside a lockfile and a missing cooldown each fail the scan, that a clean tree passes, and that the repository has no finding. Misses: findings that only the scanner's online audits see | agent |
| Test seam of the workflow and config files: where do their checks go? | Through the files as text, read by the same test script: the build job holds the two scan steps, the scanner and Node images are pinned by a digest, no scanner config file and no ignore comment exists. Catches: a removed step, a pin with no digest, a quiet exception. Misses: that GitHub runs the steps as written | agent |
| Test seam of the OpenSpec CLI lockfile: where do its checks go? | Through package.json and package-lock.json, read with jq by the same test script: the version is exact and equals the version that the Taskfile names, the lockfile names the same version, and every package of the lockfile has an integrity hash. Catches: a range, a lockfile out of step, a package with no hash. Misses: the install itself, which needs the network | agent |
| Test seam of what GitHub runs: what proves it? | Not proven by a test. The pull request of the change shows it once: the title check runs on the new trigger, the build job installs the CLI from the lockfile, and the two scan steps run | agent |

### How does the scanner reach the machine that runs it?

> As its official container image, pinned by tag and digest, run with no network through docker, as task ci:lint runs actionlint

**Why:** The repo rule says that every build or QA tool is pinned by version and checksum or digest in a Docker image and that no tool runs on the host. The release file with a committed checksum, which the library change uses, would put a binary on the host.

---

### Where in CI does the scan run?

> As steps of the build job of the Site workflow, right after the step that lints the workflows

**Why:** A failed step in the build job stops the publish of the site, and the scan stands beside the other workflow lint. On a pull request it shows red in the one job that every reader looks at.

**Not chosen:**

- As a job of its own: The main branch requires no check of this repo, so a job of its own would block nothing; the job that publishes the site waits only for the build job and the browser job

---

### How is the OpenSpec CLI of a CI runner pinned with everything below it?

> A package.json with the exact version and its package-lock.json in the repo; the runner copies both to a temp folder and runs npm ci with no install scripts; a task writes the lockfile with npm in a Node image pinned by digest

**Why:** The lockfile pins all 67 packages with their hashes, npm ci refuses a lockfile that does not match, and npm still never runs on a developer's host: only a CI runner and the lock task's container run it.

**Not chosen:**

- The CLI lives in a Docker image of its own, and the OpenSpec check runs in that image, locally and in CI: Every local task check would then need Docker and an image build for a check that only reads Markdown, which is more than the finding asks for
- The tarball of the CLI, fetched with curl and a checksum, as the browser image fetches its one npm package: The CLI has thirteen direct dependencies, so its tarball alone does not run

---

### Test seam of the workflow scan: where do its checks go?

> Through task workflows:scan, on small trees that the test script builds in a temp folder, one per rule, and on the repository itself. Catches: that a dangerous trigger, an action by tag, an install outside a lockfile and a missing cooldown each fail the scan, that a clean tree passes, and that the repository has no finding. Misses: findings that only the scanner's online audits see

**Why:** The task is what a person and CI run, and the repo proves each check on a failing case.

---

### Test seam of the workflow and config files: where do their checks go?

> Through the files as text, read by the same test script: the build job holds the two scan steps, the scanner and Node images are pinned by a digest, no scanner config file and no ignore comment exists. Catches: a removed step, a pin with no digest, a quiet exception. Misses: that GitHub runs the steps as written

**Why:** These are facts of files that no scanner rule covers, and the repo has no YAML tool on the host beyond grep, awk and jq.

---

### Test seam of the OpenSpec CLI lockfile: where do its checks go?

> Through package.json and package-lock.json, read with jq by the same test script: the version is exact and equals the version that the Taskfile names, the lockfile names the same version, and every package of the lockfile has an integrity hash. Catches: a range, a lockfile out of step, a package with no hash. Misses: the install itself, which needs the network

**Why:** The tests of the repo run with no network, and npm ci itself refuses a lockfile that does not match when CI runs it.

---

### Test seam of what GitHub runs: what proves it?

> Not proven by a test. The pull request of the change shows it once: the title check runs on the new trigger, the build job installs the CLI from the lockfile, and the two scan steps run

**Why:** No workflow runs before its branch is pushed, and a pull request from a fork cannot be made from this repo.

## Program design

| Decision | Decided | By |
| --- | --- | --- |
| Which tasks does the change add, and where do the pins stand? | workflows:scan and workflows:scan:test, the names of the other repos of the road, and openspec:lock; the scanner image and the Node image stand once each, as vars at the top of the Taskfile | agent |
| Where do the small trees of the scanner tests live? | Nowhere in the repo: the test script writes each tree into a temp folder at run time and scans it by its path | agent |
| Do task check and task ci run the scan? | No: the scan and its tests are steps of their own in CI and tasks of their own locally, as task ci:lint is | agent |
| Where does the CI runner install the CLI? | In a folder under the runner's temp folder, outside the checkout, with that folder's bin folder added to the path | agent |

### Which tasks does the change add, and where do the pins stand?

> workflows:scan and workflows:scan:test, the names of the other repos of the road, and openspec:lock; the scanner image and the Node image stand once each, as vars at the top of the Taskfile

**Why:** One name for one check across the repos. The pattern's third task, the install, has no place here, because the image is the install.

**Not chosen:**

- ci:scan and ci:scan:test, beside ci:lint: Each of the six repos would then name the same check differently, and a person who knows one repo would not find it in the next

---

### Where do the small trees of the scanner tests live?

> Nowhere in the repo: the test script writes each tree into a temp folder at run time and scans it by its path

**Why:** The test of the durable decisions check already builds its trees this way, and the build leaves the checkout clean.

**Not chosen:**

- As committed folders under .tasks/, as the library change keeps its trees under testdata: The scanner reads a nested workflow tree whenever the scanned folder is not a git checkout, so a committed tree would fail the scan of an exported copy of the repo; a committed .github folder with a bad workflow also invites a reader to take it for a real one

---

### Do task check and task ci run the scan?

> No: the scan and its tests are steps of their own in CI and tasks of their own locally, as task ci:lint is

**Why:** A workflow changes rarely, and the check before a commit stays as fast as it is.

**Not chosen:**

- Yes: task check runs both: task check is also the check before every commit, and it would then need Docker and an image pull for a commit that touches no workflow

---

### Where does the CI runner install the CLI?

> In a folder under the runner's temp folder, outside the checkout, with that folder's bin folder added to the path

**Why:** The checkout stays as git wrote it.

**Not chosen:**

- In place, under .tasks/openspec/node_modules: The step that checks that the build leaves the tree clean would see node_modules, and the repo rule says that node_modules is never committed, so an ignore line would be needed for a folder that should not exist

## Slices and tests

| Decision | Decided | By |
| --- | --- | --- |
| How is the change cut into slices? | Four slices: the scanner with its tests; the title check; the Dependabot file; the lockfile of the CLI, with the scan of the repository turned on | agent |
| Which gates end each section? | task check, task ci:lint and task workflows:scan:test in every section; the full site gate (task bundles:pull ci) once, in the last section | agent |

### How is the change cut into slices?

> Four slices: the scanner with its tests; the title check; the Dependabot file; the lockfile of the CLI, with the scan of the repository turned on

**Why:** The first slice crosses every layer (the Taskfile, the test script, the workflow, the docs). Each later slice closes one finding or adds one file, and starts from a scan that is red for exactly what it fixes.

**Not chosen:**

- Two slices: the scanner, then every fix at once: One commit would then hold three unrelated edits, and a scan that is red for two findings at once does not show which edit closed which

---

### Which gates end each section?

> task check, task ci:lint and task workflows:scan:test in every section; the full site gate (task bundles:pull ci) once, in the last section

**Why:** No slice changes a file under site/, so the site that a section leaves is the site it found. The last section still proves the whole gate once, as CI will.

**Not chosen:**

- The full site gate in every section, as the letter of the tasks rule says: Four Docker builds of the site, each with a pull from the network, for commits that change no file that the build reads; the earlier change that only touched CI ended its sections with task check and task ci:lint
