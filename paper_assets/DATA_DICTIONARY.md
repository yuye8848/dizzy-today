# Data Dictionary — FM3 reviewer copy

This dictionary covers the three schemas named in the manuscript's Code
availability statement — the **sidecar**, the **audit grid** and the
**step-12** schemas — plus the small auxiliary formats that travel with
them in this copy (record metadata, replay-harness results). Every
definition below is taken from the file headers themselves or from the
frozen code that writes or reads the format (file and symbol names are
given so a reviewer can re-derive each meaning). A field whose meaning
could not be established from the files or code is explicitly marked
*not documented in the source files* rather than given a guessed
definition.

Conventions used throughout:

- **u** — the detector's native displacement unit: iris-centre
  displacement normalised by the intercanthal (inner–outer canthus)
  distance of the same eye, `u = (iris − canthus midpoint) / |canthus
  distance|`, computed per axis (the vertical axis uses the horizontal
  canthus width, as in `_eyeDisp` / `iris_adapter.dart`). Dimensionless.
- **Tri-state vocabulary** (`enum TriState`, `lib/iris_waveform.dart`):
  `suspectedNystagmus` (a nystagmus-like waveform was detected),
  `notSeen` (no nystagmus detected — non-detection by this method, not
  a clinical finding), `insufficientQuality` (the record was abstained
  on quality grounds). In CSV/JSON exports the same values appear as
  plain strings.
- **Gate-reason vocabulary** (capture layer, `lib/iris_capture.dart`):
  `ok`, `lowFps` (valid frame rate below the gate line), `highNoise`
  (σ̂ above the gate line), `insufficientData`, `poorCaptureQc`. Not
  every value occurs in every file; the values attested in each file
  are listed with that file.
- **σ̂ (sigma_hat)** — the chain noise estimate: the robust standard
  deviation of the fused iris series, in u. The σ gate compares the
  larger of the two axis estimates (dual-axis max rule) against a
  per-chain line: 0.09 u for the offline (route-A) chain, 0.028 u for
  the live-stream chain (`gateSigmaLine` in `lib/iris_capture.dart`).

---

## 1. Sidecar schema — `<stamp>.wave.json`

Written by `waveSidecar()` in `lib/iris_capture.dart` (frozen source in
`repository/lib/`). One JSON object per recording: an analysis summary
plus the full per-frame landmark series, so any reported number can be
re-derived offline. The eight examples in
`assets/replay_evidence/device_sidecars/` were exported from the device
on 2026-11-25 and predate two additive keys noted below.

| Field | Type | Meaning |
|---|---|---|
| `version` | int | Sidecar format version. `1` in all files in this copy. |
| `mode` | string | Recording mode of the app session that produced the record (e.g. `baseline`; the attack-recording path writes its own mode string). |
| `source` | string | Which chain produced the analysed frames: `offline_frames` (frames extracted from the recorded video after the fact — the authoritative route-A path) or `live_stream` (the in-recording recorder). Pre-route-A sidecars have no `source` field and are live-stream by construction. |
| `extract` | object or absent | Present only when `source` is `offline_frames`: the frame-extraction report (see §1.2). Absent on live-stream sidecars. |
| `frames` | int | Number of frames in `series`. |
| `valid_h` | number (0–1) | Valid fraction of the horizontal axis: fraction of frames yielding a valid horizontal measurement (`CaptureAnalysis.validFractionH`). |
| `fps` | number | Valid frame rate of the counted frames, frames/s. Its calibre is given by `fps_basis`. |
| `fps_basis` | string | Calibre of `fps`: `median_dt` (median inter-frame gap) in sidecars written from build 21 on. Pre-build-21 sidecars carry the span-based value `(frames − 1) / span` under the same `fps` key and have no `fps_basis` field. |
| `fps_raw` | number | The raw (span-based) frame-rate estimate, frames/s, recorded alongside the valid rate. |
| `recorder` | object or absent | Live-recorder statistics when the frames came from the live recorder (see §1.3). Absent on sidecars whose frames were extracted offline. |
| `sigma_u_h` | number or null | σ̂ of the horizontal axis, in u. **Null when the detector abstained on σ** — null is deliberate: 0 would read as a measured noise floor of zero. |
| `sigma_u_v` | number or null | σ̂ of the vertical axis, in u; same null-on-abstain convention. |
| `sigma_gate` | number | The σ gate line actually applied, in u (0.09 offline chain / 0.028 live chain). Recorded so the gate outcome is exactly re-derivable from the record. |
| `gate` | string | Gate outcome (gate-reason vocabulary above). In the sidecars in this copy: `ok`. |
| `capture_qc` | string or absent | The capture-QC code the gate was given (e.g. `marginal`); makes a `poorCaptureQc` outcome re-derivable from the record alone. Absent on pre-build-26 sidecars. |
| `tri_allowed` | bool | Whether the record was allowed to carry a displayed verdict at all (the abstention switch: `false` forces the display state to abstain regardless of the raw verdict). |
| `tri_raw` | string | Raw combined two-axis verdict before the display/abstention layer (tri-state vocabulary). |
| `tri_display` | string | The verdict as displayed/stored for the user, after the gate and QC display rules are applied to `tri_raw`. |
| `channel_h` | string or absent | *Additive key, v4.1d promotion era:* which detector channel produced the suspected verdict on the horizontal axis (`none` when not suspected). Absent on the 2026-11-25 sidecars in this copy, which predate the promotion. |
| `channel_v` | string or absent | Same, for the vertical axis. |
| `beats_h` | int | Detected fast-phase beat count, horizontal axis. |
| `beats_v` | int | Detected fast-phase beat count, vertical axis. |
| `dir_h_image` | string or null | Fast-phase direction of the horizontal axis **in image coordinates** (`left` / `right`); null when no beats were detected. The anatomical direction is the mirror of the image value for the horizontal axis (see the mirror note in `waveSidecar`'s documentation in the frozen source). |
| `dir_v_image` | string or null | Fast-phase direction of the vertical axis in image coordinates (`up` / `down`); null when no beats. Vertical is not mirrored. |
| `series` | array | Per-frame landmark records, format of §1.1. |

### 1.1 Frame record — elements of `series`

Written by `frameToJson()` in `lib/iris_capture.dart`. All coordinates
are image-normalised (0–1 across the frame), or null when the landmark
was not available for that frame (e.g. during a blink).

| Field | Type | Meaning |
|---|---|---|
| `t` | int | Frame timestamp, milliseconds from the start of the analysed sequence. |
| `il` | [x, y] or null | Left-eye iris centre. |
| `ir` | [x, y] or null | Right-eye iris centre. |
| `cli` | [x, y] or null | Left eye, inner canthus. |
| `clo` | [x, y] or null | Left eye, outer canthus. |
| `cri` | [x, y] or null | Right eye, inner canthus. |
| `cro` | [x, y] or null | Right eye, outer canthus. |
| `c` | number | Landmark confidence for the frame as stored by the adapter (structural value: 1.0 when a mesh was produced, 0.0 when not). Read back as 1.0 when absent. |

### 1.2 `extract` object (offline route-A sidecars)

Produced by the route-A frame extractor and carried into the sidecar
so the achieved sampling is part of the record. Fields attested in the
sidecars in this copy:

| Field | Type | Meaning |
|---|---|---|
| `ok` | bool | Whether extraction succeeded. |
| `extracted` / `extracted_count` | int | Number of frames extracted (the two keys carry the same count). |
| `extract_ms` | int | Wall-clock extraction time, ms. |
| `infer_ms` | int | Wall-clock landmark-inference time, ms. |
| `extract_impl` | string | Extractor implementation identifier (e.g. `mediacodec_seq`). |
| `duration_ms` | int | Duration of the source video, ms. |
| `sample_fps` | number | Achieved sampling rate of the extraction, frames/s. |
| `frames_used` | int | Frames carried into the analysis. |

### 1.3 `recorder` object (live-stream sidecars)

Frame-pipeline counters of the in-recording recorder
(`recorderStats`): `received`, `submitted`, `completed` (frames
received / submitted to inference / inference completed), `no_mesh`
(frames returning no face mesh), `adapter_fail` (frames the landmark
adapter failed on). All ints.

### 1.4 Record metadata — `<stamp>.meta.json`

The record-level sidecar written next to each recording (examples in
`assets/replay_evidence/device_sidecars/`). Fields attested there:

| Field | Type | Meaning |
|---|---|---|
| `stamp` | int | Record identifier: the recording's start timestamp in epoch milliseconds; also the file-name stem. |
| `started_at` | int | Recording start, epoch milliseconds. |
| `recorded_seconds` | int | Recorded duration, s. |
| `mode` | string | Recording mode (e.g. `baseline`). |
| `recorder` | string | Who recorded (`self` in these exports). |
| `duration`, `trigger`, `symptoms`, `severity`, `remark` | — | User-entered attack-diary fields (duration text, trigger text, symptom list, severity score, free-text remark). Empty/zero in the exports in this copy. |
| `qc` | string | Capture-quality code of the record (e.g. `marginal`). |
| `video` | string | On-device path of the recording's video file. The video itself is **not** part of this copy; only the path string travels with the metadata. |
| `wave` | object | Embedded copy of the analysis summary (the same quantities as the `.wave.json` top level: `analysis_state`, `gate`, `tri_display`, `dir_h_image`, `dir_v_image`, `beats_h`, `beats_v`, `fps`, `fps_basis`, `sigma_u_h`, `sigma_u_v`, `sigma_gate`, `frames`). |

---

## 2. Audit-grid schema — `audit_grid_442.csv`

One row per synthetic grid cell: 442 data rows under one header row.
Written by `app-src/test/audit_grid_test.dart` (frozen in
`repository/test/`), which generates each cell's series synthetically
(15 s per cell), runs the frozen v3 detector (`analyzeIrisSeriesV3`)
and the capture gate (`analyzeCapture`, offline chain), and records
both the cell's generating parameters and the outcomes. Composition:
240 `nys` + 32 `nysV` + 80 `nys30` + 48 `nysComp` nystagmus cells and
42 negative cells (7 kinds × 6). The companion file
`audit_grid_442_postfix_rerun.csv` has the identical columns and
detector outcomes; only the `gate` column differs (see that field).

| Column | Type | Meaning |
|---|---|---|
| `kind` | string | Cell family: `nys` (main horizontal grid, 20 fps), `nysV` (vertical-axis subset), `nys30` (30 fps subset), `nysComp` (compressed-excursion subset, excursion drawn at the stated value and rendered at 0.35× — the MediaPipe amplitude compression measured in step 12), or a negative kind `neg_fixation`, `neg_blinkHeavy`, `neg_saccades`, `neg_pursuit03`, `neg_pursuit06`, `neg_headSway`, `neg_headDrift`. |
| `freq` | number | Programmed beat frequency of the cell's sawtooth waveform, Hz. 0 on negative cells. |
| `exc` | number | Programmed slow-phase excursion (peak-to-peak amplitude of the sawtooth), in u. 0 on negative cells. For `nysComp` cells this is the drawn value before the 0.35× rendering compression. |
| `sign` | int | Programmed fast-phase sign: +1 or −1 (0 on negative cells). |
| `axis` | string | Axis on which the waveform was programmed: `H` or `V`. |
| `sigma` | number | Programmed additive noise level of the cell, in u (the generator's σ; the realised estimate is `sigma_hat`). |
| `fps` | number | Programmed frame rate of the cell's series, frames/s (20 or 30). |
| `seed` | int | Random seed of the cell's noise realisation (7 for all nystagmus cells; 7 and 21 for the negative cells). |
| `tri_axis` | string | Detector tri-state on the programmed axis alone (tri-state vocabulary). |
| `tri_combined` | string | Detector tri-state combined over both axes. |
| `gate` | string | Capture-gate outcome under the gate constants in force when the file was written. In `audit_grid_442.csv` (the archived audit rerun): `ok` on 80 cells, `lowFps` on 362 — the span-based frame-rate calibre then in force failed those cells at the frame-rate gate. In `audit_grid_442_postfix_rerun.csv` the same cells were re-scored after the median-Δt frame-rate fix: `ok` on 435, `highNoise` on 7 (the 362 formerly-`lowFps` cells split into 355 `ok` + 7 `highNoise`); every non-gate column is identical between the two files. |
| `beats` | int | Beat count returned by the detector on the programmed axis. |
| `truth_beats` | int | Programmed beat count of the cell: round(freq × 15 s) for nystagmus cells; 0 for negatives. |
| `beat_err` | int | `beats` − `truth_beats`. |
| `dir` | string | Detector's fast-phase direction word on the programmed axis, image-frame and axis-local: `left`/`right` on H cells, `up`/`down` on V cells. Empty when no beats were detected. (In the generator's convention, H sign +1 corresponds to truth direction `left`, V sign +1 to `up`, per `audit_grid_test.dart`.) |
| `dir_ok` | 0/1 or empty | 1 when `dir` equals the cell's programmed truth direction, 0 when not; empty on cells without a truth direction (negatives). |
| `sigma_hat` | number | Realised σ̂ of the horizontal axis, in u, 4 decimal places. |
| `valid_frac` | number | Valid fraction of the programmed axis (fraction of frames with a valid measurement on that axis), 3 decimal places. |
| `sigma_hat_v` | number | Realised σ̂ of the vertical axis, in u, 4 decimal places. (Appended in the build-18 rerun; the earlier columns keep their positions across grid versions.) |
| `gate_line` | number | The σ gate line applied by `analyzeCapture` for this cell's chain, in u, 3 decimal places (0.090 in these files — the grid models the offline chain). |

---

## 3. Step-12 schema

The step-12 set is 48 synthetic end-to-end clips (15 s, 640×480):
32 positive nystagmus clips, 9 negative clips and 7 degraded clips.
Four file formats belong to it, all under `assets/step12/`.

### 3.1 Clip descriptor — `clips/<clip_id>.json`

Generation parameters of one clip, written by the clip generator
(`gen/generate_clips.py`, `gen/generate_clips_photo.py`). Fields
attested across the 48 descriptors:

| Field | Type | Meaning |
|---|---|---|
| `clip_id` | string | Clip identifier, also the file-name stem. Encodes the design: `pos_f<freq>_<le\|ri>_s<spv>_a<amp>` for positives (e.g. `pos_f1p0_le_s10_a100`), `neg_<pattern>` for negatives, `bad_<degradation>_<nys\|fixation>` for degraded clips. |
| `category` | string | `positive`, `negative` or the degraded category as generated. |
| `kind` | string | Programmed content kind (e.g. `nystagmus`, `fixation`). |
| `duration_s` | number | Clip duration, s (15.0). |
| `render_fps` | int | Frame rate at which the clip was rendered, frames/s. |
| `seed` | int | Generation seed. |
| `lighting` | string | Programmed lighting condition (e.g. `bright`, `dark`). |
| `head_motion` | string | Programmed head-motion condition (e.g. `mild`, `strong`). |
| `crf` | int | H.264 constant-rate-factor used to encode the clip (higher = stronger compression). |
| `freq_hz` | number | Programmed beat frequency, Hz (positive clips). |
| `direction` | string | Programmed fast-phase direction (`left` / `right`). |
| `spv_deg_s_nominal` | number | Nominal slow-phase velocity of the programmed waveform, degrees/s (a generation parameter of the renderer, not a measured value). |
| `amp_scale` | number | Amplitude scale applied to the programmed waveform (1.0 = full; 0.5 on the half-amplitude subset). |
| `blinks_s` | array of numbers | Programmed blink times within the clip, s. |
| `render_route` | string | Rendering route (e.g. `photo_base` — motion rendered over a still portrait). |
| `base_photo` | object | Provenance of the base portrait (a public-domain photograph; the object records its source identifier and URL as written by the generator). |

Fields specific to one clip family (degradation parameters on `bad_*`
clips) are *not documented in the source files* beyond their names in
the descriptors themselves.

### 3.2 Archived series — `series/<clip_id>.csv`

The archived frame extraction of one clip, produced by
`gen/extract_series.py` (route-A sampling mirrored from the app:
target 20 fps, at most 600 frames). One row per sampled frame.

| Column | Type | Meaning |
|---|---|---|
| `tMs` | int | Sample timestamp, ms from clip start. |
| `lx`, `ly` | number or empty | Left-eye iris position in u: `(iris − canthus midpoint) / canthus distance`, x and y components (vertical uses the horizontal canthus width). Empty when no face mesh was found for the frame. |
| `rx`, `ry` | number or empty | Same for the right eye. |

`series/_extract_meta.json` records, per clip, the sampled/found frame
counts behind the face-found rates.

### 3.3 Ground truth — `clips/<clip_id>_truth.csv`

The programmed waveform of one clip, as generated (before rendering).

| Column | Type | Meaning |
|---|---|---|
| `tMs` | int | Timestamp, ms. |
| `uH` | number | Programmed horizontal displacement at `tMs`, in u. |
| `uV` | number | Programmed vertical displacement at `tMs`, in u. |

### 3.4 Archived score — `scores/<clip_id>.json` and `scores/metrics.json`

Per-clip scores of the frozen v3 detector (commit `05999f6` era) run
over the archived series; `metrics.json` is the same per-clip objects
collected under clip-id keys. `audit_rerun_scores/` holds the same
format re-scored in the 2026-11-21 audit (detector `10621a7`).

| Field | Type | Meaning |
|---|---|---|
| `clip_id` | string | Clip identifier (§3.1). |
| `frame_count` | int | Frames scored (300 per clip). |
| `fps_valid` | number | Valid frame rate of the series, frames/s. |
| `fps_raw` | number | Raw (span-based) frame rate, frames/s. |
| `sigma_u_h` | number | σ̂ of the horizontal axis, in u. |
| `sigma_abstained` | bool | Whether the detector abstained on σ for this clip. |
| `gate_reason` | string | Capture-gate outcome (gate-reason vocabulary). |
| `tri_raw` | string | Raw combined verdict (tri-state vocabulary). |
| `tri_display` | string | Display verdict after gate/QC display rules. |
| `tri_h_raw` | string | Raw verdict of the horizontal axis alone. |
| `tri_v_raw` | string | Raw verdict of the vertical axis alone. |
| `beats_h`, `beats_v` | int | Detected beat counts per axis. |
| `dir_h`, `dir_v` | string or null | Fast-phase direction per axis (image frame); null when undetected. |
| `slow_v_h` | number or null | Slow-phase velocity estimate of the horizontal axis, in u/s; null when no slow phase was measured. |
| `valid_fraction_h` | number (0–1) | Valid fraction of the horizontal axis. |

### 3.5 Reported-result files — `leg3_step12.json`, `promo_leg3_step12.json`

Aggregate tallies behind the manuscript's step-12 results section:
per-detector-version detection counts overall (`n`, `v3Standard`,
`v4Standard` of `v3StandardTotal` positives) and by frequency
(`v3StandardByFreq` / detected counts at 1.0, 2.0, 3.5, 5.0 Hz),
direction-correct counts, degraded-clip and negative tallies, and
per-variant breakdowns (`standardByVariant`, `negFpByVariant`).
`leg3_step12.json` is the v4.1d backtest tally; `promo_leg3_step12.json`
is the same tally re-run at the promotion commit. Field names are as
written by the backtest harness; sub-fields not listed here are
*self-describing count fields of the same form* — where a name's exact
referent is not established by the file or the harness output it is
*not documented in the source files*.

---

## 4. Auxiliary format — replay-harness result (`assets/replay_evidence/step12_replay/results.json`)

Per-clip results of the offline replay harness (asset 1), keyed by
clip id. Each entry: `clip_id`; `frames_file` (path of the frame-sample
file the harness consumed — an absolute path in the original working
environment, retained as written); `dup_pairs` (duplicate frame pairs
counted by the app's own `framesIdentical`); and two blocks, `offline`
and `live`, holding the same analysis fields under the two gate lines
(σ gate 0.09 u offline / 0.028 u live). Block fields mirror §3.4 with
these differences: `sigma_u_v` and `sigma_v_abstained` are present;
`sigma_gate` is the numeric gate line applied and `sigma_gate_value`
is the σ̂ value the gate judged (the dual-axis maximum); `valid_fps`
corresponds to `fps_valid`; `beat_count` is the combined beat count
alongside `beats_h` / `beats_v`; direction fields are `dir_h_image` /
`dir_v_image` as in the sidecar (§1). `comparison.json` in the same
folder holds the three-part agreement summary of the 2026-11-22 replay
run: `A_extraction_vs_archived_series` (per-clip presence mismatches
and u-series RMSE against the archived series),
`B_score_agreement_live_line` (score agreement under the live gate
line against the archived and the audit-rerun scores), and
`C_truth_tallies` (detection tallies against ground truth);
`run_meta.txt` records the SHA-256 of the two analysis source files
the run actually executed.
