## 1. Edge build follows the newest version

Seam: `edge-config.sh` cases under `site/tests/checks/`; the edge build case of `site/scripts/test-site.sh`.

- [x] 1.1 `edge-config.sh` names the newest version and writes its `versions.conf`; cases cover numeric order and a `versions` block that names no version
- [x] 1.2 `run-in-image.sh`, `task build:edge` and the workflow's stamp check follow that name
- [x] 1.3 `task check`, `task build`, `task test:site` and `task ci:lint` green

## 2. Publish v1.1 beside v1.0

Seam: `task build` over a pull with a local cli bundle at `v1.1`.

- [ ] 2.1 `site/bundles.cue` and `site/versions.conf` add `v1.1` as the default; the fixture build gets its own `versions.conf`
- [ ] 2.2 `README.md`, `references/site-bundles.md` and `TODO.md` say there are two versions and how one is added
- [ ] 2.3 `task check`, `task build`, `task test:site`, `task qa` and `task ci:lint` green; the switcher and banner screenshots read
