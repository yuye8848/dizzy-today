# Release-build note

## Decision

No release build was produced for the frozen version of this
project. No store listing, staged rollout or production-signed
package exists. The only packaged build of the frozen application
is **build 39**, a debug build (`flutter build apk --debug`,
arm64-v8a split), and it is the build the frozen validation records
refer to.

## Build 39 — provenance

- Source commit: `a3e72f5` ("build39: bump kAppBuild/pubspec to
  39", 2026-11-26) — the same commit tagged `v1.0-freeze`.
- Built by the project's GitHub Actions workflow (run 45821452364,
  completed successfully 2026-11-26). The workflow builds on a
  clean runner from the checked-out source; the APK is signed with
  the project's dedicated keystore, which exists only in this
  repository's GitHub Actions secrets and is restored into the
  runner's temporary directory for the duration of the job. No
  keystore material is, or ever was, in this repository.

## Build 39 — artifact status (checked 2026-12-09)

- Artifact: `dizzy-today-arm64-v8a-a3e72f5` (Actions artifact
  15116799681), uploaded 2026-11-26 under the retention setting
  then in force (90 days); expires 2027-02-24. It was the only
  artifact retained in the repository's Actions storage — later
  commits reduced the retention for future runs to 7 days
  (commit `a52ecb1`, "keep build39"), which does not shorten this
  artifact's life.
- The artifact was downloaded into the project archive on
  2026-12-09 and checksummed:
  - Artifact zip: 90,703,817 bytes,
    sha256 `741d299b34431ff7dea18b4a1fd78325613f6222bf4efb0acd5c31adca1fc7ec`
  - Contained APK (`app-arm64-v8a-debug.apk`): 136,199,907 bytes,
    sha256 `c5ba259641a2d1d2c69a8529706d54c23bdea9d92270184fd6652728f7b3163b`
- The APK itself is not committed to this repository.

## Subsequent builds

Pushing the frozen v4.1d promotion line to `main` on 2026-12-09
triggered a further workflow run (run 48220990984, head commit
`47814b1`) under the workflow's normal push trigger. Any artifact
from post-freeze runs is a rebuild of frozen source for
verification purposes; build 39 remains the build of record for
the frozen validation.
