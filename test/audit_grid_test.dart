// Audit round 2026-11-21: expanded verification grid for the v3
// detector + gate, at the series level (same synthetic geometry as
// the frozen sweep). Writes audit_grid_results.csv (path from env
// AUDIT_GRID_OUT, default audit_grid_results.csv in the cwd).
//
// Grid:
//  main H: freq {0.5,1,2,3,3.5,4,5,6} x excursion {0.03,0.05,0.08,
//          0.12,0.20} u x fastSign {+,-} x sigma {0.01,0.03,0.10}
//          at 20 fps, 15 s
//  V subset: freq {1,2,3.5,5} x exc {0.05,0.12} x sign {+,-} x
//          sigma {0.01,0.03}
//  fps30 subset (source-native rate proposal evidence): freq
//          {3,3.5,4,5,6} x exc {0.05,0.08,0.12,0.20} x sign {+,-} x
//          sigma {0.01,0.03} at 30 fps
//  compressed subset (MediaPipe amplitude compression 0.35x as
//          measured in step 12): freq {1,2,3.5,5} x drawn exc
//          {0.08,0.12,0.20} x sign {+,-} x sigma {0.03,0.10}
//  negatives (false-positive pressure): fixation, blink-heavy
//          fixation, saccade train, pursuit 0.3/0.6 Hz, head sway,
//          head drift; x sigma {0.01,0.03,0.10} x seed {7,21}
// Every cell also runs analyzeCapture for the gate outcome under
// the CURRENT gate constants; env AUDIT_GATE_SIGMA / AUDIT_GATE_FPS
// are recorded in the header comment of the CSV for provenance
// (the gate constants themselves live in lib/ and are not changed
// by this harness).
//
// Build18 rerun (grid_after2): since build18 the gate is per chain,
// and this grid models the route-A chain (its sigma tiers are chain
// tiers), so cells now run analyzeCapture with
// FrameSource.offlineFrames - the gate column reads the 0.09 line
// and the dual-axis max(sigmaH, sigmaV) rule. Two columns are
// appended (sigma_hat_v, gate_line); the original columns keep
// their positions so before/after/after2 stay comparable.

import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:flutter_test/flutter_test.dart';

class Gauss {
  final math.Random _r;
  Gauss(this._r);
  double next() {
    final u1 = math.max(_r.nextDouble(), 1e-9);
    final u2 = _r.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}

double Function(double) saw(double freqHz, double excursion, int fastSign) {
  final period = 1.0 / freqHz;
  const fastDur = 0.04;
  return (t) {
    final ph = t % period;
    if (ph < period - fastDur) {
      return fastSign * (-excursion / 2 + excursion * ph / (period - fastDur));
    }
    final k = (ph - (period - fastDur)) / fastDur;
    return fastSign * (excursion / 2 - excursion * k);
  };
}

const double _lw = 0.12;

List<FrameLandmarks> synth({
  required double Function(double tSec) dispH,
  double Function(double tSec)? dispV,
  double durationSec = 15,
  double fps = 20,
  double sigmaUnits = 0.01,
  int seed = 7,
  int blinkCount = 3,
  double blinkRatePerSec = 0,
}) {
  final rnd = math.Random(seed);
  final g = Gauss(rnd);
  final blinks = <(double, double)>[];
  final nb = blinkRatePerSec > 0
      ? (durationSec * blinkRatePerSec).round()
      : blinkCount;
  for (int b = 0; b < nb; b++) {
    final st = 1.0 + rnd.nextDouble() * (durationSec - 2);
    blinks.add((st, st + 0.15));
  }
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final inBlink = blinks.any((b) => t >= b.$1 && t <= b.$2);
    final dH = dispH(t);
    final dV = dispV == null ? 0.0 : dispV(t);
    double nI() => g.next() * sigmaUnits * _lw;
    double nC() => g.next() * sigmaUnits * _lw * 0.5;
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: inBlink ? null : Pt(0.36 + dH * _lw + nI(), 0.50 + dV * _lw + nI()),
      irisR: inBlink ? null : Pt(0.66 + dH * _lw + nI(), 0.50 + dV * _lw + nI()),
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
  test('expanded audit grid', () {
    final out = Platform.environment['AUDIT_GRID_OUT'] ??
        'audit_grid_results.csv';
    final rows = <String>[
      'kind,freq,exc,sign,axis,sigma,fps,seed,tri_axis,tri_combined,'
          'gate,beats,truth_beats,beat_err,dir,dir_ok,sigma_hat,valid_frac,'
          'sigma_hat_v,gate_line'
    ];
    void runCell(String kind, double freq, double exc, int sign, String axis,
        double sigma, double fps, int seed,
        List<FrameLandmarks> frames, int truthBeats, String? truthDir) {
      final r = analyzeIrisSeriesV3(frames);
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      final av = axis == 'H' ? r.horizontal : r.vertical;
      final dirOk = truthDir == null
          ? ''
          : (av.fastPhaseDirection == truthDir ? '1' : '0');
      rows.add('$kind,$freq,$exc,$sign,$axis,$sigma,$fps,$seed,'
          '${av.triState.name},${r.combined.name},${a.gateReason},'
          '${av.beatCount},$truthBeats,${av.beatCount - truthBeats},'
          '${av.fastPhaseDirection ?? ''},$dirOk,'
          '${r.horizontal.noiseSigmaU.toStringAsFixed(4)},'
          '${av.validFraction.toStringAsFixed(3)},'
          '${r.vertical.noiseSigmaU.toStringAsFixed(4)},'
          '${a.sigmaGateLineU.toStringAsFixed(3)}');
    }

    // ---- main H grid ----
    for (final sigma in [0.01, 0.03, 0.10]) {
      for (final freq in [0.5, 1.0, 2.0, 3.0, 3.5, 4.0, 5.0, 6.0]) {
        for (final exc in [0.03, 0.05, 0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = synth(
                dispH: saw(freq, exc, sign), sigmaUnits: sigma);
            runCell('nys', freq, exc, sign, 'H', sigma, 20, 7, frames,
                (freq * 15).round(), sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    // ---- V subset (displacement on V axis; direction words are
    // axis-local: positive fast phase = 'down') ----
    for (final sigma in [0.01, 0.03]) {
      for (final freq in [1.0, 2.0, 3.5, 5.0]) {
        for (final exc in [0.05, 0.12]) {
          for (final sign in [1, -1]) {
            final frames = synth(
                dispH: (_) => 0,
                dispV: saw(freq, exc, sign),
                sigmaUnits: sigma);
            runCell('nysV', freq, exc, sign, 'V', sigma, 20, 7, frames,
                (freq * 15).round(), sign > 0 ? 'up' : 'down');
          }
        }
      }
    }
    // ---- fps30 subset ----
    for (final sigma in [0.01, 0.03]) {
      for (final freq in [3.0, 3.5, 4.0, 5.0, 6.0]) {
        for (final exc in [0.05, 0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = synth(
                dispH: saw(freq, exc, sign), sigmaUnits: sigma, fps: 30);
            runCell('nys30', freq, exc, sign, 'H', sigma, 30, 7, frames,
                (freq * 15).round(), sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    // ---- compressed subset: drawn excursion scaled 0.35x before
    // the detector sees it (step-12 measured compression) ----
    for (final sigma in [0.03, 0.10]) {
      for (final freq in [1.0, 2.0, 3.5, 5.0]) {
        for (final drawn in [0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = synth(
                dispH: saw(freq, drawn * 0.35, sign), sigmaUnits: sigma);
            runCell('nysComp', freq, drawn, sign, 'H', sigma, 20, 7,
                frames, (freq * 15).round(), sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    // ---- negatives ----
    final negDefs = <String, List<FrameLandmarks> Function(double, int)>{
      'fixation': (s, seed) => synth(dispH: (_) => 0, sigmaUnits: s, seed: seed),
      'blinkHeavy': (s, seed) => synth(
          dispH: (_) => 0, sigmaUnits: s, seed: seed, blinkRatePerSec: 0.8),
      'saccades': (s, seed) {
        final rnd = math.Random(seed);
        final steps = <(double, double)>[];
        var level = 0.0;
        for (var t = 1.5; t < 14; t += 1.5 + rnd.nextDouble()) {
          level = (rnd.nextDouble() - 0.5) * 0.3;
          steps.add((t, level));
        }
        return synth(
            dispH: (t) {
              var v = 0.0;
              for (final st in steps) {
                if (t >= st.$1) v = st.$2;
              }
              return v;
            },
            sigmaUnits: s,
            seed: seed);
      },
      'pursuit03': (s, seed) => synth(
          dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.3 * t),
          sigmaUnits: s,
          seed: seed),
      'pursuit06': (s, seed) => synth(
          dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.6 * t),
          sigmaUnits: s,
          seed: seed),
      'headSway': (s, seed) => synth(
          dispH: (t) => 0.08 * math.sin(2 * math.pi * 0.15 * t),
          sigmaUnits: s,
          seed: seed),
      'headDrift': (s, seed) => synth(
          dispH: (t) => -0.10 + 0.20 * (t / 15), sigmaUnits: s, seed: seed),
    };
    for (final sigma in [0.01, 0.03, 0.10]) {
      for (final seed in [7, 21]) {
        negDefs.forEach((name, gen) {
          runCell('neg_$name', 0, 0, 0, 'H', sigma, 20, seed,
              gen(sigma, seed), 0, null);
        });
      }
    }

    File(out).writeAsStringSync('${rows.join('\n')}\n');
    // ignore: avoid_print
    print('grid rows: ${rows.length - 1} -> $out');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
