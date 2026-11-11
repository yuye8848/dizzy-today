// Adapter tests: 478-point landmarks -> FrameLandmarks (5-point iris
// fit), plus an end-to-end run through the v3 detector on synthetic
// landmark frames carrying a known sawtooth.
import 'dart:math' as math;
import 'dart:ui';

import 'package:dizzy_today/iris_adapter.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:flutter_test/flutter_test.dart';

/// Build a 478-point frame in a 1000x1000 image. Eyes: left canthi
/// outer(33)=(300,500) inner(133)=(420,500); right inner(362)=(580,500)
/// outer(263)=(700,500). Iris centres at eye centres + [dispPx].
/// Contour points sit on a 12 px circle around each centre.
List<Offset> makeFrame(double dispPx) {
  final lm = List<Offset>.filled(478, const Offset(10, 10));
  lm[33] = const Offset(300, 500);
  lm[133] = const Offset(420, 500);
  lm[362] = const Offset(580, 500);
  lm[263] = const Offset(700, 500);
  void iris(int centre, List<int> contour, double cx) {
    lm[centre] = Offset(cx + dispPx, 500);
    for (int k = 0; k < contour.length; k++) {
      final a = k * math.pi / 2;
      lm[contour[k]] =
          Offset(cx + dispPx + 12 * math.cos(a), 500 + 12 * math.sin(a));
    }
  }

  iris(468, const [469, 470, 471, 472], 360);
  iris(473, const [474, 475, 476, 477], 640);
  return lm;
}

void main() {
  test('adapter normalizes and fits the iris centroid', () {
    final f = frameFromLandmarks(makeFrame(0), const Size(1000, 1000), 42);
    expect(f, isNotNull);
    expect(f!.tMs, 42);
    // Contour points are symmetric, so the fit equals the centre point.
    expect(f.irisL!.x, closeTo(0.36, 1e-9));
    expect(f.irisL!.y, closeTo(0.50, 1e-9));
    expect(f.irisR!.x, closeTo(0.64, 1e-9));
    expect(f.canthusLi!.x, closeTo(0.42, 1e-9));
    expect(f.canthusRo!.x, closeTo(0.70, 1e-9));
  });

  test('adapter tracks a displaced iris', () {
    final f = frameFromLandmarks(makeFrame(24), const Size(1000, 1000), 0);
    expect(f!.irisL!.x, closeTo(0.384, 1e-9));
    expect(f.irisR!.x, closeTo(0.664, 1e-9));
  });

  test('adapter rejects short landmark lists', () {
    expect(
        frameFromLandmarks(
            List<Offset>.filled(100, Offset.zero), const Size(1000, 1000), 0),
        isNull);
  });

  test('end to end: synthetic sawtooth frames -> v3 suspected', () {
    // SPV 20 deg/s at 2 Hz through the audit geometry: excursion
    // 10.5*sin(10deg)/30 = 0.0608 u/s slow slope; per-beat travel
    // 0.0608*(0.5-0.04) = 0.028... use SPV 40 @ 2 Hz for a clear cell:
    // slope 0.1197 u/s, travel 0.055 u. Eye width 120 px in this frame.
    double saw(double t) {
      const period = 0.5, fast = 0.04;
      const slopeU = 0.1197;
      final exc = slopeU * (period - fast);
      final ph = t % period;
      if (ph < period - fast) return -exc / 2 + slopeU * ph;
      final k = (ph - (period - fast)) / fast;
      return exc / 2 - exc * k;
    }

    final rnd = math.Random(5);
    double jitter() => (rnd.nextDouble() + rnd.nextDouble() - 1) * 1.2;
    final frames = <FrameLandmarks>[];
    for (int i = 0; i < 600; i++) {
      final t = i / 30.0;
      final lm = makeFrame(saw(t) * 120);
      // Apply small per-point jitter to the iris points only.
      for (final idx in [468, 469, 470, 471, 472, 473, 474, 475, 476, 477]) {
        lm[idx] = lm[idx] + Offset(jitter(), jitter());
      }
      final f = frameFromLandmarks(lm, const Size(1000, 1000), (t * 1000).round());
      if (f != null) frames.add(f);
    }
    final r = analyzeIrisSeriesV3(frames);
    expect(r.horizontal.triState, TriState.suspectedNystagmus);
    expect(r.horizontal.fastPhaseDirection, 'left');
  });
}
