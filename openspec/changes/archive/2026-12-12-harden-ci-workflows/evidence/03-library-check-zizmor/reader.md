# Reader notes: cargo zizmor 1.33.1

Written by the session on 2026-12-12, from the sheet and from read-only calls of the GitHub API. No
separate reader agent ran.

- Flags of the sheet: none.
- Look-alike name: none found. The crate, the GitHub project `zizmorcore/zizmor` and the container
  package `ghcr.io/zizmorcore/zizmor` share the name. The package page of the image belongs to the
  org `zizmorcore`, and its version `1.33.1` (also `latest`) was pushed on 2026-11-22, the day of
  the release.
- Security reports: the project has one published advisory (2026-07-21, medium: debug logging
  prints the GitHub credentials that it was given; patched in 1.28.0). The scan of this change runs
  1.33.1, offline, with no token and no network. No `SECURITY.md` was found at the root of the
  repository or in its `.github` folder.
- Scorecard, direct dependencies: unknown on the sheet. This change runs the prebuilt image by
  digest and builds nothing from the crate.
