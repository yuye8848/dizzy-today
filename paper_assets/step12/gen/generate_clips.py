#!/usr/bin/env python3
"""Step 11 synthetic validation set generator (FM3-01 Dizzy Today?).

Renders front-camera-style full-face clips whose iris motion is driven by
scripted ground-truth waveforms (canthus reference frame, eye-width units
u, same convention as app-src/lib/iris_waveform.dart and the v3 sweep:
unitsFromDeg(deg) = 10.5 * sin(deg) / 30).

Route: 2D procedural face (PIL, 2x supersampled). Per-clip truth JSON is
written next to each mp4, plus a truth u-series CSV (render-frame times)
for RMSE scoring.

Deterministic: every clip has a fixed seed recorded in its truth JSON.
Run on VPS2 sc-env (PIL + numpy + imageio[ffmpeg] for H.264).
"""
import argparse, json, math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

W, H, SS = 640, 480, 2          # output size, supersample factor
FAST_DUR = 0.04                 # fast-phase duration, s (v3 sweep value)


def units_from_deg(deg):
    return 10.5 * math.sin(math.radians(deg)) / 30.0


# ---------------------------------------------------------------- waveforms
class Sawtooth:
    """Jerk nystagmus: linear slow phase, 40 ms fast phase.
    direction 'left'  = fast phase towards -u (the v3 sweep convention);
    direction 'right' = mirrored."""

    def __init__(self, freq, spv_deg, direction, amp_scale=1.0):
        self.freq = freq
        self.period = 1.0 / freq
        spv_u = units_from_deg(spv_deg)
        self.excursion = spv_u * (self.period - FAST_DUR) * amp_scale
        self.sign = -1.0 if direction == 'left' else 1.0
        self.spv_u_realised = self.excursion / (self.period - FAST_DUR)
        self.direction = direction

    # Base sawtooth ramps +u then fast-returns -u (fast phase towards
    # -u = 'left', the v3 sweep convention). For 'right', mirror it.
    def value(self, t):
        ph = t % self.period
        slow = self.period - FAST_DUR
        if ph < slow:
            v = -self.excursion / 2 + self.excursion * (ph / slow)
        else:
            k = (ph - slow) / FAST_DUR
            v = self.excursion / 2 - self.excursion * k
        return v if self.direction == 'left' else -v

    def beats(self, duration):
        return int(duration / self.period)


class Fixed:
    def value(self, t): return 0.0


class GazeShift:
    def __init__(self, rng, vertical=False):
        self.vertical = vertical
        self.times, self.targets = [], []
        t, cur = 1.2, 0.0
        while t < 11.0:
            cur = float(rng.uniform(-0.11, 0.11))
            self.times.append(t); self.targets.append(cur)
            t += float(rng.uniform(1.4, 2.2))

    def value(self, t):
        v, start = 0.0, 0.0
        for tt, tg in zip(self.times, self.targets):
            if t >= tt:
                k = min(1.0, (t - tt) / 0.07)
                k = k * k * (3 - 2 * k)
                v = start + (tg - start) * k
                if k >= 1.0: start = tg
            else:
                break
        return v


class Pursuit:
    def __init__(self, freq, amp): self.freq, self.amp = freq, amp
    def value(self, t): return self.amp * math.sin(2 * math.pi * self.freq * t)


# ---------------------------------------------------------------- face draw
SKIN = (224, 187, 159)
SKIN_DARK = (199, 158, 128)
HAIR = (52, 42, 38)
BROW = (70, 55, 45)
IRIS_C = (74, 52, 36)
LIP = (178, 112, 102)

EYE_Y = 238
EYE_DX = 92            # eye centres at 320 +/- 92
EYE_W = 80.0           # canthus distance, px (0.125 of frame width)
EYE_H = 37.0
IRIS_R = 16.5
PUPIL_R = 7.0


def _e(d, box, **kw):
    d.ellipse([box[0] * SS, box[1] * SS, box[2] * SS, box[3] * SS], **kw)


def render_frame(u_h, u_v, blink, head, rng):
    """head = (hx, hy, scale). Returns PIL Image 640x480."""
    hx, hy, sc = head
    img = Image.new('RGB', (W * SS, H * SS), (168, 172, 178))
    d = ImageDraw.Draw(img)
    # background: soft vertical gradient + wall panel line
    for i in range(H * SS):
        c = int(168 + 26 * i / (H * SS))
        d.line([(0, i), (W * SS, i)], fill=(c - 6, c - 2, c + 6))
    d.line([(0, 120 * SS), (W * SS, 120 * SS)], fill=(140, 144, 150), width=3)

    def T(x, y):
        return ((x - 320) * sc + 320 + hx, (y - 240) * sc + 240 + hy)

    def box(cx, cy, rx, ry):
        x0, y0 = T(cx - rx, cy - ry); x1, y1 = T(cx + rx, cy + ry)
        return [x0, y0, x1, y1]

    # hair mass
    _e(d, box(320, 96, 168, 108), fill=HAIR)
    # ears
    _e(d, box(320 - 152, 250, 20, 42), fill=SKIN_DARK)
    _e(d, box(320 + 152, 250, 20, 42), fill=SKIN_DARK)
    # face
    _e(d, box(320, 248, 150, 192), fill=SKIN)
    # hairline cap (keeps forehead skin band)
    _e(d, box(320, 62, 172, 74), fill=HAIR)
    # cheek / jaw shading
    _e(d, box(320 - 92, 322, 56, 62), fill=SKIN_DARK)
    _e(d, box(320 + 92, 322, 56, 62), fill=SKIN_DARK)
    _e(d, box(320, 248, 150, 192), outline=(188, 148, 118), width=2)
    # nose
    nx, ny = T(320, 292)
    d.polygon([(nx - 13 * SS * sc, (292 + 26) * SS), (nx, (292 - 30) * SS),
               (nx + 13 * SS * sc, (292 + 26) * SS)], fill=SKIN_DARK)
    _e(d, [(nx - 14 * SS * sc) / SS, 306, (nx + 14 * SS * sc) / SS, 322], fill=SKIN)
    for s in (-1, 1):
        px, py = T(320 + s * 8, 316)
        _e(d, [px / SS - 3, py / SS - 2, px / SS + 3, py / SS + 2], fill=(150, 112, 92))
    # mouth
    mx0, my0 = T(320 - 42, 372); mx1, my1 = T(320 + 42, 372)
    d.arc([mx0 * SS, (my0 - 12) * SS, mx1 * SS, (my1 + 14) * SS], 15, 165,
          fill=LIP, width=int(5 * SS * sc))
    d.line([(mx0 * SS, my0 * SS), (mx1 * SS, my1 * SS)], fill=(150, 92, 84),
           width=int(3 * SS * sc))
    # brows
    for s in (-1, 1):
        cx = 320 + s * EYE_DX
        bx0, by0 = T(cx - 44, EYE_Y - 52); bx1, by1 = T(cx + 44, EYE_Y - 52)
        d.arc([bx0 * SS, (by0 - 16) * SS, bx1 * SS, (by1 + 12) * SS], 200, 340,
              fill=BROW, width=int(7 * SS * sc))

    # eyes
    for s in (-1, 1):
        cx = 320 + s * EYE_DX
        cy = EYE_Y
        _e(d, box(cx, cy, EYE_W / 2, EYE_H / 2), fill=(246, 244, 240))
        _e(d, box(cx, cy, EYE_W / 2, EYE_H / 2), outline=(120, 96, 84), width=2)
        if blink < 0.85:
            ox = max(-23.0, min(23.0, u_h * EYE_W))
            oy = max(-8.0, min(8.0, u_v * EYE_W))
            icx, icy = T(cx + ox, cy + oy)
            _e(d, [icx / SS - IRIS_R * sc, icy / SS - IRIS_R * sc,
                   icx / SS + IRIS_R * sc, icy / SS + IRIS_R * sc], fill=IRIS_C)
            _e(d, [icx / SS - IRIS_R * sc, icy / SS - IRIS_R * sc,
                   icx / SS + IRIS_R * sc, icy / SS + IRIS_R * sc],
               outline=(38, 26, 18), width=int(2 * SS))
            _e(d, [icx / SS - PUPIL_R * sc, icy / SS - PUPIL_R * sc,
                   icx / SS + PUPIL_R * sc, icy / SS + PUPIL_R * sc], fill=(12, 10, 10))
            hx_, hy_ = icx / SS - 5 * sc, icy / SS - 6 * sc
            _e(d, [hx_ - 2.6, hy_ - 2.6, hx_ + 2.6, hy_ + 2.6], fill=(250, 250, 250))
        # upper lid line
        lx0, ly0 = T(cx - EYE_W / 2, cy - EYE_H / 2 + 2)
        lx1, ly1 = T(cx + EYE_W / 2, cy - EYE_H / 2 + 2)
        d.line([(lx0 * SS, ly0 * SS), (lx1 * SS, ly1 * SS)], fill=(120, 96, 84),
               width=int(2 * SS))
        if blink > 0.0:
            # closing lid: skin ellipse sweeping down over the eye
            cover = blink * (EYE_H + 6)
            _e(d, box(cx, cy - EYE_H / 2 - (EYE_H - cover), EYE_W / 2 + 2,
                      max(1.0, cover)), fill=SKIN)
            lx0, ly0 = T(cx - EYE_W / 2, cy - EYE_H / 2 + cover)
            lx1, ly1 = T(cx + EYE_W / 2, cy - EYE_H / 2 + cover)
            d.line([(lx0 * SS, ly0 * SS), (lx1 * SS, ly1 * SS)],
                   fill=(120, 96, 84), width=int(2 * SS))

    img = img.resize((W, H), Image.LANCZOS)
    return img


def blink_amount(t, blinks):
    for st, dur in blinks:
        if st <= t <= st + dur:
            ph = (t - st) / dur
            return math.sin(math.pi * ph)
    return 0.0


# ---------------------------------------------------------------- clip spec
def build_manifest():
    clips = []
    seed = 1000
    # positives, amplitude tier 1: freq x dir x spv full cross = 24
    for freq in (1.0, 2.0, 3.5, 5.0):
        for direction in ('left', 'right'):
            for spv in (10, 20, 40):
                seed += 1
                clips.append(dict(
                    kind='nystagmus', category='positive', freq=freq,
                    direction=direction, spv=spv, amp_scale=1.0, seed=seed,
                    lighting='dim' if seed % 4 == 3 else 'bright'))
    # positives, amplitude tier 2 (excursion x0.5): 8
    for freq in (2.0, 3.5):
        for direction in ('left', 'right'):
            for spv in (20, 40):
                seed += 1
                clips.append(dict(
                    kind='nystagmus', category='positive', freq=freq,
                    direction=direction, spv=spv, amp_scale=0.5, seed=seed,
                    lighting='bright'))
    # negatives
    negs = [
        ('fixation_bright', 'fixation', {}),
        ('fixation_dim', 'fixation', {'lighting': 'dim'}),
        ('blink_only', 'blink_only', {'blink_every': 2.2}),
        ('gaze_shift', 'gaze_shift', {}),
        ('pursuit_slow', 'pursuit', {'pursuit_freq': 0.3, 'pursuit_amp': 0.10}),
        ('pursuit_fast', 'pursuit', {'pursuit_freq': 0.6, 'pursuit_amp': 0.14}),
        ('gaze_shift_vertical', 'gaze_shift_v', {}),
        ('head_sway', 'fixation', {'head': 'strong'}),
        ('head_drift', 'fixation', {'head': 'drift'}),
    ]
    for name, kind, extra in negs:
        seed += 1
        c = dict(kind=kind, category='negative', seed=seed,
                 lighting=extra.get('lighting', 'bright'), name=name)
        c.update({k: v for k, v in extra.items() if k != 'lighting'})
        clips.append(c)
    # bad quality (underlying signal noted; expectation: gate abstains or
    # at least no false positive / no wrong-direction call)
    bads = [
        ('dark_nys', 'nystagmus', dict(freq=2.0, direction='right', spv=20,
                                       amp_scale=1.0, lighting='dark')),
        ('headstrong_nys', 'nystagmus', dict(freq=2.0, direction='left', spv=20,
                                             amp_scale=1.0, head='strong')),
        ('codec_nys', 'nystagmus', dict(freq=3.5, direction='right', spv=40,
                                        amp_scale=1.0, crf=42)),
        ('lowfps_nys', 'nystagmus', dict(freq=2.0, direction='left', spv=20,
                                         amp_scale=1.0, render_fps=12)),
        ('dark_fixation', 'fixation', dict(lighting='dark')),
        ('headstrong_fixation', 'fixation', dict(head='strong')),
        ('codec_fixation', 'fixation', dict(crf=45)),
    ]
    for name, kind, extra in bads:
        seed += 1
        c = dict(kind=kind, category='bad_quality', seed=seed, name=name,
                 lighting=extra.get('lighting', 'bright'))
        c.update({k: v for k, v in extra.items() if k != 'lighting'})
        clips.append(c)
    return clips


def clip_id(spec, idx):
    if 'name' in spec:
        return f"{spec['category'][:3]}_{spec['name']}"
    f = str(spec['freq']).replace('.', 'p')
    return f"pos_f{f}_{spec['direction'][:2]}_s{spec['spv']}_a{int(spec['amp_scale']*100)}"


def make_waveform(spec, rng):
    k = spec['kind']
    if k == 'nystagmus':
        return Sawtooth(spec['freq'], spec['spv'], spec['direction'],
                        spec.get('amp_scale', 1.0)), Fixed()
    if k == 'gaze_shift':
        return GazeShift(rng), Fixed()
    if k == 'gaze_shift_v':
        return Fixed(), GazeShift(rng, vertical=True)
    if k == 'pursuit':
        return Pursuit(spec['pursuit_freq'], spec['pursuit_amp']), Fixed()
    return Fixed(), Fixed()


def render_clip(spec, out_dir):
    import imageio.v2 as imageio
    rng = np.random.default_rng(spec['seed'])
    pyrng = np.random.RandomState(spec['seed'])
    duration = 15.0
    fps = spec.get('render_fps', 30)
    wfh, wfv = make_waveform(spec, pyrng)
    # blinks
    blinks = []
    if spec['kind'] == 'blink_only':
        t = 1.0
        while t < duration - 1:
            blinks.append((t, 0.22)); t += spec.get('blink_every', 2.2)
    else:
        for _ in range(3):
            blinks.append((float(rng.uniform(2, duration - 3)), 0.16))
    # head motion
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
        if head_kind == 'none':
            return (0.0, 0.0, 1.0)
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
    n = int(duration * fps)
    for i in range(n):
        t = i / fps
        uh, uv = wfh.value(t), wfv.value(t)
        img = render_frame(uh, uv, blink_amount(t, blinks), head(t), rng)
        arr = np.asarray(img).astype(np.float32)
        light = spec.get('lighting', 'bright')
        if light == 'dim':
            arr = arr * 0.55 + rng.normal(0, 5, arr.shape)
        elif light == 'dark':
            arr = arr * 0.30 + rng.normal(0, 9, arr.shape)
        else:
            arr = arr + rng.normal(0, 3, arr.shape)
        arr = np.clip(arr, 0, 255).astype(np.uint8)
        writer.append_data(arr)
        truth_rows.append((int(round(t * 1000)), uh, uv))
    writer.close()
    truth = dict(
        clip_id=cid, category=spec['category'], kind=spec['kind'],
        duration_s=duration, render_fps=fps, seed=spec['seed'],
        lighting=spec.get('lighting', 'bright'),
        head_motion=head_kind, crf=crf,
        freq_hz=spec.get('freq'), direction=spec.get('direction'),
        spv_deg_s_nominal=spec.get('spv'),
        amp_scale=spec.get('amp_scale', 1.0),
        blinks_s=[round(b[0], 3) for b in blinks],
        render_route='2d_procedural',
    )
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
    ap.add_argument('--only', default='full',
                    help='full | sample3 (first 3 positive specs)')
    args = ap.parse_args()
    os.makedirs(args.out, exist_ok=True)
    specs = build_manifest()
    if args.only == 'sample3':
        specs = [s for s in specs if s['category'] == 'positive'][:3]
    for i, spec in enumerate(specs):
        cid = render_clip(spec, args.out)
        print(f'[{i+1}/{len(specs)}] {cid}', flush=True)
    print('DONE')


if __name__ == '__main__':
    main()
