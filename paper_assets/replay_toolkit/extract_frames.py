#!/usr/bin/env python3
"""FM3 replay pipeline, front half: mp4 -> app-isomorphic frame samples.

Desktop mirror of route A (app-src/lib/frame_sampling.dart planSamples +
video_frames_real extraction + iris_adapter.dart landmark conversion):

  mp4 -> plan timestamps (target fps, max-frames cap, even spacing
         t_i = round(i * duration / n)) -> OpenCV seek + (optional)
         downscale to the width cap -> MediaPipe Face Landmarker
         (Tasks API, IMAGE mode, same face_landmarker.task model the
         step-12 validation used) -> per-frame landmark geometry in
         NORMALIZED image coordinates, converted with the same rules
         as app-src/lib/iris_adapter.dart (5-point iris centroid fit
         with the centre/contour fallbacks; canthi L 133/33, R 362/263;
         confidence 1.0 when a full 478-point mesh is present, else
         the frame carries nulls and confidence 0.0).

Outputs per clip (in --out dir):
  <id>.frames.json  the frame list in the app's .wave.json sidecar
                    'series' format (frameToJson): a list of
                    {t, il, ir, cli, clo, cri, cro, c} with [x, y]
                    normalized points or nulls. Loadable verbatim by
                    the app's framesFromJson().
  <id>.csv          u-series in the step-12 interchange format
                    (tMs,lx,ly,rx,ry, 5 decimals, empty = no mesh),
                    for direct diffing against archived series.
  <id>.extract.json extraction meta (counts, duration source, plan,
                    tool versions).
Plus a combined _extract_meta.json.

ISOMORPHISM BOUNDARY (see README.md): the ANALYSIS layer downstream
of the frame list is the app's own Dart code, bit-for-bit. This
extraction layer is NOT the Android layer: frames come from OpenCV
seeking and the Python Tasks landmarker, not from
MediaMetadataRetriever + the mediapipe_face_mesh plugin. Numbers are
comparable, not bit-identical.

Python env: the VPS2 sc-env (mediapipe 1.2.3, opencv headless).
"""
import argparse, csv, glob, json, os, subprocess, sys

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
    """Mirror of iris_adapter.dart _irisFit on a (478,2) array.

    All 478 points are present whenever the Tasks landmarker returns a
    mesh at all, so in practice this is the 5-point centroid; the
    fallback branches are kept for contract fidelity.
    """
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
    def __init__(self, model_path):
        from mediapipe.tasks import python as mp_python
        from mediapipe.tasks.python import vision
        opts = vision.FaceLandmarkerOptions(
            base_options=mp_python.BaseOptions(model_asset_path=model_path),
            running_mode=vision.RunningMode.IMAGE, num_faces=1)
        self._lm = vision.FaceLandmarker.create_from_options(opts)

    def run(self, rgb):
        import mediapipe as mp
        res = self._lm.detect(mp.Image(image_format=mp.ImageFormat.SRGB,
                                       data=rgb))
        if not res.face_landmarks:
            return None
        return np.array([[p.x, p.y] for p in res.face_landmarks[0]])


def ffmpeg_duration_ms(mp4):
    """Duration via the imageio-ffmpeg binary's -i metadata, or None."""
    try:
        import imageio_ffmpeg
        exe = os.environ.get('FFMPEG_BIN') or imageio_ffmpeg.get_ffmpeg_exe()
        err = subprocess.run([exe, '-i', mp4], capture_output=True,
                             text=True, timeout=30).stderr
        for tok in err.replace(',', ' ').split():
            pass
        import re
        m = re.search(r'Duration: (\d+):(\d+):([\d.]+)', err)
        if m:
            h, mi, s = int(m.group(1)), int(m.group(2)), float(m.group(3))
            return int(round(((h * 60 + mi) * 60 + s) * 1000))
    except Exception:
        pass
    return None


def extract_clip(mp4, runner, target_fps, max_frames, max_width):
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
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            try:
                lm = runner.run(rgb)
            except Exception:
                lm = None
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
                target_fps=target_fps, max_frames=max_frames)
    return frames, rows, meta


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
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    import mediapipe
    runner = MeshRunner(args.model)
    metas = {}
    for mp4 in sorted(glob.glob(os.path.join(args.clips, '*.mp4'))):
        cid = os.path.splitext(os.path.basename(mp4))[0]
        if args.only and cid not in args.only.split(','):
            continue
        frames, rows, meta = extract_clip(
            mp4, runner, args.target_fps, args.max_frames, args.max_width)
        with open(os.path.join(args.out, cid + '.frames.json'), 'w') as fp:
            json.dump(frames, fp)
        with open(os.path.join(args.out, cid + '.csv'), 'w', newline='') as fp:
            w = csv.writer(fp)
            w.writerow(['tMs', 'lx', 'ly', 'rx', 'ry'])
            w.writerows(rows)
        meta['clip_id'] = cid
        meta['mediapipe_version'] = mediapipe.__version__
        meta['model'] = os.path.basename(args.model)
        with open(os.path.join(args.out, cid + '.extract.json'), 'w') as fp:
            json.dump(meta, fp, indent=1)
        metas[cid] = meta
        print(f'{cid}: found {meta["found"]}/{meta["sampled"]} '
              f'({meta["found_rate"]:.2%}) dur={meta["duration_ms"]}ms '
              f'({meta["duration_source"]})', flush=True)
    with open(os.path.join(args.out, '_extract_meta.json'), 'w') as fp:
        json.dump(metas, fp, indent=1)
    print('DONE')


if __name__ == '__main__':
    main()
