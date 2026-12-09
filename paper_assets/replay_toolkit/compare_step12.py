#!/usr/bin/env python3
"""FM3 replay pipeline: isomorphism comparison against step 12.

Compares the replay pipeline's output on the step-12 synthetic clips
against the two archived references, and decomposes the differences:

  A. EXTRACTION agreement - replay u-series CSV vs the archived
     series CSV (same extractor lineage, same mediapipe 1.2.3, same
     model): per-clip presence agreement, u RMSE / max |diff| over
     frames where both have a mesh. This isolates desktop-extraction
     reproducibility.
  B. SCORE agreement, live gate line - replay result (current app
     code, liveStream line 0.028) vs (i) the archived 2026-11-12
     scores and (ii) the 2026-11-21 audit re-run scores. Any
     disagreement here, given A ~ 0, is app-code drift (the audit
     fixes), NOT pipeline error - the comparison reports it as such.
  C. TRUTH tallies - replay display verdicts (offline line AND live
     line) against the clips' truth JSONs: positive detection,
     negative cleanliness, per-frequency detection, direction
     agreement among detected positives.

Usage:
  compare_step12.py --out <replay_out_dir> \
      --clips <truth clip dir> --archived-series <dir> \
      --archived-scores <dir> --audit-scores <dir> \
      [--report <path.json>]
"""
import argparse, csv, glob, json, os

import numpy as np


def load_series(path):
    rows = []
    with open(path) as fp:
        for r in csv.DictReader(fp):
            rows.append(r)
    return rows


def series_agreement(mine, arch):
    n = min(len(mine), len(arch))
    both, either, diffs = 0, 0, []
    for i in range(n):
        a = [arch[i][k] for k in ('lx', 'ly', 'rx', 'ry')]
        b = [mine[i][k] for k in ('lx', 'ly', 'rx', 'ry')]
        pa, pb = any(v != '' for v in a), any(v != '' for v in b)
        if pa and pb:
            both += 1
            for x, y in zip(a, b):
                if x != '' and y != '':
                    diffs.append(abs(float(x) - float(y)))
        elif pa or pb:
            either += 1
    d = np.array(diffs) if diffs else np.array([0.0])
    return {'frames_compared': n, 'both_present': both,
            'presence_mismatch': either,
            'u_rmse': round(float(np.sqrt((d ** 2).mean())), 5),
            'u_max_absdiff': round(float(d.max()), 5)}


def score_agreement(mine, ref):
    keys = [k for k in mine if k in ref]
    tri = sum(1 for k in keys
              if mine[k]['tri_raw'] == ref[k].get('tri_raw'))
    gate = sum(1 for k in keys
               if mine[k]['gate_reason'] == ref[k].get('gate_reason'))
    beats = sum(1 for k in keys
                if mine[k]['beats_h'] == ref[k].get('beats_h'))
    sd = [abs(mine[k]['sigma_u_h'] - ref[k]['sigma_u_h']) for k in keys
          if mine[k].get('sigma_u_h') is not None
          and ref[k].get('sigma_u_h') is not None]
    dirm = [k for k in keys
            if mine[k].get('dir_h') is not None
            and ref[k].get('dir_h') is not None]
    return {'clips': len(keys), 'tri_raw_match': tri,
            'gate_match': gate, 'beats_h_match': beats,
            'sigma_absdiff_median': round(float(np.median(sd)), 5)
            if sd else None,
            'sigma_absdiff_max': round(float(np.max(sd)), 5)
            if sd else None,
            'dir_comparable': len(dirm),
            'dir_match': sum(1 for k in dirm
                             if mine[k]['dir_h'] == ref[k]['dir_h']),
            'mismatch_clips': [k for k in keys
                               if mine[k]['tri_raw']
                               != ref[k].get('tri_raw')]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--out', required=True, help='replay out dir')
    ap.add_argument('--clips', required=True)
    ap.add_argument('--archived-series', required=True)
    ap.add_argument('--archived-scores', required=True)
    ap.add_argument('--audit-scores', required=True)
    ap.add_argument('--report', default=None)
    args = ap.parse_args()

    results = json.load(open(os.path.join(args.out, 'results.json')))
    live = {k: {'tri_raw': v['live']['tri_raw'],
                'gate_reason': v['live']['gate_reason'],
                'beats_h': v['live']['beats_h'],
                'sigma_u_h': v['live']['sigma_u_h'],
                'dir_h': v['live']['dir_h_image']}
            for k, v in results.items()}

    def load_scores(d):
        out = {}
        for f in glob.glob(os.path.join(d, '*.json')):
            s = json.load(open(f))
            if 'clip_id' in s:
                out[s['clip_id']] = s
        return out

    archived = load_scores(args.archived_scores)
    audit = load_scores(args.audit_scores)

    # A. extraction agreement
    per_series, worst = {}, []
    for cid in sorted(results):
        mine = load_series(os.path.join(args.out, 'frames', cid + '.csv'))
        arch = load_series(os.path.join(args.archived_series, cid + '.csv'))
        sa = series_agreement(mine, arch)
        per_series[cid] = sa
        worst.append((sa['u_rmse'], cid))
    worst.sort(reverse=True)

    # C. truth tallies
    def tally(line):
        pos = pos_det = neg = neg_clean = 0
        by_freq, dir_ok, dir_tot = {}, 0, 0
        for tj in sorted(glob.glob(os.path.join(args.clips, '*.json'))):
            t = json.load(open(tj))
            cid = t['clip_id']
            if cid not in results:
                continue
            disp = results[cid][line]['tri_display']
            if t['category'] == 'positive':
                pos += 1
                f = t.get('freq_hz')
                by_freq.setdefault(f, [0, 0])
                by_freq[f][1] += 1
                if disp == 'suspectedNystagmus':
                    pos_det += 1
                    by_freq[f][0] += 1
                    dir_tot += 1
                    if results[cid][line]['dir_h_image'] == \
                            t.get('direction'):
                        dir_ok += 1
            elif t['category'] == 'negative':
                neg += 1
                if disp != 'suspectedNystagmus':
                    neg_clean += 1
        return {'positives': f'{pos_det}/{pos}', 'negatives_clean':
                f'{neg_clean}/{neg}',
                'by_freq': {str(k): f'{v[0]}/{v[1]}'
                            for k, v in sorted(by_freq.items(),
                                               key=lambda x: str(x[0]))},
                'direction_among_detected': f'{dir_ok}/{dir_tot}'}

    report = {
        'A_extraction_vs_archived_series': {
            'clips': len(per_series),
            'total_presence_mismatch_frames': sum(
                v['presence_mismatch'] for v in per_series.values()),
            'u_rmse_median': round(float(np.median(
                [v['u_rmse'] for v in per_series.values()])), 5),
            'u_rmse_max': worst[0][0] if worst else None,
            'worst_clips': [c for _, c in worst[:5]],
            'per_clip': per_series},
        'B_score_agreement_live_line': {
            'vs_archived_2026_11_12': score_agreement(live, archived),
            'vs_audit_rerun_2026_11_21': score_agreement(live, audit)},
        'C_truth_tallies': {'offline_line': tally('offline'),
                            'live_line': tally('live')},
    }
    rp = args.report or os.path.join(args.out, 'comparison.json')
    with open(rp, 'w') as fp:
        json.dump(report, fp, indent=1)
    print(json.dumps({k: (v if k != 'A_extraction_vs_archived_series'
                          else {kk: vv for kk, vv in v.items()
                                if kk != 'per_clip'})
                      for k, v in report.items()}, indent=1))
    print('report:', rp)


if __name__ == '__main__':
    main()
