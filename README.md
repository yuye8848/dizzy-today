# Dizzy Today?

**English** | [简体中文](README.zh-CN.md)

An offline, account-free mobile app for recording vertigo attacks at home and keeping a long-term attack archive to show your doctor.

## What it does

- **Attack recording** — guided front-camera recording during an attack, with gyroscope data captured alongside.
- **Iris waveform + three-state marker** — after each recording, the app analyses the eye-movement signal and marks the record as *suspected nystagmus*, *not seen*, or *insufficient quality*. "Not seen" means the method did not see it in this recording — it is not a diagnosis and never rules anything out.
- **Longitudinal archive** — daily check-ins, an intraday timeline, notes and DHI scores, kept entirely on the device.
- **Visit-ready PDF report** — trends and same-scale waveform comparisons to hand to the doctor. Doctors view the archive through the patient; there are no doctor accounts or portals.
- **Safety** — a plain-language red-flag warning card, and a long-press SOS with a 20-minute safety countdown. The app never places calls automatically.
- **Education library** — 90 daily tips and 12 explainer articles in 11 languages. The app language follows the system language.

## What it is not

Not a diagnostic tool. It gives no medical, diagnostic or medication advice. All data stays on the device — pure local storage with full export/import. There are no accounts and no servers.

## Validation (summary)

The analysis chain is benchmarked offline against frozen synthetic and audit datasets; every number below traces to a frozen result file.

- Audit grid, within the frozen operating envelope (noise σ ≤ 0.03 u, ≥ 20 fps, excursion ≥ 0.05 u): detection 108/112 (96.4%), direction 256/259 (98.8%), false positives 0/42 on negative clips.
- End-to-end synthetic run: 48 clips; positives detected 10/32 (best at 1 Hz; the chain's measured ceiling is below 3.5 Hz), direction 10/10 when detected, negatives 9/9 clean.
- Conservative abstention: recordings of insufficient quality are marked "insufficient quality" instead of being judged; the raw analysis is preserved alongside for audit.
- Characterised boundary (negative result): physiologically induced optokinetic nystagmus in healthy volunteers falls outside the detector's operating envelope because of its bidirectional sign mixing (consistency 0.52–0.68 across 10 recordings, against a 0.80 gate). This is reported openly as an envelope boundary, not hidden.

A methods manuscript describing the system architecture, the signal chain and its validation is in preparation.

## Technology

Flutter single codebase (Android / iOS). On-device iris landmark tracking; analysis runs on frames extracted from the recorded video after capture; a frozen detector version ships in the app. Storage is plain local JSON files — no database, no cloud.

## Status

Version 1.0 feature set frozen (November 2026). This repository is private during development and will be made public when the manuscript is submitted.
