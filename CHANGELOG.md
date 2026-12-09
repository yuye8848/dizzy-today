# Changelog

Curated release history for this repository. Development builds are
summarised; the frozen milestones are recorded in full.

## Release preparation — 2026-12-09

Prepared for public release together with the manuscript submission
(the repository remains private until then):

- Frozen paper assets added under `paper_assets/` (audit grid,
  step-12 validation assets, replay toolkit, replay evidence bundle).
- `FREEZE_MANIFEST_v4.1d.md` added at the repository root;
  Supplementary Table S1 (data provenance) and the data dictionary
  added under `paper_assets/`.
- This curated README and changelog; Apache-2.0 `LICENSE`;
  `RELEASE_BUILD_NOTE.md` recording the release-build decision.

## v4.1d freeze — 2026-12-03

- Tag `v4.1d-promoted-paper-freeze` on commit `47814b1`
  ("feat(v4.1): promote frozen v4.1d to production analyzeCapture;
  9/9 regression passed, Step 3d metrics identical, negatives 0/66").
  The annotated tag message records the SHA-256 of
  `FREEZE_MANIFEST_v4.1d.md` (two-way hash binding).
- Historical diagnostic tests archived in commit `62d539d`.
- Detector v4.1d itself: commit `3e84b11` (2026-12-02,
  "feat(v4.1): harmonic-aware Channel B, high-noise A-gate, and
  slow-OKN fallback A2"); `lib/iris_waveform_v4_1.dart` sha256
  `c34a0238b99f6371adda8227e42027e8348d2c7ff6a905c061e5bb05f5967454`,
  unmodified since.
- Commit `a52ecb1`: CI artifact retention reduced to 7 days for
  future runs (the build-39 artifact, uploaded earlier under the
  previous retention, is unaffected).

## v1.0 freeze — 2026-11-26

- Tag `v1.0-freeze` on commit `a3e72f5` ("build39: bump
  kAppBuild/pubspec to 39"). Version 1.0 feature set frozen.
- Bilingual README (English default, zh-CN alternate) and
  `REPRODUCIBILITY.md` / `ROADMAP.md` added on the same line
  (commits `70e4c10`, `d9aaeaa`).

## Development — 2026-11

- Builds 1–38: capture pipeline, iris waveform detectors v3
  (frozen at Step 7, commit `05999f6`, 2026-11-11; audit fixes
  frozen 2026-11-21, commit `10621a7`) and v4, three-state gated
  marking, longitudinal attack archive, visit-ready PDF report,
  education library, 11-language localisation.
