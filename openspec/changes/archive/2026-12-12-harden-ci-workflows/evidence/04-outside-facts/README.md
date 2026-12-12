# Facts read outside the repository

Read on 2026-12-12 with read-only calls. Nothing here was run against GitHub with a write.

## The rules of `main`

- `main` of opmodel.dev has no classic branch protection ("Branch not protected") and no repository
  ruleset. The only rule that holds on it is the org ruleset `mention-guard`, which requires the org
  workflow `mention-guard.yml`.
- So no check of this repository is required for a merge. A red `Build and test` job does not block
  the merge button. It does block the publish: the job `pages-deploy` needs `build` and `browser`.
- The default workflow token of the repository is read and write
  (`actions/permissions/workflow`: `default_workflow_permissions: write`). Both workflows set
  `permissions:` themselves, so neither gets that default. A workflow with no `permissions:` key
  would, and the scanner reports such a workflow (`excessive-permissions`).
- The repository is public. Dependabot alerts are on (`vulnerability-alerts`: 204).

## The title check under the `pull_request` trigger

- The action (`amannn/action-semantic-pull-request` at commit `48f25628`, v6.1.1) takes the pull
  request from the event payload (`src/index.js:28`) and reads it once more with `pulls.get`
  (`:42`). Its error text at `:31` names both triggers: "This action can only be invoked in
  `pull_request_target` or `pull_request` events." It writes a commit status only for the `wip`
  option (`:142`), which this repository does not set.
- The workflow asks for `pull-requests: read` only and checks out no code.
- The README of the action says that a pull request from a fork fails under `pull_request`,
  because the token is not available. The GitHub docs say that a workflow that a fork starts
  through `pull_request` gets a read-only `GITHUB_TOKEN`, which is all that `pulls.get` needs in a
  public repository. The library change of the same road holds the quotes
  (`evidence/04-outside-facts/README.md` there).
- Under `pull_request` the workflow file comes from the merge commit of the pull request. Under
  `pull_request_target` it comes from `main`.
- Not proven by a run: a pull request from a fork after the move. None of the 66 pull requests of
  opmodel.dev came from a fork.

## The OpenSpec CLI on npm

From `https://registry.npmjs.org/@fission-ai/openspec/2.1.1`:

- 13 direct dependencies, 11 of them as a range (`^`), so `npm install -g ...@2.1.1` resolves them
  anew at each run.
- `engines.node` is `>=22.20.0`. The `build` job sets Node 24.
- No install script (`hasInstallScript` is not set).
- 2.1.1 was published on 2026-11-19. The newest version is 2.4.0 (2026-12-11). The version stays
  2.1.1: the OpenSpec version of the org moves in every repo together, with the generated skills.

## The active change `deploy-site`

Read in `openspec/changes/deploy-site/` at `origin/main` `566bd63`: 23 tasks, none ticked.

- It adds two jobs to `site.yml` (`deploy-check` and `deploy`), and in its third section removes
  the job `pages-deploy`, the two Pages steps at the end of `build` and the workflow env
  `PAGES_BASE_URL`.
- Its task 1.10 checks that its diff "changes no line of E's `build` and `browser` jobs". This
  change edits only the install step and the lint steps of `build` (today `site.yml:93-97`), and
  `pr-title.yml`. The two changes share no line.
- It brings its own Node image and lockfile for wrangler (`site/deploy/Dockerfile`,
  `site/deploy/package-lock.json`, `task deploy:lock`), with the rule "npm never runs on the host".
  This change follows the same rule for the lockfile of the OpenSpec CLI.
- Whichever change lands second runs `task workflows:scan` on its own workflow edits.

## The open pull requests

None (`gh pr list --state open`).

## The scanner release

zizmor `v1.33.1` was released on 2026-11-22 and is the newest release (GitHub API,
`releases/latest`). The container package `ghcr.io/zizmorcore/zizmor` holds the version
`sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516` with the tags `1.33.1`
and `latest`, created on the same day.

## Package files

`git ls-files` at `origin/main` `566bd63` lists no `package.json`, no `package-lock.json`, no other lockfile and
no `.npmrc`. The browser QA image fetches its one npm package as a tarball with a checksum, with no npm.
The folder `.github` holds only `workflows/`: there is no `dependabot.yml`.
