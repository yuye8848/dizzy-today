#!/usr/bin/env python3
"""FM3 replay pipeline, chain-noise probe (Phase 2, deliverable 3).

For any mp4 (a phone recording, a synthetic clip, a clinical video):
  (a) encoding report - codec, stream bitrate, overall bitrate
      (8 * file size / duration), resolution, frame rate, keyframe
      interval (mean/max over I-frame timestamps). There is no
      ffprobe on the fleet's VPS2, so this parses the imageio-ffmpeg
      binary's output (override with FFMPEG_BIN); the tool used is
      recorded in the output.
  (b) duplicate-frame statistics aligned with the app口径: with
      --frames <clip>.frames.json, consecutive frame pairs whose six
      landmark points are bit-identical (the app's framesIdentical,
      iris_waveform.dart) - the same number the replay harness
      computes in Dart from the same file, so the two cross-check.

Usage:
  probe_mp4.py <file.mp4 | dir> [--frames <frames.json>] [--out dir]
               [--no-keyframes]
Writes <id>.probe.json per clip (into --out, default: alongside).
"""
import argparse, glob, json, os, re, subprocess, sys


def ffmpeg_exe():
    if os.environ.get('FFMPEG_BIN'):
        return os.environ['FFMPEG_BIN']
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        return 'ffmpeg'


def probe_one(mp4, exe, want_keyframes=True):
    err = subprocess.run([exe, '-i', mp4], capture_output=True,
                         text=True, timeout=60).stderr
    out = {'file': os.path.basename(mp4), 'tool': exe,
           'file_bytes': os.path.getsize(mp4)}
    m = re.search(r'Duration: (\d+):(\d+):([\d.]+), start: [\d.]+, '
                  r'bitrate: (\d+) kb/s', err)
    if m:
        h, mi, s = int(m.group(1)), int(m.group(2)), float(m.group(3))
        out['duration_s'] = round((h * 60 + mi) * 60 + s, 3)
        out['overall_bitrate_kbps'] = int(m.group(4))
    sm = re.search(r'Stream #\d+:\d+.*Video: (\S+).*?, (\d+)x(\d+).*?, '
                   r'(\d+) kb/s, ([\d.]+) fps', err)
    if sm:
        out['codec'] = sm.group(1)
        out['width'] = int(sm.group(2))
        out['height'] = int(sm.group(3))
        out['stream_bitrate_kbps'] = int(sm.group(4))
        out['fps'] = float(sm.group(5))
    if out.get('duration_s'):
        out['overall_bitrate_from_size_kbps'] = round(
            out['file_bytes'] * 8 / out['duration_s'] / 1000)
    if want_keyframes and out.get('duration_s'):
        p = subprocess.run(
            [exe, '-i', mp4, '-vf', "select='eq(pict_type,I)',showinfo",
             '-f', 'null', '-'],
            capture_output=True, text=True, timeout=600)
        times = [float(x) for x in
                 re.findall(r'pts_time:([\d.]+)', p.stderr)]
        times.sort()
        out['keyframe_count'] = len(times)
        if len(times) >= 2:
            iv = [b - a for a, b in zip(times, times[1:])]
            out['keyframe_interval_mean_s'] = round(sum(iv) / len(iv), 3)
            out['keyframe_interval_max_s'] = round(max(iv), 3)
    return out


def dup_pairs_from_frames(frames_path):
    """framesIdentical (iris_waveform.dart) recomputed in Python:
    consecutive frames whose six geometry points are all equal
    (null == null counts as equal, exactly as in Dart)."""
    frames = json.load(open(frames_path))
    keys = ('il', 'ir', 'cli', 'clo', 'cri', 'cro')
    dups = 0
    for a, b in zip(frames, frames[1:]):
        if all(a[k] == b[k] for k in keys):
            dups += 1
    return {'dup_pairs': dups, 'frames': len(frames),
            'dup_rate': round(dups / max(1, len(frames) - 1), 4)}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('input', help='an .mp4 file or a directory of them')
    ap.add_argument('--frames', default=None,
                    help='a .frames.json (single input) or a directory '
                         'of them (dir input), for dup statistics')
    ap.add_argument('--out', default=None)
    ap.add_argument('--no-keyframes', action='store_true')
    args = ap.parse_args()
    exe = ffmpeg_exe()
    if os.path.isdir(args.input):
        mp4s = sorted(glob.glob(os.path.join(args.input, '*.mp4')))
    else:
        mp4s = [args.input]
    outdir = args.out or (args.input if os.path.isdir(args.input) else
                          os.path.dirname(os.path.abspath(args.input)))
    os.makedirs(outdir, exist_ok=True)
    for mp4 in mp4s:
        cid = os.path.splitext(os.path.basename(mp4))[0]
        info = probe_one(mp4, exe, not args.no_keyframes)
        info['clip_id'] = cid
        fp = None
        if args.frames:
            cand = (os.path.join(args.frames, cid + '.frames.json')
                    if os.path.isdir(args.frames) else args.frames)
            if os.path.exists(cand):
                fp = cand
        if fp:
            info['landmark_dup'] = dup_pairs_from_frames(fp)
        with open(os.path.join(outdir, cid + '.probe.json'), 'w') as f:
            json.dump(info, f, indent=1)
        print(f"{cid}: codec={info.get('codec')} "
              f"{info.get('width')}x{info.get('height')} "
              f"fps={info.get('fps')} "
              f"stream={info.get('stream_bitrate_kbps')}kb/s "
              f"overall={info.get('overall_bitrate_kbps')}kb/s "
              f"kf_mean={info.get('keyframe_interval_mean_s')}s "
              f"dup={info.get('landmark_dup', {}).get('dup_pairs')}")
    print('DONE')


if __name__ == '__main__':
    main()
