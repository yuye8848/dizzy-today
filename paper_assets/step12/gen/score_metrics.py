#!/usr/bin/env python3
"""Step 12 metrics: truth JSON + extracted series + Dart harness scores
-> per-clip and aggregate metrics JSON (printed + saved).

Trajectory RMSE is computed on the fused horizontal series (mean of the
two eyes, median removed) against the truth waveform interpolated to
the sampled times; only frames where MediaPipe found a mesh count.
"""
import argparse, csv, glob, json, os
import numpy as np


def load_series(path):
    rows = []
    with open(path) as fp:
        for r in csv.DictReader(fp):
            rows.append(r)
    return rows


def load_truth_series(path):
    ts, uh, uv = [], [], []
    with open(path) as fp:
        for r in csv.DictReader(fp):
            ts.append(int(r['tMs'])); uh.append(float(r['uH'])); uv.append(float(r['uV']))
    return np.array(ts), np.array(uh), np.array(uv)


def fused(rows, a, b):
    t, v = [], []
    for r in rows:
        vals = [float(r[k]) for k in (a, b) if r[k] != '']
        if vals:
            t.append(int(r['tMs'])); v.append(float(np.mean(vals)))
    return np.array(t), np.array(v)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--clips', required=True)
    ap.add_argument('--series', required=True)
    ap.add_argument('--scores', required=True)
    ap.add_argument('--out', required=True)
    args = ap.parse_args()
    meta = json.load(open(os.path.join(args.series, '_extract_meta.json')))
    per = {}
    for tj in sorted(glob.glob(os.path.join(args.clips, '*.json'))):
        truth = json.load(open(tj))
        cid = truth['clip_id']
        sp = os.path.join(args.scores, cid + '.json')
        if not os.path.exists(sp):
            print('NO SCORE', cid); continue
        score = json.load(open(sp))
        rows = load_series(os.path.join(args.series, cid + '.csv'))
        tts, tuh, tuv = load_truth_series(
            os.path.join(args.clips, cid + '_truth.csv'))
        m = {'clip_id': cid, 'category': truth['category'],
             'kind': truth['kind'], 'freq_hz': truth.get('freq_hz'),
             'direction': truth.get('direction'),
             'spv': truth.get('spv_deg_s_nominal'),
             'amp_scale': truth.get('amp_scale'),
             'lighting': truth.get('lighting'),
             'head_motion': truth.get('head_motion'),
             'crf': truth.get('crf'),
             'render_fps': truth.get('render_fps'),
             'found_rate': meta[cid]['found_rate'],
             'score': score}
        for axis, (a, b, tu) in {'h': ('lx', 'rx', tuh),
                                 'v': ('ly', 'ry', tuv)}.items():
            t, v = fused(rows, a, b)
            if len(t) >= 10:
                tv = np.interp(t, tts, tu)
                vd, td = v - np.median(v), tv - np.median(tv)
                m[f'rmse_{axis}'] = round(float(np.sqrt(np.mean((vd - td) ** 2))), 4)
                denom = np.percentile(td, 95) - np.percentile(td, 5)
                if denom > 0.01:
                    m[f'amp_ratio_{axis}'] = round(float(
                        (np.percentile(vd, 95) - np.percentile(vd, 5)) / denom), 3)
        if truth.get('truth_beats'):
            m['truth_beats'] = truth['truth_beats']
            m['beat_err'] = score['beats_h'] - truth['truth_beats']
            m['beat_err_abs'] = abs(m['beat_err'])
        if truth['category'] == 'positive' and score['tri_h_raw'] == 'suspectedNystagmus':
            m['dir_ok'] = (score['dir_h'] == truth['direction'])
        per[cid] = m
    with open(args.out, 'w') as fp:
        json.dump(per, fp, indent=1)
    # ---- aggregates printed for the report
    pos = [m for m in per.values() if m['category'] == 'positive']
    neg = [m for m in per.values() if m['category'] == 'negative']
    bad = [m for m in per.values() if m['category'] == 'bad_quality']
    def rate(items, key):
        sel = [m for m in items if m['score'][key] == 'suspectedNystagmus']
        return f'{len(sel)}/{len(items)}'
    print(f'clips scored: {len(per)} (pos {len(pos)}, neg {len(neg)}, bad {len(bad)})')
    print(f'positives suspected raw={rate(pos,"tri_raw")} display={rate(pos,"tri_display")}')
    print(f'negatives suspected raw={rate(neg,"tri_raw")} display={rate(neg,"tri_display")} (false positives)')
    dok = [m for m in pos if 'dir_ok' in m]
    print(f'direction among H-suspected positives: '
          f'{sum(m["dir_ok"] for m in dok)}/{len(dok)}')
    be = [m['beat_err_abs'] for m in pos if 'beat_err_abs' in m]
    if be:
        print(f'beat |err|: median {np.median(be):.0f}, mean {np.mean(be):.1f}, max {max(be)}')
    rm = [m['rmse_h'] for m in per.values() if 'rmse_h' in m]
    ar = [m['amp_ratio_h'] for m in pos if 'amp_ratio_h' in m]
    if rm: print(f'RMSE_h all: median {np.median(rm):.4f} u, max {max(rm):.4f}')
    if ar: print(f'amplitude ratio positives: median {np.median(ar):.2f}, '
                 f'min {min(ar):.2f}, max {max(ar):.2f}')
    print('found_rate by clip:')
    for m in per.values():
        print(f'  {m["clip_id"]}: {m["found_rate"]:.2%} raw={m["score"]["tri_raw"]} '
              f'disp={m["score"]["tri_display"]} gate={m["score"]["gate_reason"]}')
    print('WROTE', args.out)


if __name__ == '__main__':
    main()
