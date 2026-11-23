// Build28 (item 7): graded fill-light policy + brightness ramp
// (lib/qc_logic.dart). Constructed frame statistics only - what
// the policy DECIDES from a frame's numbers is pinned here; how
// much a given phone's screen actually lifts the camera image is
// a device question and is deliberately not asserted.
//  * the demand bands reuse the project's existing light lines
//    (dark line mean 40 / crushed fraction 0.60; clearly-bright
//    mean 64 / fraction 0.30);
//  * darkening is adopted at once, brightening descends one
//    level per full streak, so a band-edge scene cannot pump
//    the level the way the pre-build23 binary fill oscillated;
//  * the ramp moves in bounded steps and reports its fraction
//    for the surround, so level changes are never a flash.
import 'package:flutter_test/flutter_test.dart';
import 'package:dizzy_today/qc_logic.dart';

void main() {
  group('fill demand truth table', () {
    test('bright room needs nothing', () {
      expect(FillLightPolicy.demandFor(140, 0.0), 0);
      expect(FillLightPolicy.demandFor(70, 0.10), 0);
      expect(FillLightPolicy.demandFor(64, 0.29), 0);
    });

    test('weak band: dim but over the dark lines', () {
      expect(FillLightPolicy.demandFor(55.9, 0.0), 1);
      expect(FillLightPolicy.demandFor(50, 0.05), 1);
      expect(FillLightPolicy.demandFor(90, 0.30), 1); // shadowed third
      expect(FillLightPolicy.demandFor(40, 0.0), 1); // on the line: not under it
    });

    test('medium band: the build23 dark lines', () {
      expect(FillLightPolicy.demandFor(39.9, 0.0), 2);
      expect(FillLightPolicy.demandFor(30, 0.0), 2);
      expect(FillLightPolicy.demandFor(120, 0.61), 2); // crushed face, bright room
      expect(FillLightPolicy.demandFor(24, 0.0), 2); // on the deep line: not under
    });

    test('strong band: deep dark or almost fully crushed', () {
      expect(FillLightPolicy.demandFor(23.9, 0.0), 3);
      expect(FillLightPolicy.demandFor(5, 1.0), 3);
      expect(FillLightPolicy.demandFor(120, 0.86), 3);
      expect(FillLightPolicy.demandFor(120, 0.85), 2); // on the line: not over
    });

    test('level brightness ladder', () {
      expect(FillLightPolicy.brightnessFor(0), isNull);
      expect(FillLightPolicy.brightnessFor(1), 0.55);
      expect(FillLightPolicy.brightnessFor(2), 0.80);
      expect(FillLightPolicy.brightnessFor(3), 1.0);
    });
  });

  group('fill policy dynamics', () {
    test('darkening is adopted immediately, even 0 -> 3', () {
      final p = FillLightPolicy();
      expect(p.update(140, 0.0), 0);
      expect(p.update(10, 0.9), 3);
    });

    test('brightening descends one level per full streak', () {
      final p = FillLightPolicy();
      p.update(10, 0.9); // level 3
      expect(p.level, 3);
      // Two bright samples are not enough.
      expect(p.update(140, 0.0), 3);
      expect(p.update(140, 0.0), 3);
      // Third completes the streak: down ONE level, not to zero.
      expect(p.update(140, 0.0), 2);
      expect(p.update(140, 0.0), 2);
      expect(p.update(140, 0.0), 2);
      expect(p.update(140, 0.0), 1);
      expect(p.update(140, 0.0), 1);
      expect(p.update(140, 0.0), 1);
      expect(p.update(140, 0.0), 0);
    });

    test('a sample at the current demand resets the bright streak', () {
      final p = FillLightPolicy();
      p.update(30, 0.0); // level 2
      p.update(140, 0.0); // streak 1
      p.update(140, 0.0); // streak 2
      p.update(30, 0.0); // demand == level: streak cleared
      expect(p.update(140, 0.0), 2); // streak 1 again - no descent
      expect(p.update(140, 0.0), 2);
      expect(p.update(140, 0.0), 1); // third consecutive: descend
    });

    test('band-edge alternation cannot pump the level', () {
      // Mean straddling the 40 dark line at the 2 Hz sampler rate:
      // the pre-build23 binary fill flashed on exactly this input.
      final p = FillLightPolicy();
      p.update(30, 0.0); // settle at level 2
      for (var i = 0; i < 20; i++) {
        p.update(i.isEven ? 39.0 : 41.0, 0.0);
      }
      expect(p.level, 2);
    });

    test('reset returns to off', () {
      final p = FillLightPolicy();
      p.update(10, 0.9);
      p.reset();
      expect(p.level, 0);
      expect(p.update(140, 0.0), 0);
    });
  });

  group('fill brightness ramp', () {
    test('steps are bounded, monotone, and land exactly', () {
      final r = FillBrightnessRamp(restValue: 0.35)..target = 1.0;
      var prev = r.value;
      var steps = 0;
      while (!r.settled) {
        final v = r.step();
        expect(v, isNotNull);
        expect(v! - prev, greaterThan(0));
        expect(v - prev, lessThanOrEqualTo(0.04 + 1e-9));
        prev = v;
        steps++;
        expect(steps, lessThan(100)); // must terminate
      }
      expect(r.value, 1.0);
      expect(r.step(), isNull); // settled: no more movement
    });

    test('downward ramp is symmetric', () {
      final r = FillBrightnessRamp(restValue: 0.35)
        ..value = 1.0
        ..target = 0.35;
      var prev = r.value;
      while (!r.settled) {
        final v = r.step()!;
        expect(v, lessThan(prev));
        expect(prev - v, lessThanOrEqualTo(0.04 + 1e-9));
        prev = v;
      }
      expect(r.value, 0.35);
    });

    test('fraction expresses rest..max for the surround', () {
      final r = FillBrightnessRamp(restValue: 0.4);
      expect(r.fraction, 0.0);
      r.value = 0.7;
      expect(r.fraction, closeTo(0.5, 1e-9));
      r.value = 1.0;
      expect(r.fraction, 1.0);
    });

    test('snap lands on the target at once (record-start freeze)', () {
      final r = FillBrightnessRamp(restValue: 0.35)..target = 0.8;
      r.step();
      expect(r.settled, isFalse);
      r.snap();
      expect(r.value, 0.8);
      expect(r.settled, isTrue);
    });

    test('rest at maximum leaves no headroom: fraction stays 0', () {
      final r = FillBrightnessRamp(restValue: 1.0)..target = 1.0;
      expect(r.fraction, 0.0);
      expect(r.settled, isTrue);
    });
  });
}
