// Acceptance-gate regression for the v3 detector (audit 2026-11-11).
//
// Same clinical grid and synthetic generator as the v2 sweep
// (iris_sweep_test.dart), run against analyzeIrisSeriesV3. The gate was
// frozen before v3 existed: at sigma <= 0.03 u and fps >= 20, cells with
// per-beat travel >= 0.05 u must be detected >= 90%; negative controls
// must stay "not seen"; fast-phase direction >= 95% correct among
// detections. Writes sweep_results_v3.csv for the record.

import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:flutter_test/flutter_test.dart';

double unitsFromDeg(double deg) => 10.5 * math.sin(deg * math.pi / 180) / 30.0;

class Gauss {
  final math.Random _r;
  Gauss(this._r);
  double next() {
    final u1 = math.max(_r.nextDouble(), 1e-9);
    final u2 = _r.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}

double Function(double) sawtoothUnits(double freqHz, double spvDegPerSec) {
  final spvU = unitsFromDeg(spvDegPerSec);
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
  const lw = 0.12;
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
    double nI() => g.next() * sigmaUnits * lw;
    double nC() => g.next() * sigmaUnits * lw * 0.5;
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
  test('v3 acceptance gate on the clinical grid', () {
    final out = StringBuffer(
        'kind,spv,freq,sigma,fps,seed,excursion,gotBeats,gotBeatsHigh,triH,triV,dirH,sigmaHat\n');
    final spvs = [5.0, 10.0, 20.0, 40.0, 80.0];
    final freqs = [1.0, 2.0, 3.5, 5.0];
    final sigmas = [0.01, 0.02, 0.03, 0.04, 0.08];
    final fpss = [30.0, 20.0, 15.0];

    int gateCells = 0, gateHits = 0, dirTotal = 0, dirOk = 0;
    for (final spv in spvs) {
      for (final f in freqs) {
        final excursion = unitsFromDeg(spv) * (1.0 / f - 0.04);
        for (final sg in sigmas) {
          for (final fps in fpss) {
            for (final seed in [7, 8]) {
              final r = analyzeIrisSeriesV3(synth2(
                dispH: sawtoothUnits(f, spv),
                fps: fps,
                sigmaUnits: sg,
                seed: seed,
              ));
              final detected = r.horizontal.triState == TriState.suspectedNystagmus;
              out.writeln(
                  'nys,$spv,$f,$sg,$fps,$seed,${excursion.toStringAsFixed(3)},${r.horizontal.beatCount},${r.horizontal.beatCountHigh},${r.horizontal.triState.name},${r.vertical.triState.name},${r.horizontal.fastPhaseDirection},${r.horizontal.noiseSigmaU.toStringAsFixed(4)}');
              if (sg <= 0.03 && fps >= 20 && excursion >= 0.05) {
                gateCells++;
                if (detected) {
                  gateHits++;
                  dirTotal++;
                  // Synthetic fast phase travels negative -> 'left'.
                  if (r.horizontal.fastPhaseDirection == 'left') dirOk++;
                }
              }
            }
          }
        }
      }
    }

    int ctrlTotal = 0, ctrlOk = 0;
    void control(String name, double Function(double) dH,
        {double Function(double)? dV, bool expectVertical = false}) {
      final r = analyzeIrisSeriesV3(
          synth2(dispH: dH, dispV: dV, sigmaUnits: 0.02, seed: 11));
      out.writeln(
          'ctrl_$name,0,0,0.02,30,11,0,${r.horizontal.beatCount},${r.horizontal.beatCountHigh},${r.horizontal.triState.name},${r.vertical.triState.name},${r.horizontal.fastPhaseDirection},${r.horizontal.noiseSigmaU.toStringAsFixed(4)}');
      ctrlTotal++;
      if (expectVertical) {
        if (r.vertical.triState == TriState.suspectedNystagmus &&
            r.horizontal.triState != TriState.suspectedNystagmus) ctrlOk++;
      } else if (r.combined != TriState.suspectedNystagmus) {
        ctrlOk++;
      }
    }

    control('fixation', (_) => 0.0);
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
    control('sway', (t) => unitsFromDeg(8) * math.sin(2 * math.pi * 0.3 * t));
    control('vertical', (_) => 0.0,
        dV: sawtoothUnits(2.0, 20.0), expectVertical: true);

    File('sweep_results_v3.csv').writeAsStringSync(out.toString());
    final detRate = gateCells == 0 ? 0.0 : gateHits / gateCells;
    final dirRate = dirTotal == 0 ? 0.0 : dirOk / dirTotal;
    // ignore: avoid_print
    print(
        'V3_GATE detection=$gateHits/$gateCells (${(detRate * 100).toStringAsFixed(1)}%) direction=$dirOk/$dirTotal (${(dirRate * 100).toStringAsFixed(1)}%) controls=$ctrlOk/$ctrlTotal');
    expect(ctrlOk, ctrlTotal, reason: 'all negative controls must stay clean');
    expect(dirRate, greaterThanOrEqualTo(0.95),
        reason: 'fast-phase direction accuracy gate');
    expect(detRate, greaterThanOrEqualTo(0.90),
        reason: 'detection gate: >=90% of excursion>=0.05u cells at sigma<=0.03, fps>=20');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
