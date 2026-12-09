#!/usr/bin/env python3
"""FM3 closing promotion (2026-12-03): close-up padding preprocessing module.

PROMOTED from the Sprint Step 2 experiment script
(v4_iteration/backtest_2026-12-01/sprint_step2_jsons/scripts/extract_frames_padded.py,
byte-identical core: same model face_landmarker.task / MediaPipe 1.2.3,
same 20 fps plan sampling, same frames.json schema). The original
replay/extract_frames.py is NOT modified, and this module never touches
the Dart detector or the live capture path.

FROZEN A6 CONFIGURATION (the only validated padding; Sprint Step 2):
  2.0x neutral-gray canvas (border value 128), original frame CENTRED,
  min_face_detection_confidence = 0.5, min_face_presence_confidence = 0.5.
  --closeup-padding forces exactly these values; they cannot drift.
  Threshold relaxation to 0.2 is NOT available in this module (red line:
  it produces title-card / single-eye "mini fake face" hallucinations,
  Step 2 CR-09 A1). The Exp B self-built eye tracker is NOT part of this
  module (abandoned by user ruling; kept only as experiment evidence).

MODES:
  --closeup-padding   Explicit opt-in: every clip is extracted on the
                      padded canvas. Output tag 'closeup'.
  --auto-fallback     Safe low-valid-rate fallback: each clip is first
                      extracted with the DEFAULT frontend (no padding,
                      conf 0.5, tag 'default'); only when its valid rate
                      is < 0.40 is it re-extracted on the padded canvas
                      (tag 'closeup'). The meta records path_used and
                      both rates per clip. The DEFAULT path is byte-for-byte
                      the standard extraction; normal full-face videos
                      never see the padding, and the fallback adds zero
                      latency to them (one extra pass only for clips that
                      already failed the default frontend).
  (neither flag)      Research use: explicit --pad-scale / --pad-pos /
                      --pad-value / --min-face-det / --min-face-pres.

Landmarks detected in padded-canvas normalised coordinates are converted
BACK to original-frame normalised coordinates (x_orig = (x_pad*Wc - ox)/Wo,
same for y) BEFORE frames.json, so the output schema is FULLY identical
to the original extractor and directly consumable by analyzeCapture /
analyzeIrisSeriesV41. Landmarks mapping outside the original frame are
counted (n_oob_points) and kept as-is (flagged, not silently clipped).

NATURAL SEAM NOTE: this transform is a pixel-level pre-detection step,
so its seam is the OFFLINE replay/extraction tool (here), NOT the Dart
live capture path. analyzeCapture consumes already-extracted landmarks;
the live CameraX -> landmarker hot path has no pixel access in Dart and
is deliberately untouched (no device validation exists for a live padded
pass; adding one would need its own validation round first).

Outputs per clip (in --out dir):
  <id>.<tag>.frames.json / .csv / .extract.json
plus a combined _extract_meta_<tag>.json, and in --auto-fallback mode a
fallback_summary.json (clip -> path_used, default_rate, closeup_rate).
"""
import argparse, csv, glob, json, os, re, subprocess, sys

import cv2
import numpy as np

IRIS_L, CONTOUR_L = 468, (469, 470, 471, 472)
IRIS_R, CONTOUR_R = 473, (474, 475, 476, 477)
CANTH = {'L': (133, 33), 'R': (362, 263)}  # (inner, outer)


def plan_samples(duration_ms, target_fps=20.0, max_frames=1200):
    """Mirror of frame_sampling.dart planSamples (build18 cap 1200)."""
    if duration_ms <= 0 or target_fps <= 0 or max_frames <= 0:
        return []
    n = int(duration_ms * target_fps / 1000)  # floor for positive vals
    n = max(1, min(n, max_frames))
    return [round(i * duration_ms / n) for i in range(n)]


def iris_fit(lm, centre, contour):
    c = lm[centre]
    pts = [c] + [lm[i] for i in contour]
    if len(pts) < 4:
        return c
    return np.mean(pts, axis=0)


def eye_u(lm, side):
    centre, contour = (IRIS_L, CONTOUR_L) if side == 'L' else (IRIS_R, CONTOUR_R)
    inner_i, outer_i = CANTH[side]
    iris = iris_fit(lm, centre, contour)
    inner, outer = lm[inner_i], lm[outer_i]
    w = abs(outer[0] - inner[0])
    if w < 1e-6:
        return None
    mid = (inner + outer) / 2.0
    return (iris[0] - mid[0]) / w, (iris[1] - mid[1]) / w


def frame_json(t_ms, lm):
    """One frameToJson entry from a (478,2) landmark array or None."""
    if lm is None or len(lm) < 478:
        return {'t': t_ms, 'il': None, 'ir': None, 'cli': None,
                'clo': None, 'cri': None, 'cro': None, 'c': 0.0}

    def pt(idx):
        return [float(lm[idx][0]), float(lm[idx][1])]

    il = iris_fit(lm, IRIS_L, CONTOUR_L)
    ir = iris_fit(lm, IRIS_R, CONTOUR_R)
    return {'t': t_ms,
            'il': [float(il[0]), float(il[1])],
            'ir': [float(ir[0]), float(ir[1])],
            'cli': pt(133), 'clo': pt(33),
            'cri': pt(362), 'cro': pt(263),
            'c': 1.0}


class MeshRunner:
    def __init__(self, model_path, min_det=0.5, min_pres=0.5):
        from mediapipe.tasks import python as mp_python
        from mediapipe.tasks.python import vision
        opts = vision.FaceLandmarkerOptions(
            base_options=mp_python.BaseOptions(model_asset_path=model_path),
            running_mode=vision.RunningMode.IMAGE, num_faces=1,
            min_face_detection_confidence=min_det,
            min_face_presence_confidence=min_pres)
        self._lm = vision.FaceLandmarker.create_from_options(opts)

    def run(self, rgb):
        import mediapipe as mp
        res = self._lm.detect(mp.Image(image_format=mp.ImageFormat.SRGB,
                                       data=rgb))
        if not res.face_landmarks:
            return None
        return np.array([[p.x, p.y] for p in res.face_landmarks[0]])


def ffmpeg_duration_ms(mp4):
    try:
        import imageio_ffmpeg
        exe = os.environ.get('FFMPEG_BIN') or imageio_ffmpeg.get_ffmpeg_exe()
        err = subprocess.run([exe, '-i', mp4], capture_output=True,
                             text=True, timeout=30).stderr
        m = re.search(r'Duration: (\d+):(\d+):([\d.]+)', err)
        if m:
            h, mi, s = int(m.group(1)), int(m.group(2)), float(m.group(3))
            return int(round(((h * 60 + mi) * 60 + s) * 1000))
    except Exception:
        pass
    return None


def pad_frame(frame, scale, pos, value=128):
    """Return (canvas, ox, oy, Wc, Hc). scale==1.0 -> original frame."""
    h, w = frame.shape[:2]
    if scale <= 1.0:
        return frame, 0, 0, w, h
    Wc, Hc = int(round(w * scale)), int(round(h * scale))
    canvas = np.full((Hc, Wc, 3), value, dtype=np.uint8)
    ox = (Wc - w) // 2
    if pos == 'center':
        oy = (Hc - h) // 2
    elif pos == 'upper':
        # eye-biased: original sits in the upper-middle; top margin is
        # 10% of the canvas height, so the frame's own eye line lands
        # near the upper third of the canvas.
        oy = int(round(0.10 * Hc))
    else:
        raise ValueError(f'unknown pad pos {pos}')
    canvas[oy:oy + h, ox:ox + w] = frame
    return canvas, ox, oy, Wc, Hc


def unpad_landmarks(lm, ox, oy, Wc, Hc, Wo, Ho):
    """Padded-canvas normalised coords -> original-frame normalised."""
    if ox == 0 and oy == 0 and Wc == Wo and Hc == Ho:
        return lm
    out = lm.copy()
    out[:, 0] = (lm[:, 0] * Wc - ox) / Wo
    out[:, 1] = (lm[:, 1] * Hc - oy) / Ho
    return out


def extract_clip(mp4, runner, target_fps, max_frames, max_width,
                 pad_scale, pad_pos, pad_value):
    cap = cv2.VideoCapture(mp4)
    if not cap.isOpened():
        raise RuntimeError(f'cannot open {mp4}')
    n_frames = cap.get(cv2.CAP_PROP_FRAME_COUNT)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    width = int(cap.get(cv2.CAP_PROP_FRAME_WIDTH))
    height = int(cap.get(cv2.CAP_PROP_FRAME_HEIGHT))
    cv_duration = int(n_frames / fps * 1000) if fps > 0 else 0
    ff_duration = ffmpeg_duration_ms(mp4)
    duration_ms = ff_duration if ff_duration else cv_duration
    duration_source = 'ffmpeg' if ff_duration else 'opencv_frame_count'
    times = plan_samples(duration_ms, target_fps, max_frames)
    frames, rows, found = [], [], 0
    resized = width > max_width
    n_oob_points = 0
    n_oob_frames = 0
    for t in times:
        cap.set(cv2.CAP_PROP_POS_MSEC, t)
        ok, frame = cap.read()
        lm = None
        if ok:
            if resized:
                scale = max_width / width
                frame = cv2.resize(
                    frame, (max_width, int(round(height * scale))),
                    interpolation=cv2.INTER_AREA)
            fh, fw = frame.shape[:2]
            canvas, ox, oy, Wc, Hc = pad_frame(frame, pad_scale, pad_pos,
                                               pad_value)
            rgb = cv2.cvtColor(canvas, cv2.COLOR_BGR2RGB)
            try:
                lm_pad = runner.run(rgb)
            except Exception:
                lm_pad = None
            if lm_pad is not None and len(lm_pad) >= 478:
                lm = unpad_landmarks(lm_pad, ox, oy, Wc, Hc, fw, fh)
                # OOB is counted ONLY on the 8 points the detector
                # actually consumes (iris L/R + 4 canthi). The full
                # 478-point mesh routinely carries marginal points
                # slightly outside [0,1] at the face contour; counting
                # those would flag every found frame (A0 CR-02: 61/61
                # on the whole mesh vs 0/61 on the 8 points).
                oob = int(((lm[[468, 473, 133, 33, 362, 263]] < 0) |
                           (lm[[468, 473, 133, 33, 362, 263]] > 1))
                          .any(axis=1).sum())
                n_oob_points += oob
                if oob:
                    n_oob_frames += 1
        if lm is not None and len(lm) >= 478:
            found += 1
            frames.append(frame_json(t, lm))
            lu, ru = eye_u(lm, 'L'), eye_u(lm, 'R')
            rows.append((t,
                         '' if lu is None else f'{lu[0]:.5f}',
                         '' if lu is None else f'{lu[1]:.5f}',
                         '' if ru is None else f'{ru[0]:.5f}',
                         '' if ru is None else f'{ru[1]:.5f}'))
        else:
            frames.append(frame_json(t, None))
            rows.append((t, '', '', '', ''))
    cap.release()
    meta = dict(sampled=len(times), found=found,
                found_rate=round(found / max(1, len(times)), 4),
                duration_ms=duration_ms, duration_source=duration_source,
                opencv_duration_ms=cv_duration,
                sample_fps=round(len(times) / (duration_ms / 1000.0), 3)
                if duration_ms else 0,
                src_width=width, src_height=height, src_fps=round(fps, 3),
                max_width=max_width, resized=resized,
                target_fps=target_fps, max_frames=max_frames,
                pad_scale=pad_scale, pad_pos=pad_pos,
                pad_value=pad_value,
                n_oob_points=n_oob_points, n_oob_frames=n_oob_frames)
    return frames, rows, meta


# Frozen A6 configuration (Sprint Step 2, validated; see module docstring).
A6_PAD_SCALE = 2.0
A6_PAD_POS = 'center'
A6_PAD_VALUE = 128
A6_MIN_FACE_DET = 0.5
A6_MIN_FACE_PRES = 0.5
# Fallback trigger: default-frontend valid rate below this re-extracts padded.
FALLBACK_VALID_RATE = 0.40


def _write_clip(out, stem, frames, rows, meta):
    with open(os.path.join(out, stem + '.frames.json'), 'w') as fp:
        json.dump(frames, fp)
    with open(os.path.join(out, stem + '.csv'), 'w', newline='') as fp:
        w = csv.writer(fp)
        w.writerow(['tMs', 'lx', 'ly', 'rx', 'ry'])
        w.writerows(rows)
    with open(os.path.join(out, stem + '.extract.json'), 'w') as fp:
        json.dump(meta, fp, indent=1)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--clips', required=True, help='dir of .mp4 files')
    ap.add_argument('--out', required=True)
    ap.add_argument('--model', required=True,
                    help='face_landmarker.task path')
    ap.add_argument('--target-fps', type=float, default=20.0)
    ap.add_argument('--max-frames', type=int, default=1200)
    ap.add_argument('--max-width', type=int, default=1280)
    ap.add_argument('--only', default=None, help='comma list of clip ids')
    ap.add_argument('--tag', default=None, help='output filename tag '
                    '(default: closeup with --closeup-padding, default with '
                    '--auto-fallback, required otherwise)')
    ap.add_argument('--closeup-padding', action='store_true',
                    help='explicit opt-in: extract every clip on the frozen '
                    'A6 padded canvas (2.0x gray, centered, conf 0.5)')
    ap.add_argument('--auto-fallback', action='store_true',
                    help='safe fallback: default extraction first; '
                    're-extract padded only when default valid rate < 0.40')
    ap.add_argument('--pad-scale', type=float, default=1.0)
    ap.add_argument('--pad-pos', default='center',
                    choices=['center', 'upper'])
    ap.add_argument('--pad-value', type=int, default=128)
    ap.add_argument('--min-face-det', type=float, default=0.5)
    ap.add_argument('--min-face-pres', type=float, default=0.5)
    args = ap.parse_args()
    if args.closeup_padding and args.auto_fallback:
        ap.error('--closeup-padding and --auto-fallback are mutually exclusive')
    if args.closeup_padding:
        # Frozen A6 wins over any explicit research overrides.
        args.pad_scale, args.pad_pos, args.pad_value = (
            A6_PAD_SCALE, A6_PAD_POS, A6_PAD_VALUE)
        args.min_face_det, args.min_face_pres = (
            A6_MIN_FACE_DET, A6_MIN_FACE_PRES)
        tag = args.tag or 'closeup'
        print(f'closeup-padding: FORCED A6 pad={A6_PAD_SCALE}x {A6_PAD_POS} '
              f'value={A6_PAD_VALUE} conf={A6_MIN_FACE_DET}/{A6_MIN_FACE_PRES}',
              flush=True)
        _run_pass(args, tag, args.pad_scale, args.pad_pos, args.pad_value)
    elif args.auto_fallback:
        _run_fallback(args)
    else:
        if args.tag is None:
            ap.error('--tag is required without --closeup-padding / --auto-fallback')
        _run_pass(args, args.tag, args.pad_scale, args.pad_pos,
                  args.pad_value)


def _run_pass(args, tag, pad_scale, pad_pos, pad_value):
    os.makedirs(args.out, exist_ok=True)
    import mediapipe
    runner = MeshRunner(args.model, args.min_face_det, args.min_face_pres)
    metas = {}
    for mp4 in sorted(glob.glob(os.path.join(args.clips, '*.mp4'))):
        cid = os.path.splitext(os.path.basename(mp4))[0]
        if args.only and cid not in args.only.split(','):
            continue
        frames, rows, meta = extract_clip(
            mp4, runner, args.target_fps, args.max_frames, args.max_width,
            pad_scale, pad_pos, pad_value)
        stem = f'{cid}.{tag}'
        meta['clip_id'] = cid
        meta['tag'] = tag
        meta['mediapipe_version'] = mediapipe.__version__
        meta['model'] = os.path.basename(args.model)
        meta['min_face_detection_confidence'] = args.min_face_det
        meta['min_face_presence_confidence'] = args.min_face_pres
        _write_clip(args.out, stem, frames, rows, meta)
        metas[cid] = meta
        print(f'{cid} [{tag}]: found {meta["found"]}/{meta["sampled"]} '
              f'({meta["found_rate"]:.2%}) oob_frames={meta["n_oob_frames"]} '
              f'dur={meta["duration_ms"]}ms', flush=True)
    with open(os.path.join(args.out, f'_extract_meta_{tag}.json'),
              'w') as fp:
        json.dump(metas, fp, indent=1)
    print('DONE', tag)


def _run_fallback(args):
    """Default extraction first; padded re-extraction only for clips whose
    default valid rate is below FALLBACK_VALID_RATE (0.40)."""
    os.makedirs(args.out, exist_ok=True)
    import mediapipe
    runner = MeshRunner(args.model, A6_MIN_FACE_DET, A6_MIN_FACE_PRES)
    summary = {}
    for mp4 in sorted(glob.glob(os.path.join(args.clips, '*.mp4'))):
        cid = os.path.splitext(os.path.basename(mp4))[0]
        if args.only and cid not in args.only.split(','):
            continue
        frames, rows, meta = extract_clip(
            mp4, runner, args.target_fps, args.max_frames, args.max_width,
            1.0, 'center', A6_PAD_VALUE)
        meta['clip_id'] = cid
        meta['tag'] = 'default'
        meta['mediapipe_version'] = mediapipe.__version__
        meta['model'] = os.path.basename(args.model)
        meta['min_face_detection_confidence'] = A6_MIN_FACE_DET
        meta['min_face_presence_confidence'] = A6_MIN_FACE_PRES
        _write_clip(args.out, f'{cid}.default', frames, rows, meta)
        default_rate = meta['found_rate']
        path_used = 'default'
        closeup_rate = None
        if default_rate < FALLBACK_VALID_RATE:
            frames2, rows2, meta2 = extract_clip(
                mp4, runner, args.target_fps, args.max_frames,
                args.max_width, A6_PAD_SCALE, A6_PAD_POS, A6_PAD_VALUE)
            meta2['clip_id'] = cid
            meta2['tag'] = 'closeup'
            meta2['mediapipe_version'] = mediapipe.__version__
            meta2['model'] = os.path.basename(args.model)
            meta2['min_face_detection_confidence'] = A6_MIN_FACE_DET
            meta2['min_face_presence_confidence'] = A6_MIN_FACE_PRES
            _write_clip(args.out, f'{cid}.closeup', frames2, rows2, meta2)
            closeup_rate = meta2['found_rate']
            path_used = 'closeup'
        summary[cid] = {
            'path_used': path_used,
            'default_rate': default_rate,
            'closeup_rate': closeup_rate,
            'fallback_threshold': FALLBACK_VALID_RATE,
        }
        print(f'{cid} [fallback]: default={default_rate:.2%} '
              f'closeup={closeup_rate if closeup_rate is None else f"{closeup_rate:.2%}"} '
              f'path_used={path_used}', flush=True)
    with open(os.path.join(args.out, 'fallback_summary.json'), 'w') as fp:
        json.dump(summary, fp, indent=1)
    print('DONE fallback')


if __name__ == '__main__':
    main()
