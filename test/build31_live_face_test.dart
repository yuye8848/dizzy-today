// Build31 item 2: the live face verdict's truthfulness
// reconstruction. Device evidence (user, build30): the face
// stayed in frame for a whole recording, the saved frames
// analysed clean end-to-end afterwards - and the live chip
// still cried "no face" partway in. The chain: under
// recording load, detector completions gap past the freshness
// window; the old display path read FaceVerdictTracker
// .gradeAt, whose expiry FABRICATES noFace from missing data,
// and the hysteresis' clock path then confirmed the
// fabrication. Silence became a verdict.
//
// The doctrine pinned here: noFace is claimed ONLY from real
// no-face completions (through the build29 hysteresis);
// missing data presents as DETECTING with the last grade
// kept. Plus the load half of the fix: the sampler period is
// a named, floored constant, and detection runs on a
// downsampled frame (pure functions, pinned below). And the
// diagnostics gain stall segments, so the next such report
// is answered from the recording's own sidecar.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/nv21.dart';
import 'package:dizzy_today/qc_logic.dart';

void main() {
  group('LiveFaceDisplay', () {
    test('opens detecting: no completions, no claim', () {
      final d = LiveFaceDisplay();
      expect(d.hasCompleted, isFalse);
      expect(d.kindAt(0), FaceDisplayKind.detecting);
      expect(d.kindAt(10000), FaceDisplayKind.detecting);
    });

    test('a face completion presents face while fresh, detecting after',
        () {
      final d = LiveFaceDisplay();
      d.onCompleted(FaceGrade.ok, 1000);
      expect(d.kindAt(1000), FaceDisplayKind.face);
      expect(d.kindAt(2500), FaceDisplayKind.face,
          reason: 'exactly at the freshness window edge');
      expect(d.kindAt(2501), FaceDisplayKind.detecting);
      expect(d.grade, FaceGrade.ok,
          reason: 'the grade is kept across the stall, unclaimed');
    });

    test('noFace requires REAL no-face completions, hysteresis-confirmed',
        () {
      final d = LiveFaceDisplay();
      d.onCompleted(FaceGrade.ok, 0);
      d.onCompleted(FaceGrade.noFace, 500);
      expect(d.kindAt(500), FaceDisplayKind.face,
          reason: 'one real no-face result does not confirm');
      d.onCompleted(FaceGrade.noFace, 1000);
      expect(d.kindAt(1000), FaceDisplayKind.noFace);
      expect(d.grade, FaceGrade.noFace);
    });

    test('a 5 s result interruption NEVER presents noFace', () {
      // The build30 failure, replayed as a sequence: a face
      // completion, then the stream goes silent for 5 s.
      final d = LiveFaceDisplay();
      d.onCompleted(FaceGrade.ok, 0);
      for (var t = 0; t <= 5000; t += 100) {
        expect(d.kindAt(t), isNot(FaceDisplayKind.noFace),
            reason: 't=$t: silence is not a verdict');
        expect(
            d.kindAt(t),
            t <= 1500
                ? FaceDisplayKind.face
                : FaceDisplayKind.detecting,
            reason: 't=$t');
      }
      // And when results resume with real no-face evidence,
      // the claim is earned then - not retroactively.
      d.onCompleted(FaceGrade.noFace, 5100);
      expect(d.kindAt(5100), FaceDisplayKind.face,
          reason: 'first real no-face result: unconfirmed');
      d.onCompleted(FaceGrade.noFace, 5600);
      expect(d.kindAt(5600), FaceDisplayKind.noFace);
    });

    test('confirmed noFace also ages into detecting, grade kept', () {
      final d = LiveFaceDisplay();
      d.onCompleted(FaceGrade.noFace, 0);
      d.onCompleted(FaceGrade.noFace, 100);
      expect(d.kindAt(100), FaceDisplayKind.noFace);
      expect(d.kindAt(2000), FaceDisplayKind.detecting,
          reason: 'even a real verdict goes stale honestly');
      expect(d.grade, FaceGrade.noFace);
      // Recovery is instant on the next face result.
      d.onCompleted(FaceGrade.tooClose, 2100);
      expect(d.kindAt(2100), FaceDisplayKind.face);
      expect(d.grade, FaceGrade.tooClose);
    });

    test('face-present sub-grades all present as face', () {
      for (final g in [
        FaceGrade.ok,
        FaceGrade.tooClose,
        FaceGrade.eyesNotVisible,
      ]) {
        final d = LiveFaceDisplay();
        d.onCompleted(g, 0);
        expect(d.kindAt(0), FaceDisplayKind.face, reason: '$g');
        expect(d.grade, g);
      }
    });
  });

  group('QcDiagnostics stall segments', () {
    test('gaps past the threshold are recorded with offsets', () {
      final d = QcDiagnostics()..reset(1000);
      d.onCheckCompleted(120, nowMs: 1100); // gap 100: no stall
      d.onCheckCompleted(130, nowMs: 1300); // gap 200: no stall
      d.onCheckCompleted(900, nowMs: 6000); // gap 4700: stall
      final j = d.toJson(6200);
      final stalls = j['stalls'] as Map<String, dynamic>;
      expect(stalls['count'], 1);
      expect(stalls['total_ms'], 4700);
      expect(stalls['max_ms'], 4700);
      expect(stalls['segments'], [
        {'start_ms': 300, 'dur_ms': 4700},
      ]);
    });

    test('a stall still open at write time is accounted, not lost', () {
      final d = QcDiagnostics()..reset(0);
      d.onCheckCompleted(100, nowMs: 100);
      final j = d.toJson(5000); // 4900 ms of silence since
      final stalls = j['stalls'] as Map<String, dynamic>;
      expect(stalls['count'], 1);
      expect(stalls['segments'], [
        {'start_ms': 100, 'dur_ms': 4900},
      ]);
    });

    test('clock-less completions (build29 style) record no stalls', () {
      final d = QcDiagnostics()..reset(0);
      d.onCheckCompleted(100);
      d.onCheckCompleted(200);
      final j = d.toJson(1000);
      expect((j['stalls'] as Map)['count'], 0);
    });

    test('detecting dwell is accounted under its own key', () {
      final d = QcDiagnostics()..reset(0);
      d.onDisplayKind(FaceDisplayKind.face, FaceGrade.ok, 0);
      d.onDisplayKind(FaceDisplayKind.detecting, FaceGrade.ok, 1000);
      d.onDisplayKind(FaceDisplayKind.face, FaceGrade.ok, 3000);
      final j = d.toJson(4000);
      expect(j['grade_transitions'], 2);
      expect(j['grade_dwell_ms'], {'ok': 2000, 'detecting': 2000});
    });
  });

  group('sampler period', () {
    test('the named period respects the 300 ms load floor', () {
      expect(kQcSamplePeriodMs, greaterThanOrEqualTo(300));
    });
  });

  group('NV21 downsampling', () {
    test('factor brings the larger dimension under the cap', () {
      expect(nv21DownsampleFactor(1280, 720), 3); // 1280/480 -> 3
      expect(nv21DownsampleFactor(720, 1280), 3);
      expect(nv21DownsampleFactor(640, 480), 2);
      expect(nv21DownsampleFactor(480, 320), 1);
      expect(nv21DownsampleFactor(320, 240), 1);
      expect(nv21DownsampleFactor(1920, 1080), 4);
    });

    Uint8List patternNv21(int w, int h) {
      final out = Uint8List(w * h * 3 ~/ 2);
      for (var i = 0; i < w * h; i++) {
        out[i] = i % 251;
      }
      for (var i = w * h; i < out.length; i++) {
        out[i] = (i * 7) % 253;
      }
      return out;
    }

    test('factor 2 point-samples Y and VU on their own grids', () {
      final src = patternNv21(8, 4);
      final ds = downsampleNv21(src, 8, 4, 2);
      expect(ds.width, 4);
      expect(ds.height, 2);
      // Y: out(r,c) = src(2r, 2c) = (2r*8 + 2c) % 251.
      expect(ds.bytes[0], src[0]);
      expect(ds.bytes[1], src[2]);
      expect(ds.bytes[2], src[4]);
      expect(ds.bytes[3], src[6]);
      expect(ds.bytes[4], src[16]);
      expect(ds.bytes[7], src[22]);
      // VU: chroma grid is 4x2 pairs; out pair (0,1) is src
      // pair (0,2): byte offset 32 + 2*2 = 36.
      expect(ds.bytes[8], src[32]);
      expect(ds.bytes[9], src[33]);
      expect(ds.bytes[10], src[36]);
      expect(ds.bytes[11], src[37]);
      expect(ds.bytes.length, 4 * 2 * 3 ~/ 2);
    });

    test('factor 1 and degenerate inputs pass through unchanged', () {
      final src = patternNv21(8, 4);
      final same = downsampleNv21(src, 8, 4, 1);
      expect(same.bytes, src);
      expect(same.width, 8);
      final odd = downsampleNv21(src, 7, 4, 2);
      expect(odd.width, 7, reason: 'odd width: no subsample');
      final tiny = downsampleNv21(src, 8, 4, 8);
      expect(tiny.width, 8, reason: 'output would vanish: no subsample');
    });
  });
}
