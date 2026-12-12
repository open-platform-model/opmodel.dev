# The first scanner run on today's tree

Outside tool: zizmor 1.33.1, run on 2026-12-12 from its official image
`ghcr.io/zizmorcore/zizmor:1.33.1@sha256:ecd3ffe6158de1322e05a044ed43749bee12b1dccb7e1a7859bc6ac4b2a1c516`,
on opmodel.dev at `origin/main` `566bd63`. The container had no network, ran as the calling user and
read the checkout through a read-only mount:

```sh
docker run --rm --network none --user "$(id -u):$(id -g)" --volume "$PWD:/repo:ro" --workdir /repo \
  <image> --offline --no-progress .
```

| File | Level | Result |
| --- | --- | --- |
| `regular-before.txt`, `regular-before.exit` | default | exit 14, two findings |
| `pedantic-before.txt` | `--persona pedantic` | exit 14, four findings |
| `auditor-before.txt` | `--persona auditor` | exit 14, the same four |

The two findings at the default level:

| Audit | Severity | Where |
| --- | --- | --- |
| `dangerous-triggers` | high | `.github/workflows/pr-title.yml:16`, the trigger `pull_request_target` |
| `adhoc-packages` | low | `.github/workflows/site.yml:94`, `npm install -g --ignore-scripts @fission-ai/openspec@2.1.1` |

The stricter levels add two low findings in `pr-title.yml`: `concurrency-limits` (no concurrency
group) and `undocumented-permissions` (a permission with no comment). The plan gates on the default
level, so they stay out.

The scanner reports nothing for a missing `.github/dependabot.yml`: it audits that file only when it
exists.
