# Dizzy Today

An offline, account-free smartphone application for recording vertigo
attacks at home, and the frozen measurement chain evaluated in the
accompanying manuscript — a biomedical measurement and
systems-engineering feasibility study of front-camera iris tracking for
home nystagmus recording.

The app records an attack with the front camera, extracts an iris
waveform on-device, and marks each record in one of three states —
*suspected nystagmus*, *not seen*, or *insufficient quality*.
"Not seen" means not seen by this method in this recording; it is not
a diagnosis and never rules anything out. All data stays on the
device: there are no accounts and no servers, and no recording is
uploaded anywhere.

## The frozen detector (v4.1d)

All results reported in the manuscript are produced by one frozen
detector version:

- Source: `lib/iris_waveform_v4_1.dart` (detector v4.1d, commit
  `3e84b11`, 2026-12-02), promoted to the production call site in
  commit `47814b1` (2026-12-03), tagged
  `v4.1d-promoted-paper-freeze`.
- The capture layer is `lib/iris_capture.dart`; the promotion changed
  only the call-site wiring.

### Verifying the freeze

The detector is bound two ways to the freeze manifest
`FREEZE_MANIFEST_v4.1d.md` (repository root) by SHA-256:

```sh
sha256sum lib/iris_waveform_v4_1.dart
# c34a0238b99f6371adda8227e42027e8348d2c7ff6a905c061e5bb05f5967454

sha256sum FREEZE_MANIFEST_v4.1d.md
# 943c22f4c40e1412121e9b40062e9aaf591a75951d69544f9c995c7e16907611
```

The manifest (§2) records the detector hash above; the annotated tag
`v4.1d-promoted-paper-freeze` in turn records the manifest's hash in
its tag message:

```sh
git for-each-ref refs/tags/v4.1d-promoted-paper-freeze --format='%(contents)'
```

## Frozen headline results (detector v4.1d)

- Synthetic audit grid, frozen operating envelope: detection 111/112
  (99.1%), direction 111/111; whole-grid direction 281/282.
- Negative material: 0/66 false positives (audit grid 0/42, eye
  recordings 0/9, step-12 negatives 0/9, device records 0/6).
- Step-12 end-to-end synthetic validation: 11/32 detected, direction
  10/11 among detections.
- Optokinetic nystagmus (healthy-volunteer self-recordings): 4/10,
  direction 4/4.
- Clinical reference panel: the default front end returned no
  detection on 13 recordings; clinical sensitivity is not estimable
  from this material. Polanco case: 1/2.

Every number traces to a frozen result file; Supplementary Table S1
(`paper_assets/Supplementary_Table_S1.md`) maps each reported result
to its code version and data file.

## Paper assets

The validation assets named in the manuscript's Code availability
statement are under `paper_assets/`:

| Path | Contents |
|---|---|
| `paper_assets/audit_grid/` | The audit-grid result files (442 rows: the archived rerun and the post-fix rerun) and the v4.1d grid tallies behind the envelope results. |
| `paper_assets/step12/` | The step-12 validation assets: 48 synthetic clips with generation descriptors and ground-truth series, archived frame extractions, per-clip scores, generation/scoring code, the step-12 report and the result tallies. |
| `paper_assets/replay_toolkit/` | The offline isomorphic replay toolkit: frame extraction, the Dart replay harness, the driver script and the comparison tools. |
| `paper_assets/replay_evidence/` | The replay evidence bundle: the step-12 replay comparison, the A/B batch evidence, the clinical-panel replay outputs (verdict-level results and summary tables only), and the reproduced device sidecars. |
| `paper_assets/Supplementary_Table_S1.md` | The data provenance table: frozen version timeline, and the mapping of reported results to code versions and data files. |
| `paper_assets/DATA_DICTIONARY.md` | Field-by-field dictionary for the sidecar, audit-grid and step-12 schemas. |

## Data and material boundaries

Stated in the manuscript and applied to this release:

- The 207-beat event sidecar and the raw sidecars behind the n = 7
  noise readings are not on disk and cannot be supplied at any point.
- `face_landmarker.task` is an external MediaPipe artefact (Tasks
  Face Landmarker, float16 v1, mediapipe 1.2.3). It is cited by
  version and source and is not redistributed here.
- The clinical reference videos are third-party material under
  licences that do not permit redistribution; only verdict-level
  replay outputs derived from them are included.
- The first author's optokinetic-nystagmus face videos are not part
  of this release; only landmark sidecar records appear, in
  `paper_assets/replay_evidence/`.
- No patient recordings exist in this project. The only human
  recordings are the first author's self-recordings; the step-12
  clips are synthetic renders over a public-domain portrait.

## Build and release

No release build was produced for the frozen version; the only
packaged build is build 39, a debug build. See
`RELEASE_BUILD_NOTE.md` for the decision, the build's provenance and
its archived checksums.

## Licence

Apache License 2.0 — see `LICENSE`.
