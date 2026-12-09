**Supplementary Table S1. Frozen version timeline of the detector, capture layer and build.**

| Component | Freeze | Role |
|---|---|---|
| Detector `iris_waveform_v3.dart` | `05999f6`, 2026-11-11 | Step 7 v3 freeze; produced the archived scores (step-12 `validation/scores/metrics.json`; audit grid `grid_before.csv`); acceptance 117/120 was measured on the trajectory-level sweep grid (`sweep_results_v3_2026-11-11.csv`), not on the 442-cell audit grid |
| Detector `iris_waveform_v3.dart` | `10621a7`, 2026-11-21 | Audit fixes (time-window matched filtering; fusion weights in adjudication); frozen v3 chain; final v3 results. No commits to `iris_waveform_v3.dart` after 2026-11-21. |
| Detector `iris_waveform_v4_1.dart` (v4.1d) | `3e84b11`, 2026-12-02 | Multi-channel detector (channels A1/A2/B, §2.5); sha256 `c34a0238b99f6371adda8227e42027e8348d2c7ff6a905c061e5bb05f5967454`; frozen source, unmodified since. All headline results of this paper are produced by this version. |
| `iris_capture.dart` (build 39, pre-promotion) | sha256 `700a1aeb8bd11b4ac79c9b4d86f3ea2662ba3d08243375b97bf8314af1713a27` | Capture-layer gates as frozen (pre-promotion) |
| `iris_capture.dart` (promotion wiring) | Commit `47814b19`, 2026-12-03 | Call-site wiring only (+33/−3): `analyzeIrisSeriesV3` → `analyzeIrisSeriesV41(..., V41Config.full)`; all gate lines below the call site byte-identical to the v3 wiring; sha256 `9ec039ebdafdfa607ff8c7f3a326db11fcac0588853a844f81538128f5dcdbc9` |
| Promotion tag `v4.1d-promoted-paper-freeze` | Commit `47814b19`, 2026-12-03 | Annotated tag on the promotion commit; its message records the SHA-256 of `FREEZE_MANIFEST_v4.1d.md` (two-way binding, Declarations) |
| `replay/extract_frames_closeup.py` (FE-6 module) | sha256 `2dee641a16d7ce9cec52f6756c3f437aa505371671ebd20aeb8401fb12a375d4` | Offline close-up padding module (§2.3); new file, no modification to existing code |
| App freeze tag `v1.0-freeze` | build 39, commit `a3e72f5`, 2026-11-26 | Frozen build |
| Build environment | Flutter 3.47.9; `pubspec.lock` in the repository | Build toolchain |

**Supplementary Table S1 (continued). Mapping of reported results to code version and data file.**

| Reported result | Code version | Data file |
|---|---|---|
| §3.4 envelope 111/112, direction 111/111, negatives 0/42; full-grid direction 281/282 | `3e84b11` (v4.1d) | `v4_1d_jsons/leg6_grid.json`; promotion `closing_promotion_jsons/promo_leg6_grid.json` |
| §3.4 "before the v4.1d promotion 108/112"; negatives 0/42 under v3 | `10621a7` | `audit_2026-11-21/grid_after2.csv` |
| §§3.2–3.3 A/B comparisons (median frame rate; smoothing: 108 to 75, 52/112) | `10621a7` as baseline | `ab_batch_2026-11-22/`; `grid_after2.csv` |
| §3.5 step-12: 11/32, direction 10/11, degraded 2/4, display split 13/34/1 | `3e84b11` (v4.1d) | `v4_1d_jsons/leg3_step12.json`; promotion `closing_promotion_jsons/promo_leg3_step12.json` |
| §§3.5/3.8 archived comparison: 13/36; `bad_lowfps_nys` archived suspected, 29 beats | `05999f6` | `validation/scores/metrics.json` |
| §3.6 207-beat event | detector commit not recorded | raw sidecar not on disk (§5 (viii)) |
| §3.7 OKN 4/10, direction 4/4, and the v3 revision study (background) | v4.1d `3e84b11`; revision study `10621a7` | OKN corpus `okn/corpus8_2026-11-26/`; `v4_1d_jsons/leg1_okn.json`; revision outputs `okn/revision_study/raw/out/`; Step 4 adjudication `step4_clinical_okn_closure_2026-12-02.md` |
| §3.8 replay: 47/48 against the original archive, 48/48 against the post-fix rerun | replay harness against the `05999f6` archive and the `10621a7` recomputation | `replay/evidence_step12/`; `validation/scores/` |
| §3.9 direction adjudication | build 39 application (`a3e72f5`, including the `10621a7` detector) | device records (corpus sidecars) |
| §3.10 clinical reference panel 0/13 default front end; FE-6 panel (Table 3); Polanco 1/2 | frozen v4.1d `3e84b11` (replay harness + FE-6 module) | `closing_supplementary_a6_2026-12-03.csv` (sha256 `ee8f372a148e33e789f1f2f5f1c65d5454d224d77f4a5d844e56217f7b4235e8`); `closing_supplementary_a6_2026-12-03.md`; `v4_1d_jsons/leg4_polanco.json`, `leg7_clinical.json` |
| §2.12 four-round stress test (v3 background): 0/14 display-layer; round-4 calibration 0/32 against 10/32 expected | frozen detector `10621a7` (replay harness) | `validation/polanco_2026-11-30/replay_out/results.json` and the three round `results.json` files |
| Fig 1(c) 12 beats (v4.1d count); annotation layer from the superseded Step 7 detector (05999f6), which also counted 12 | `3e84b11` (count); `05999f6` (Step 7 annotation) | `paper_figures/scripts/fig1v3_beat_extract.py`; `band_assets/fig1/fig1v3_beats.json` |
| Fig 2 | `3e84b11` | `v4_1d_jsons/leg6_grid.json` |
| Fig 3 (v4), Fig 4 | `3e84b11` (Fig 3(c) same clip, 12 beats) | `paper_figures/scripts/fig_step12_e2e_v4.R` |
| Fig 5 | v4.1d `3e84b11` (4/10 via A2); panels (a)–(c) show the v3-era boundary characterisation | OKN corpus; `v4_1d_jsons/leg1_okn.json` |
| Fig 6 | replay harness (`05999f6` archive vs `10621a7` recomputation) | `replay/evidence_step12/` |
| Table 1 note 4 envelope 111/112; negatives 0/66 | `3e84b11` | `v4_1d_jsons/leg6_grid.json`; `closing_promotion_jsons/promo_negative_aggregate_0_66.json` |
| Table 2 panel A gate parameters | v4.1d `3e84b11` + build 39 `iris_capture.dart` (sha `9ec039eb…` for the promotion wiring; capture-layer gates as frozen) | `app-src/lib/iris_waveform_v4_1.dart`; `app-src/lib/iris_capture.dart` |
| Table 4 panel B 505/1 | build 39 test tree | local full-suite run records (not CI) |
| Table 3 nine-clip panel | `3e84b11` | `closing_supplementary_a6_2026-12-03.csv` |
| Promotion regression 9/9 (all Step 3d metrics identical; FE-6 reproduction 2/2) | promotion commit `47814b19` | `closing_promotion_jsons/promo_leg*.json`; `closing_promotion_out.log` |