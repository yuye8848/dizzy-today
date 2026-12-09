#!/usr/bin/env python3
"""Step 11 synthetic validation set, PHOTO-BASE route.

Fallback per the task book after the 2D procedural face failed the
MediaPipe face-found gate (pooled 46.9% < 50% on 3 sample clips).

Base photo (recorded for provenance): NASA image s90-38573, "Portrait of
Astronaut Frank L. Culbertson", US Government work (NASA) - public
domain. https://images-assets.nasa.gov/image/s90-38573/s90-38573~orig.jpg
Cropped so the face fills the frame (selfie-like), 640x480.

Synthesis: only the eye regions are composited. Per eye, the original
iris disc is erased with sampled sclera colour and the iris patch is
re-pasted at the truth-driven offset (u * canthus width), clipped to
the eyelid aperture polygon from the base detection. Blinks cover the
aperture from the top with sampled skin colour + a lash line. Head
motion is a global affine warp applied last (u is canthus-relative, so
head motion must NOT move the iris relative to the canthi). Waveforms,
clip manifest, degradations (dim/dark noise, H.264 CRF) and truth JSON
are identical to the procedural generator.
"""
import argparse, json, math, os, sys

import numpy as np
import cv2

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from generate_clips import build_manifest, make_waveform, blink_amount, \
    clip_id, Sawtooth

W, H = 640, 480
EYE_CONTOUR = {
    'L': [33, 7, 163, 144, 145, 153, 154, 155, 133, 173, 157, 158, 159,
          160, 161, 246],
    'R': [362, 382, 381, 380, 374, 373, 390, 249, 263, 466, 388, 387, 386,
          385, 384, 398],
}
IRIS = {'L': (468, (469, 470, 471, 472)), 'R': (473, (474, 475, 476, 477))}
CANTH = {'L': (133, 33), 'R': (362, 263)}


class PhotoBase:
    def __init__(self, photo_path, model_path):
        sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
        from extract_series import MeshRunner
        img = cv2.imread(photo_path)
        if img is None:
            raise RuntimeError(f'cannot read {photo_path}')
        runner = MeshRunner(model_path)
        lm = runner.run(cv2.cvtColor(img, cv2.COLOR_BGR2RGB))
        if lm is None:
            raise RuntimeError('no face in base photo')
        h, w = img.shape[:2]
        xs, ys = lm[:, 0] * w, lm[:, 1] * h
        cx, cy = xs.mean(), ys.mean()
        fw = xs.max() - xs.min()
        cw2, ch2 = fw / 0.55, fw / 0.55 * 0.75
        x0 = int(max(0, min(w - cw2, cx - cw2 / 2)))
        y0 = int(max(0, min(h - ch2, cy - ch2 / 2)))
        crop = cv2.resize(img[y0:y0 + int(ch2), x0:x0 + int(cw2)], (W, H))
        self.base = crop
        lm2 = runner.run(cv2.cvtColor(crop, cv2.COLOR_BGR2RGB))
        if lm2 is None:
            raise RuntimeError('no face in cropped base')
        self.eyes = {}
        for side in 'LR':
            px = {i: (lm2[i][0] * W, lm2[i][1] * H)
                  for i in set(EYE_CONTOUR[side]) | {IRIS[side][0]} |
                  set(IRIS[side][1]) | set(CANTH[side])}
            centre_i, contour = IRIS[side]
            centre = np.array(px[centre_i])
            r = np.mean([np.hypot(*(np.array(px[contour[0]]) -
                                    np.array(px[contour[2]]))),
                         np.hypot(*(np.array(px[contour[1]]) -
                                    np.array(px[contour[3]])))]) / 2
            inner, outer = np.array(px[CANTH[side][0]]), np.array(px[CANTH[side][1]])
            cw_ = abs(outer[0] - inner[0])
            poly = np.array([px[i] for i in EYE_CONTOUR[side]], np.float32)
            self.eyes[side] = dict(centre=centre, r=float(r), canthus_w=float(cw_),
                                   poly=poly, inner=inner, outer=outer)
        # sclera + skin sample colours (BGR medians of small patches)
        self.sclera = {}
        self.skin = {}
        for side in 'LR':
            e = self.eyes[side]
            cx_, cy_ = e['centre']
            pts = []
            for dx in (-0.38 * e['canthus_w'], 0.38 * e['canthus_w']):
                p = crop[int(cy_), int(cx_ + dx)]
                pts.append(p)
            self.sclera[side] = np.median(pts, axis=0)
            brow = crop[int(cy_ - 2.6 * e['r']), int(cx_)]
            self.skin[side] = brow.astype(np.float32)
        # iris patches (square, from base)
        self.patches = {}
        for side in 'LR':
            e = self.eyes[side]
            r = e['r']
            cx_, cy_ = e['centre']
            x0p, y0p = int(cx_ - r), int(cy_ - r)
            self.patches[side] = crop[y0p:y0p + int(2 * r),
                                      x0p:x0p + int(2 * r)].copy()

    def _aperture_mask(self, side):
        m = np.zeros((H, W), np.float32)
        cv2.fillPoly(m, [self.eyes[side]['poly'].astype(np.int32)], 1.0)
        return cv2.erode(m, np.ones((3, 3), np.float32))

    def frame(self, u_h, u_v, blink, head):
        img = self.base.astype(np.float32)
        hx, hy, sc = head
        for side in 'LR':
            e = self.eyes[side]
            cx_, cy_ = e['centre']
            r = e['r']
            dx = float(np.clip(u_h * e['canthus_w'],
                               -(e['canthus_w'] / 2 - r * 0.75),
                               (e['canthus_w'] / 2 - r * 0.75)))
            dy = float(np.clip(u_v * e['canthus_w'], -r * 0.45, r * 0.45))
            apert = self._aperture_mask(side)
            # erase original iris with sclera colour
            erase = np.zeros((H, W), np.float32)
            cv2.circle(erase, (int(cx_), int(cy_)), int(r * 1.3), 1.0, -1)
            erase = cv2.GaussianBlur(erase, (0, 0), 1.2) * apert
            col = self.sclera[side].astype(np.float32)
            img = img * (1 - erase[..., None]) + col * erase[..., None]
            # paste iris patch at shifted centre
            patch = self.patches[side]
            pr = patch.shape[0] / 2
            nx, ny = cx_ + dx, cy_ + dy
            x0p, y0p = int(round(nx - pr)), int(round(ny - pr))
            circ = np.zeros((patch.shape[0], patch.shape[1]), np.float32)
            cv2.circle(circ, (int(pr), int(pr)), int(pr * 0.98), 1.0, -1)
            circ = cv2.GaussianBlur(circ, (0, 0), 0.8)
            sub_ap = apert[y0p:y0p + patch.shape[0], x0p:x0p + patch.shape[1]]
            m = circ * sub_ap
            region = img[y0p:y0p + patch.shape[0], x0p:x0p + patch.shape[1]]
            img[y0p:y0p + patch.shape[0], x0p:x0p + patch.shape[1]] = \
                region * (1 - m[..., None]) + patch.astype(np.float32) * m[..., None]
            # blink: cover aperture from top with skin colour + lash line
            if blink > 0.02:
                ys_ = e['poly'][:, 1]
                top, bot = ys_.min(), ys_.max()
                edge = top + blink * (bot - top) * 1.15
                cover = np.zeros((H, W), np.float32)
                yy, _ = np.mgrid[0:H, 0:W]
                cover = ((yy <= edge).astype(np.float32) * apert)
                cover = cv2.GaussianBlur(cover, (0, 0), 1.0)
                scol = self.skin[side]
                img = img * (1 - cover[..., None]) + scol * cover[..., None]
                lash = ((np.abs(yy - edge) <= 1.2).astype(np.float32) * apert)
                img = img * (1 - lash[..., None]) + \
                    np.array([60, 48, 44], np.float32) * lash[..., None]
        img = np.clip(img, 0, 255).astype(np.uint8)
        # global head warp
        M = np.array([[sc, 0, 320 * (1 - sc) + hx],
                      [0, sc, 240 * (1 - sc) + hy]], np.float32)
        img = cv2.warpAffine(img, M, (W, H), flags=cv2.INTER_LINEAR,
                             borderMode=cv2.BORDER_REPLICATE)
        return img


def render_clip_photo(spec, base, out_dir):
    import imageio.v2 as imageio
    rng = np.random.default_rng(spec['seed'])
    pyrng = np.random.RandomState(spec['seed'])
    duration, fps = 15.0, spec.get('render_fps', 30)
    wfh, wfv = make_waveform(spec, pyrng)
    blinks = []
    if spec['kind'] == 'blink_only':
        t = 1.0
        while t < duration - 1:
            blinks.append((t, 0.22)); t += spec.get('blink_every', 2.2)
    else:
        for _ in range(3):
            blinks.append((float(rng.uniform(2, duration - 3)), 0.16))
    head_kind = spec.get('head', 'mild')
    ph1, ph2 = rng.uniform(0, 6.28, 2)

    def head(t):
        if head_kind == 'strong':
            return (7.0 * math.sin(2 * math.pi * 0.45 * t + ph1),
                    5.0 * math.sin(2 * math.pi * 0.6 * t + ph2),
                    1 + 0.02 * math.sin(2 * math.pi * 0.3 * t))
        if head_kind == 'drift':
            return (4.0 * math.sin(2 * math.pi * 0.11 * t + ph1),
                    3.0 * math.sin(2 * math.pi * 0.09 * t + ph2), 1.0)
        return (2.2 * math.sin(2 * math.pi * 0.23 * t + ph1),
                1.6 * math.sin(2 * math.pi * 0.31 * t + ph2),
                1 + 0.008 * math.sin(2 * math.pi * 0.17 * t))

    cid = clip_id(spec, 0)
    path = os.path.join(out_dir, cid + '.mp4')
    crf = spec.get('crf', 23)
    writer = imageio.get_writer(path, fps=fps, codec='libx264',
                                pixelformat='yuv420p', macro_block_size=16,
                                output_params=['-crf', str(crf),
                                               '-movflags', '+faststart'])
    truth_rows = []
    for i in range(int(duration * fps)):
        t = i / fps
        uh, uv = wfh.value(t), wfv.value(t)
        frame_bgr = base.frame(uh, uv, blink_amount(t, blinks), head(t))
        arr = cv2.cvtColor(frame_bgr, cv2.COLOR_BGR2RGB).astype(np.float32)
        light = spec.get('lighting', 'bright')
        if light == 'dim':
            arr = arr * 0.55 + rng.normal(0, 5, arr.shape)
        elif light == 'dark':
            arr = arr * 0.30 + rng.normal(0, 9, arr.shape)
        else:
            arr = arr + rng.normal(0, 3, arr.shape)
        writer.append_data(np.clip(arr, 0, 255).astype(np.uint8))
        truth_rows.append((int(round(t * 1000)), uh, uv))
    writer.close()
    truth = dict(
        clip_id=cid, category=spec['category'], kind=spec['kind'],
        duration_s=duration, render_fps=fps, seed=spec['seed'],
        lighting=spec.get('lighting', 'bright'), head_motion=head_kind,
        crf=crf, freq_hz=spec.get('freq'), direction=spec.get('direction'),
        spv_deg_s_nominal=spec.get('spv'),
        amp_scale=spec.get('amp_scale', 1.0),
        blinks_s=[round(b[0], 3) for b in blinks],
        render_route='photo_base',
        base_photo=dict(
            nasa_id='s90-38573',
            title='Portrait of Astronaut Frank L. Culbertson',
            url='https://images-assets.nasa.gov/image/s90-38573/'
                's90-38573~orig.jpg',
            license='Public domain (NASA / US Government work)'))
    if isinstance(wfh, Sawtooth):
        truth['excursion_u'] = round(wfh.excursion, 4)
        truth['spv_u_s_realised'] = round(wfh.spv_u_realised, 4)
        truth['truth_beats'] = wfh.beats(duration)
    with open(os.path.join(out_dir, cid + '.json'), 'w') as fp:
        json.dump(truth, fp, indent=1)
    with open(os.path.join(out_dir, cid + '_truth.csv'), 'w') as fp:
        fp.write('tMs,uH,uV\n')
        for tms, uh, uv in truth_rows:
            fp.write(f'{tms},{uh:.5f},{uv:.5f}\n')
    return cid


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True)
    ap.add_argument('--photo', required=True)
    ap.add_argument('--model', required=True)
    ap.add_argument('--only', default='full')
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    base = PhotoBase(args.photo, args.model)
    print('base eyes:', {s: dict(r=round(e['r'], 1),
                                 canthus_w=round(e['canthus_w'], 1))
                         for s, e in base.eyes.items()}, flush=True)
    specs = build_manifest()
    if args.only == 'sample3':
        specs = [s for s in specs if s['category'] == 'positive'][:3]
    for i, spec in enumerate(specs):
        cid = render_clip_photo(spec, base, args.out)
        print(f'[{i+1}/{len(specs)}] {cid}', flush=True)
    print('DONE')


if __name__ == '__main__':
    main()
