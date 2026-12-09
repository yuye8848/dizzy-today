#!/usr/bin/env python3
"""Step 12 end-to-end front half: synthetic mp4 -> route-A frame sampling
-> MediaPipe Face Landmarker (478 pt) -> canthus-frame u series CSV.

Sampling mirrors app-src/lib/frame_sampling.dart planSamples():
target 20 fps, max 600 frames, even spacing t_i = i * duration / n,
frames <= 640 px wide (clips already are). The landmark -> series
conversion mirrors app-src/lib/iris_adapter.dart: iris centre = centroid
of centre + 4 contour points when centre and >= 3 contour points are
present, else the centre point alone; canthi L 133/33, R 362/263;
u = (iris - canthus midpoint) / |canthus distance| per axis (vertical
uses the horizontal canthus width, as in _eyeDisp).

CSV columns (app series convention): tMs,lx,ly,rx,ry ; empty = no mesh.
A per-clip meta JSON records sampled/found counts for face-found rates.
"""
import argparse, csv, glob, json, os, sys

import cv2
import numpy as np

IRIS_L, CONTOUR_L = 468, (469, 470, 471, 472)
IRIS_R, CONTOUR_R = 473, (474, 475, 476, 477)
CANTH = {'L': (133, 33), 'R': (362, 263)}


def plan_samples(duration_ms, target_fps=20.0, max_frames=600):
    n = int(duration_ms * target_fps / 1000)
    n = max(1, min(n, max_frames))
    return [round(i * duration_ms / n) for i in range(n)]


def iris_fit(lm, centre, contour):
    pts = [lm[centre]] + [lm[i] for i in contour]
    if len(pts) >= 4:
        return np.mean(pts, axis=0)
    return lm[centre]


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


class MeshRunner:
    def __init__(self, model_path=None):
        self.mode = None
        if model_path:
            from mediapipe.tasks import python as mp_python
            from mediapipe.tasks.python import vision
            opts = vision.FaceLandmarkerOptions(
                base_options=mp_python.BaseOptions(model_asset_path=model_path),
                running_mode=vision.RunningMode.IMAGE, num_faces=1)
            self._lm = vision.FaceLandmarker.create_from_options(opts)
            self.mode = 'tasks'
        else:
            import mediapipe as mp
            self._fm = mp.solutions.face_mesh.FaceMesh(
                max_num_faces=1, refine_landmarks=True,
                min_detection_confidence=0.5, min_tracking_confidence=0.5)
            self.mode = 'solutions'

    def run(self, rgb):
        """Return (478,2) normalized landmarks or None."""
        if self.mode == 'tasks':
            import mediapipe as mp
            res = self._lm.detect(mp.Image(image_format=mp.ImageFormat.SRGB,
                                           data=rgb))
            if not res.face_landmarks:
                return None
            return np.array([[p.x, p.y] for p in res.face_landmarks[0]])
        res = self._fm.process(rgb)
        if not res.multi_face_landmarks:
            return None
        return np.array([[p.x, p.y]
                         for p in res.multi_face_landmarks[0].landmark])


def extract_clip(mp4, runner):
    cap = cv2.VideoCapture(mp4)
    if not cap.isOpened():
        raise RuntimeError(f'cannot open {mp4}')
    n_frames = cap.get(cv2.CAP_PROP_FRAME_COUNT)
    fps = cap.get(cv2.CAP_PROP_FPS) or 30.0
    duration_ms = int(n_frames / fps * 1000)
    times = plan_samples(duration_ms)
    rows, found = [], 0
    for t in times:
        cap.set(cv2.CAP_PROP_POS_MSEC, t)
        ok, frame = cap.read()
        lm = None
        if ok:
            rgb = cv2.cvtColor(frame, cv2.COLOR_BGR2RGB)
            try:
                lm = runner.run(rgb)
            except Exception:
                lm = None
        if lm is not None and len(lm) >= 478:
            found += 1
            lu, ru = eye_u(lm, 'L'), eye_u(lm, 'R')
            rows.append((t,
                         '' if lu is None else f'{lu[0]:.5f}',
                         '' if lu is None else f'{lu[1]:.5f}',
                         '' if ru is None else f'{ru[0]:.5f}',
                         '' if ru is None else f'{ru[1]:.5f}'))
        else:
            rows.append((t, '', '', '', ''))
    cap.release()
    meta = dict(sampled=len(times), found=found,
                found_rate=round(found / max(1, len(times)), 4),
                duration_ms=duration_ms,
                sample_fps=round(len(times) / (duration_ms / 1000.0), 3))
    return rows, meta


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--clips', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('--model', default=None,
                    help='face_landmarker.task path (tasks API); '
                         'omit for legacy solutions API')
    ap.add_argument('--only', default=None, help='comma list of clip ids')
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    runner = MeshRunner(args.model)
    print('mediapipe mode:', runner.mode, flush=True)
    import mediapipe
    print('mediapipe version:', mediapipe.__version__, flush=True)
    metas = {}
    for mp4 in sorted(glob.glob(os.path.join(args.clips, '*.mp4'))):
        cid = os.path.splitext(os.path.basename(mp4))[0]
        if args.only and cid not in args.only.split(','):
            continue
        rows, meta = extract_clip(mp4, runner)
        with open(os.path.join(args.out, cid + '.csv'), 'w', newline='') as fp:
            w = csv.writer(fp)
            w.writerow(['tMs', 'lx', 'ly', 'rx', 'ry'])
            w.writerows(rows)
        meta['clip_id'] = cid
        metas[cid] = meta
        print(f'{cid}: found {meta["found"]}/{meta["sampled"]} '
              f'({meta["found_rate"]:.2%})', flush=True)
    with open(os.path.join(args.out, '_extract_meta.json'), 'w') as fp:
        json.dump(metas, fp, indent=1)
    print('DONE')


if __name__ == '__main__':
    main()
