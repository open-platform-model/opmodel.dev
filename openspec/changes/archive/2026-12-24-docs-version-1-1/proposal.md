## Why

The cli releases 1.1.0, its first minor after 1.0. The site shows one docs version, `v1.0`, anchored on the cli `1.0` line, so the 1.1 pages would appear nowhere.

## What Changes

- Add the site version `v1.1`, anchored on the cli `1.1` line, default and first in the switcher. `v1.0` keeps its bundles and stays beside it.
- **BREAKING**: `/` and `/latest/` go to `v1.1`, the unversioned Catalogs and Enhancements sections are mounted in `v1.1`, and only `v1.1` has "Edit this page" on site-owned pages.
- The edge build takes the name of the newest version and writes its own one-version display file, so it still builds one composition.
- The fixture site build reads its own version list, so the real list no longer decides the fixture tests.

## Before / After

**Before**

```text
site/bundles.cue     versions: "v1.0": {anchor: cli 1.0}
site/versions.conf   v1.0  weight 1  default
site/.edge/          bundles.cue (v1.0 at edge)
/  ->  /latest/  ->  /v1.0/
```

**After**

```text
site/bundles.cue     versions: "v1.1": {anchor: cli 1.1}
                     versions: "v1.0": {anchor: cli 1.0}
site/versions.conf   v1.1  weight 1  default
                     v1.0  weight 2
site/.edge/          bundles.cue (v1.1 at edge), versions.conf (v1.1)
/  ->  /latest/  ->  /v1.1/
/v1.0/  stays
```

## Impact

- Files: `site/bundles.cue`, `site/versions.conf`, `site/scripts/`, `site/tests/`, `Taskfile.yml`, `.github/workflows/site.yml`, `README.md`, `references/site-bundles.md`, `TODO.md`.
- URLs: `/v1.1/` is new, `/latest/` moves to it, `/v1.0/` is unchanged. A `/latest/` address of a page that only `v1.0` holds stops resolving.
- Source repos: none has to change.
- Depends on: the cli 1.1.0 release and its docs bundle at tag `1.1`. The pull fails until the bundle exists, so this merges after that release.
- How documentation versions map to component releases stays an open question of enhancement 0021 (how the documentation site is versioned).

## Enhancement

None.

## User stories

- As a user of cli 1.1, I want the site to open on the 1.1 docs, so that the pages match my tool.
- As a user of cli 1.0, I want the 1.0 docs to stay, so that I can keep reading them.
