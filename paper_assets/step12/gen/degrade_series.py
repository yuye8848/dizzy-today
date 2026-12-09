#!/usr/bin/env python3
"""Audit round 2026-11-21: route-A chain degradation ladder.

The step-12 chain was: synthetic mp4 -> plan-sampled frames ->
MediaPipe. The DEVICE route-A chain is longer: camera mp4 (H.264)
-> decoder frame -> JPEG (quality 85, MainActivity.kt) -> Dart
JPEG decode -> NV21 -> FaceMesh. This script inserts the missing
links into the offline chain, one rung at a time, and measures the
fused-series noise sigma (same MAD estimator as the Dart detector)
per rung, so the degradation strength can be anchored against the
real-device observation (build17 sigma diagnosis: route-A fused
series frame-step ~0.0774 u vs live stream ~0.0100 u, ratio ~7.7x;
real baseline recording sigmaHat 0.0811 u).

Rungs:
  clean : frames straight from the clip (step-12 baseline)
  j95   : JPEG round-trip quality 95
  j85   : JPEG round-trip quality 85  (the shipped device setting)
  j75   : JPEG round-trip quality 75
  t33j85: frames re-encoded to mp4 (libx264 CRF 33, "camera-like"
          transcode), re-extracted, then JPEG 85 round-trip

Output: one series CSV per (clip, rung) in --out/<rung>/, plus a
summary JSON with per-rung found rate and fused sigma-hat (H axis,
mirroring lib/iris_waveform_v3.dart _sigmaFromDiffs incl. its
<3-diff fallback of 0.02 and the 0.004 clamp, so numbers are
comparable to what the shipped detector would report).
"""
import argparse, csv, glob, json, os, sys

import cv2
import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from extract_series import MeshRunner, eye_u, plan_samples


def grab_frames(mp4):
    cap = cv2.VideoCapture(mp4)
    if not cap.isOpened():
        raise RuntimeError(f'cannot open {mp4}')
    n_frames = cap.get(cv2.CAP_PROP_FRAME_COUNT)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    duration_ms = int(n_frames / fps * 1000)
    times = plan_samples(duration_ms)
    frames = []
    for t in times:
        cap.set(cv2.CAP_PROP_POS_MSEC, t)
        ok, frame = cap.read()
        frames.append(frame if ok else None)
    cap.release()
    return frames, times, duration_ms


def jpeg_roundtrip(frame, q):
    ok, buf = cv2.imencode('.jpg', frame, [cv2.IMWRITE_JPEG_QUALITY, q])
    if not ok:
        return None
    return cv2.imdecode(buf, cv2.IMREAD_COLOR)


def transcode_frames(frames, fps, crf, tmp_path):
    import imageio.v2 as imageio
    rgb = [cv2.cvtColor(f, cv2.COLOR_BGR2RGB) if f is not None else None
           for f in frames]
    # Drop None frames for the transcode (rare); keep index map.
    keep = [i for i, f in enumerate(rgb) if f is not None]
    writer = imageio.get_writer(
        tmp_path, fps=int(round(fps)), codec='libx264', quality=None,
        output_params=['-crf', str(crf), '-pix_fmt', 'yuv420p'])
    for i in keep:
        writer.append_data(rgb[i])
    writer.close()
    cap = cv2.VideoCapture(tmp_path)
    out = [None] * len(frames)
    idx = 0
    while True:
        ok, fr = cap.read()
        if not ok or idx >= len(keep):
            break
        out[keep[idx]] = fr
        idx += 1
    cap.release()
    return out


def sigma_hat(rows):
    """Mirror of the Dart fused-series MAD sigma (H axis)."""
    fused = []
    for (t, lx, ly, rx, ry) in rows:
        vals = [v for v in (lx, rx) if v is not None]
        fused.append((t, sum(vals) / len(vals) if vals else None))
    diffs = []
    prev = None
    for (t, v) in fused:
        if v is not None and prev is not None and t - prev[0] <= 80:
            diffs.append(v - prev[1])
        if v is not None:
            prev = (t, v)
    if len(diffs) < 3:
        return 0.02, len(diffs)
    d = np.array(diffs)
    med = np.median(d)
    mad = np.median(np.abs(d - med))
    return max(1.4826 * mad / np.sqrt(2), 0.004), len(diffs)


def series_for_frames(frames, times, runner):
    rows = []
    found = 0
    for frame, t in zip(frames, times):
        lm = None
        if frame is not None:
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            try:
                lm = runner.run(rgb)
            except Exception:
                lm = None
        if lm is not None and len(lm) >= 478:
            found += 1
            lu, ru = eye_u(lm, 'L'), eye_u(lm, 'R')
            rows.append((t,
                         None if lu is None else lu[0],
                         None if lu is None else lu[1],
                         None if ru is None else ru[0],
                         None if ru is None else ru[1]))
        else:
            rows.append((t, None, None, None, None))
    return rows, found


def write_csv(rows, path):
    with open(path, 'w', newline='') as fh:
        w = csv.writer(fh)
        w.writerow(['tMs', 'lx', 'ly', 'rx', 'ry'])
        for (t, lx, ly, rx, ry) in rows:
            w.writerow([t] + ['' if v is None else f'{v:.5f}'
                              for v in (lx, ly, rx, ry)])


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--clips', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--model', required=True)
    ap.add_argument('--only', default=None)
    args = ap.parse_args()
    runner = MeshRunner(args.model)
    summary = {}
    for mp4 in sorted(glob.glob(os.path.join(args.clips, '*.mp4'))):
        cid = os.path.splitext(os.path.basename(mp4))[0]
        if args.only and cid not in args.only.split(','):
            continue
        frames, times, duration_ms = grab_frames(mp4)
        src_fps = 30.0
        rungs = {}
        rungs['clean'] = frames
        for q in (95, 85, 75):
            rungs[f'j{q}'] = [
                jpeg_roundtrip(f, q) if f is not None else None
                for f in frames]
        tmp = f'/tmp/deg_{cid}.mp4'
        tc = transcode_frames(frames, src_fps, 33, tmp)
        rungs['t33j85'] = [
            jpeg_roundtrip(f, 85) if f is not None else None for f in tc]
        summary[cid] = {}
        for rung, fr in rungs.items():
            rows, found = series_for_frames(fr, times, runner)
            outdir = os.path.join(args.out, rung)
            os.makedirs(outdir, exist_ok=True)
            write_csv(rows, os.path.join(outdir, f'{cid}.csv'))
            sg, nd = sigma_hat(rows)
            summary[cid][rung] = dict(
                found_rate=round(found / max(1, len(times)), 4),
                sigma_hat=round(sg, 5), n_diffs=nd)
            print(cid, rung, summary[cid][rung], flush=True)
    with open(os.path.join(args.out, 'degrade_summary.json'), 'w') as fh:
        json.dump(summary, fh, indent=1)
    print('DEGRADE DONE')


if __name__ == '__main__':
    main()
