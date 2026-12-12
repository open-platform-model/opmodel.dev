# The proposed edits on a throwaway copy

Outside tool: zizmor 1.33.1 and npm 11.21.3 on Node 24.24.0, each from an image pinned by digest,
run on 2026-12-12 by `check.sh` in this folder. The script copies `.github/` of an opmodel.dev
checkout into a temp folder, works only there and removes the folder. `output.txt` is its output.
Run it again with `bash check.sh <opmodel.dev checkout>` (Docker and the network).

The `proposed-*` files are what was tried: the two workflow files with the edits, the Dependabot
file, and `package.json` with the lockfile that npm wrote for it. They are drafts for the reader.
The build writes the real files.

| Step | Result |
| --- | --- |
| 1. The scan of today's tree | exit 14: `dangerous-triggers` and `adhoc-packages` |
| 2. `npm install --package-lock-only --ignore-scripts` in the Node image, for a `package.json` that names `@fission-ai/openspec` at exactly `2.1.1` | a lockfile of version 3 with 67 entries; every package has an integrity hash; no package has an install script |
| 3. `npm ci --ignore-scripts` from that lockfile in an empty folder | `openspec --version` prints `2.1.1` |
| 4. `npm ci` with a `package.json` that names another version than the lockfile | exit 1, `EUSAGE`: npm installs nothing |
| 5. The scan of the tree with the proposed edits | exit 0, "No findings to report" |
| 6. Six small trees, each scanned by its own path | see below |
| 7. A workflow tree nested under the root | read in a plain folder (exit 14); not read after `git init`; not read with a `.git` file, as a linked worktree has |

The six trees of step 6:

| Tree | Result |
| --- | --- |
| A workflow on `pull_request_target` | exit 14, `dangerous-triggers` |
| `actions/checkout` at the tag `v7` | exit 14, `unpinned-uses` |
| A step `npm install -g --ignore-scripts left-pad@1.3.0` | exit 12, `adhoc-packages` |
| A step `npm ci --ignore-scripts --prefix "$RUNNER_TEMP/openspec"` | exit 0 |
| A `dependabot.yml` with `github-actions` and no cooldown | exit 13, `dependabot-cooldown` |
| A workflow with `actions/checkout` at a full commit SHA | exit 0 |

Facts of the tools that the design uses:

- The exit code of a scan with findings is the highest severity found: 12 low, 13 medium, 14 high.
  A scan with no finding exits 0.
- A scan of a folder reads every `.github/workflows/` tree under it when the folder is not a git
  checkout, and only the root one when it is. So the fixture trees of the scanner tests are built in
  a temp folder at test time, one tree per case, and each is scanned by its own path. No fixture
  tree with a `.github` folder is committed.
- The scan also works with the plain read-only mount that `task ci:lint` uses (`:ro`, no relabel).
  `check.sh` mounts with `:ro,z`. The plain mount was then tried on a new folder that was never
  relabelled, and the scan read it. The design uses the plain mount.
- The planned form of the task was tried with Task 3.52.0 on a scratch Taskfile:
  `task workflows:scan DIR=<absolute folder>` scans that folder, and with no `DIR` it scans the
  folder of the Taskfile. Task turns any scanner failure into its own exit code 201, so a test reads
  the output for the audit name and treats any non-zero exit as a failed scan.
- The image digest `sha256:ecd3ffe6...` is the digest of the image index of the tag `1.33.1`
  (`docker buildx imagetools inspect`), so it holds on amd64 and on arm64.
- The Node image is `node:24-bookworm-slim@sha256:115c0283a4266dd3efe6c0cd3841738842d8fd66fb8b4fd2eebbaee2ff7d27b8`
  (Node 24.24.0, npm 11.21.3), the same Node major as the `setup-node` step of the `build` job.
