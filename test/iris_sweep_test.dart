// Robustness sweep for the iris waveform pipeline (audit 2026-11-11).
//
// Renders synthetic nystagmus in CLINICAL units (SPV deg/s, frequency Hz)
// through a stated eye geometry, adds Gaussian landmark noise (sigma in
// eye-width units, applied to iris AND canthus points), blink dropouts,
// and runs the production analyzeIrisSeries() unchanged. Writes a CSV of
// outcomes so the detector's operating envelope is measured, not asserted.
//
// Geometry: inter-canthus width 30 mm, centre-of-rotation to iris plane
// 10.5 mm. excursionUnits = 10.5 * sin(excursionDeg) / 30, where
// excursionDeg = SPV / freq (slow-phase travel per beat).
//
// This is an engineering audit harness, not a product accuracy claim.

import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_waveform.dart';
import 'package:flutter_test/flutter_test.dart';

double unitsFromDeg(double deg) => 10.5 * math.sin(deg * math.pi / 180) / 30.0;

class Gauss {
  final math.Random _r;
  Gauss(this._r);
  double next() {
    // Box-Muller
    final u1 = math.max(_r.nextDouble(), 1e-9);
    final u2 = _r.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}

/// Sawtooth displacement in eye-width units: slow drift at spvUnits/s for
/// (1/f - fastDur) then a fast reset lasting fastDur seconds (linear).
double Function(double) sawtoothUnits(double freqHz, double spvDegPerSec) {
  final spvU = unitsFromDeg(spvDegPerSec); // approx: units per second near centre
  final period = 1.0 / freqHz;
  const fastDur = 0.04;
  final excursion = spvU * (period - fastDur);
  return (t) {
    final ph = (t % period);
    if (ph < period - fastDur) {
      return -excursion / 2 + spvU * ph;
    }
    final k = (ph - (period - fastDur)) / fastDur;
    return excursion / 2 - excursion * k;
  };
}

List<FrameLandmarks> synth2({
  required double Function(double tSec) dispH,
  double Function(double tSec)? dispV,
  double durationSec = 20,
  double fps = 30,
  double sigmaUnits = 0.02,
  int blinkCount = 3,
  int seed = 7,
}) {
  final rnd = math.Random(seed);
  final g = Gauss(rnd);
  const lw = 0.12; // eye width in image coords
  // random blink windows (150 ms)
  final blinks = <(double, double)>[
    for (int b = 0; b < blinkCount; b++)
      () {
        final st = 2.0 + rnd.nextDouble() * (durationSec - 4);
        return (st, st + 0.15);
      }()
  ];
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final inBlink = blinks.any((b) => t >= b.$1 && t <= b.$2);
    final dH = dispH(t);
    final dV = dispV == null ? 0.0 : dispV(t);
    double nI() => g.next() * sigmaUnits * lw; // iris noise, image coords
    double nC() => g.next() * sigmaUnits * lw * 0.5; // canthus noise (larger feature, assumed stabler)
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: inBlink ? null : Pt(0.36 + dH * lw + nI(), 0.50 + dV * lw + nI()),
      irisR: inBlink ? null : Pt(0.66 + dH * lw + nI(), 0.50 + dV * lw + nI()),
      canthusLi: Pt(0.30 + nC(), 0.50 + nC()),
      canthusLo: Pt(0.42 + nC(), 0.50 + nC()),
      canthusRi: Pt(0.60 + nC(), 0.50 + nC()),
      canthusRo: Pt(0.72 + nC(), 0.50 + nC()),
      confidence: inBlink ? 0.0 : 1.0,
    ));
  }
  return frames;
}

void main() {
  test('robustness sweep (writes sweep_results.csv)', () {
    final out = StringBuffer(
        'kind,spv,freq,sigma,fps,seed,trueBeats,gotBeats,tri,dir\n');
    final spvs = [5.0, 10.0, 20.0, 40.0, 80.0];
    final freqs = [1.0, 2.0, 3.5, 5.0];
    final sigmas = [0.01, 0.02, 0.04, 0.08];
    final fpss = [30.0, 15.0];
    for (final spv in spvs) {
      for (final f in freqs) {
        for (final sg in sigmas) {
          for (final fps in fpss) {
            for (final seed in [7, 8]) {
              final r = analyzeIrisSeries(synth2(
                dispH: sawtoothUnits(f, spv),
                fps: fps,
                sigmaUnits: sg,
                seed: seed,
              ));
              final trueBeats = (f * 20).round();
              out.writeln(
                  'nys,$spv,$f,$sg,$fps,$seed,$trueBeats,${r.beatCount},${r.triState.name},${r.fastPhaseDirection}');
            }
          }
        }
      }
    }
    // Negative controls at sigma 0.02, 30 fps.
    void control(String name, double Function(double) dH,
        {double Function(double)? dV}) {
      final r = analyzeIrisSeries(
          synth2(dispH: dH, dispV: dV, sigmaUnits: 0.02, seed: 11));
      out.writeln('ctrl_$name,0,0,0.02,30,11,0,${r.beatCount},${r.triState.name},0');
    }

    control('fixation', (_) => 0.0);
    // Voluntary gaze shifts: +- steps of ~5-12 deg at ~0.7 Hz, random sign,
    // no slow drift back (position holds between steps).
    final rnd = math.Random(3);
    final shiftTimes = <double>[];
    final shiftTo = <double>[];
    double cur = 0;
    for (double t = 1.5; t < 19; t += 1.2 + rnd.nextDouble()) {
      cur = unitsFromDeg((rnd.nextDouble() * 14 - 7));
      shiftTimes.add(t);
      shiftTo.add(cur);
    }
    control('gazeshift', (t) {
      double v = 0;
      for (int i = 0; i < shiftTimes.length; i++) {
        if (t >= shiftTimes[i]) v = shiftTo[i];
      }
      return v;
    });
    // Sinusoidal drift (head/phone sway proxy): +-8 deg at 0.3 Hz.
    control('sway', (t) => unitsFromDeg(8) * math.sin(2 * math.pi * 0.3 * t));
    // Vertical-only nystagmus, SPV 20 deg/s at 2 Hz (documents the
    // horizontal-only detector's blind spot if it returns notSeen).
    control('vertical', (_) => 0.0, dV: sawtoothUnits(2.0, 20.0));

    File('sweep_results.csv').writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('SWEEP_DONE rows=${out.toString().split('\n').length}');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
