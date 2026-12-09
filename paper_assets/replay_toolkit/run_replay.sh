#!/bin/bash
# FM3 replay pipeline driver (Phase 2, 2026-11-22).
#
#   run_replay.sh <clips_dir> [out_dir]
#
# Runs the full desktop replay for every .mp4 in <clips_dir>:
#   1. extract_frames.py  (sc-env Python: plan-sample -> OpenCV ->
#      MediaPipe Tasks landmarker -> sidecar-format frame lists)
#   2. replay_harness_test.dart inside a SCRATCH copy of app-src
#      (the canonical repo is never modified): framesFromJson ->
#      analyzeCapture under both gate lines -> result JSONs +
#      app waveSidecar files.
#
# Env overrides:
#   FM3_PY       python with mediapipe+opencv (default: VPS2 sc-env)
#   FLUTTER_BIN  flutter binary (default: VPS2 /root/dev-env flutter)
#   FM3_MODEL    face_landmarker.task path (default /root/fm3/models)
#   APP_SRC_DIR  app-src tree to analyse with (default: the sibling
#                app-src of this replay/ dir). NOTE: the VPS2 box also
#                carries a STALE app-src checkout at /root/fm3/app-src
#                (route-A era) - when running there, first sync the
#                current source next to replay/ and point this at it.
#   TARGET_FPS / MAX_FRAMES / MAX_WIDTH   extraction plan (defaults
#                are the route-A build18口径: 20 / 1200 / 1280)
set -e
REPLAY_DIR=$(cd "$(dirname "$0")" && pwd)
PROJECT_DIR=$(dirname "$REPLAY_DIR")
CLIPS=${1:?usage: run_replay.sh <clips_dir> [out_dir]}
OUT=${2:-$REPLAY_DIR/out}
PY=${FM3_PY:-/root/micromamba-root/envs/sc-env/bin/python}
FLUTTER=${FLUTTER_BIN:-/root/dev-env/flutter/bin/flutter}
MODEL=${FM3_MODEL:-/root/fm3/models/face_landmarker.task}

mkdir -p "$OUT/frames" "$OUT/results"

echo "== [1/3] extract =="
"$PY" "$REPLAY_DIR/extract_frames.py" \
  --clips "$CLIPS" --out "$OUT/frames" --model "$MODEL" \
  --target-fps "${TARGET_FPS:-20}" \
  --max-frames "${MAX_FRAMES:-1200}" \
  --max-width "${MAX_WIDTH:-1280}"

echo "== [2/3] manifest =="
"$PY" - "$OUT" <<'EOF'
import glob, json, os, sys
out = sys.argv[1]
clips = []
for fj in sorted(glob.glob(os.path.join(out, 'frames', '*.frames.json'))):
    cid = os.path.basename(fj).replace('.frames.json', '')
    clips.append({'id': cid, 'frames': fj,
                  'out': os.path.join(out, 'results', cid + '.result.json'),
                  'sidecar': os.path.join(out, 'results',
                                          cid + '.wave.json')})
with open(os.path.join(out, 'manifest.json'), 'w') as fp:
    json.dump({'clips': clips}, fp, indent=1)
print(f'manifest: {len(clips)} clips')
EOF

echo "== [3/3] analyze (app code, scratch copy) =="
APP_SRC_DIR=${APP_SRC_DIR:-$PROJECT_DIR/app-src}
WS="$REPLAY_DIR/.ws"
rm -rf "$WS"
mkdir -p "$WS"
(cd "$APP_SRC_DIR" && \
  tar --exclude=.git --exclude=.dart_tool --exclude=build -cf - .) | \
  (mkdir -p "$WS/app-src" && cd "$WS/app-src" && tar -xf -)
cp "$REPLAY_DIR/harness/replay_harness_test.dart" "$WS/app-src/test/"
# Provenance of the analysis code actually run.
{ git -C "$APP_SRC_DIR" rev-parse HEAD 2>/dev/null || echo unknown; \
  sha256sum "$APP_SRC_DIR/lib/iris_capture.dart" \
            "$APP_SRC_DIR/lib/iris_waveform_v3.dart"; } \
  > "$OUT/run_meta.txt" || true
cd "$WS/app-src"
REPLAY_MANIFEST="$OUT/manifest.json" "$FLUTTER" test \
  test/replay_harness_test.dart 2>&1 | tee "$OUT/harness.log" | \
  grep -E 'REPLAY|All tests|Some tests' || true
echo "results in $OUT/results (combined: $OUT/results.json)"
