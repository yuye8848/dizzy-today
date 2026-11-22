// Build21: validFps median-delta-t calibre (A/B batch 2026-11-22,
// candidate 0, adopted and integrated here as formal tests).
//
// Through build20 validFps was (count - 1) / span of the counted
// (usable, de-duplicated) frames. The span form is dragged below
// the true sampling rate by every dropped-frame gap and by
// end-point arithmetic on short clips - clinical reference CR-03
// measured 19.976 against a 20 fps plan and lost its verdict to
// the fps gate by 0.024. The estimator now reads 1000 / median
// inter-frame gap of the same counted frames.
//
// These five constructions are the A/B probe set
// (ab_batch_2026-11-22/work/ab_fps_probe_test.dart, evidence in
// evidence/fps_probe.csv) converted to assertions. The span-form
// readings are quoted in each test for contrast; only the median
// readings are asserted. Geometry carries a small deterministic
// jitter so consecutive frames are not bit-identical (validFps
// de-duplicates identical frames); construction C repeats geometry
// deliberately.

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:flutter_test/flutter_test.dart';

FrameLandmarks _mk(int tMs, double j) => FrameLandmarks(
      tMs: tMs,
      irisL: Pt(0.36 + j, 0.50),
      irisR: Pt(0.66 + j, 0.50),
      canthusLi: Pt(0.30, 0.50),
      canthusLo: Pt(0.42, 0.50),
      canthusRi: Pt(0.60, 0.50),
      canthusRo: Pt(0.72, 0.50),
      confidence: 1.0,
    );

double _jit(int i) => (i % 7) * 0.0004;

void main() {
  group('validFps median-dt calibre (build21)', () {
    test('A equidistant 20 fps reads 20.000 (span form also 20.000)',
        () {
      final a = [for (var i = 0; i < 300; i++) _mk(i * 50, _jit(i))];
      expect(validFps(a), closeTo(20.0, 1e-9));
    });

    test('B a single 600 ms mid-series gap no longer drags the rate '
        '(span form read 19.197)', () {
      final b = [
        for (var i = 0; i < 300; i++)
          if (i * 50 < 7000 || i * 50 >= 7600) _mk(i * 50, _jit(i))
      ];
      expect(validFps(b), closeTo(20.0, 1e-9));
    });

    test('C a 10 fps source duplicated frame-by-frame still reads '
        '10.000 - de-duplication dominates, the median does not '
        'let repeated frames inflate the rate', () {
      final c = <FrameLandmarks>[];
      for (var k = 0; k < 150; k++) {
        c.add(_mk(k * 100, _jit(k)));
        c.add(_mk(k * 100 + 50, _jit(k))); // identical geometry, later t
      }
      expect(validFps(c), closeTo(10.0, 1e-9));
    });

    test('D 5% sparse drops read 20.000 (span form read 19.060)',
        () {
      final d = [
        for (var i = 0; i < 300; i++)
          if (i % 20 != 19) _mk(i * 50, _jit(i))
      ];
      expect(validFps(d), closeTo(20.0, 1e-9));
    });

    test('E clustered survival reads 20.000 - THE KNOWN COST, '
        'pinned deliberately: the median reads the MODAL rate, so '
        'a capture whose usable frames survive as one dense 20 fps '
        'cluster (first 7.5 s) followed by a 2 fps tail passes the '
        'fps gate on its surviving cluster (span form read '
        '11.310). The verdict then stands on the surviving '
        'segments: the detector judges per gap-bounded segment '
        'and validFraction / frame counts remain in the sidecar '
        'for audit. This expectation documents the trade-off the '
        'A/B verdict accepted; it is not an oversight.', () {
      final e = <FrameLandmarks>[
        for (var i = 0; i < 150; i++) _mk(i * 50, _jit(i)),
        for (var k = 0; k < 15; k++) _mk(7500 + k * 500, _jit(200 + k)),
      ];
      expect(validFps(e), closeTo(20.0, 1e-9));
    });

    test('degenerate inputs still abstain to 0', () {
      expect(validFps(const []), 0);
      expect(validFps([_mk(0, 0)]), 0);
      // Every frame identical: de-duplication leaves a single
      // counted frame, so there is no interval to read.
      final same = [for (var i = 0; i < 50; i++) _mk(i * 50, 0.001)];
      expect(validFps(same), 0);
    });

    test('sidecar records the fps calibre (fps_basis = median_dt)',
        () {
      final frames = [
        for (var i = 0; i < 300; i++) _mk(i * 50, _jit(i))
      ];
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      final sc = waveSidecar(frames, a, mode: 'test');
      expect(sc['fps_basis'], 'median_dt');
      expect(sc['fps'], closeTo(20.0, 1e-9));
    });
  });
}
