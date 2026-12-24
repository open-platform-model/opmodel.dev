## Context

`site/bundles.cue` names the versions and `site/versions.conf` their display keys, and a build fails when the two differ. The templates, checks and browser QA already take any number of versions.

## Goals / Non-Goals

**Goals:** two published versions; an edge build of the newest composition.

**Non-Goals:** dropping or changing `v1.0`; a general answer to how versions map to releases.

## Decisions

- `opm` takes `"1.0"` in both versions. It has no other line, and `opm-docs` resolves a tag as written.
- `site/scripts/edge-config.sh` names its one version after the highest version of `bundles.cue` and writes `versions.conf` beside its output. `run-in-image.sh build` passes `OPM_VERSIONS_CONF` into the container, and `task build:edge` sets it. The alternative, both versions at edge, builds the same pages twice.
- The fixture site build copies `site/tests/fixtures/versions.conf` over the real one, as it does for `bundles.cue`.
- The two-version test keeps reading the real `v1.0` bundles.
- The switcher needs no change: a page a version lacks leads to its nearest parent.

## Risks / Trade-offs

- A `/latest/` bookmark to a page that `v1.1` drops returns 404 -> accepted; `/v1.0/` keeps the page.
- The `1.1` bundle does not exist before the release -> tested with a local cli bundle; merge after the release.

## Durable decisions

- How a new version is added, and that the edge build checks the newest one: `references/site-bundles.md`.
- The versions the site shows: `README.md`.
