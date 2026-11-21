// Audit round 2026-11-21: reproduction cases for the iris-analysis
// full audit. Each case PRINTS its measured values (the printed line
// is the evidence); assertions only pin the harness itself, not the
// verdicts, so the same file runs before and after fixes and the two
// outputs can be diffed.
//
// Cases:
//  R1 sigma estimator vs sparse sampling (12 fps): internal detector
//     thresholds run on the fallback sigma when no diff pair is
//     <= 80 ms apart; sigma_u_h is written as if measured.
//  R2 beatCountHigh vs beatCount on a borderline series.
//  R3 fusion weights: a sawtooth carried ONLY by single-eye frames
//     (weight 0.6 by design) - does it drive the verdict at full
//     strength? Plus disagreeing-eye frames (weight 0.3/0.4).
//  R5 duplicate frames (route-A OPTION_CLOSEST on a low-fps
//     source): sigma deflation + verdict distortion.
//  R6 debug trace of clean 3.5 / 5 Hz cells (which channel stops).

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

/// Sawtooth displacement in u: slow ramp then a fast return of
/// [fastDur] seconds. Excursion = total per-beat travel.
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

const double _lw = 0.12; // eye width in normalised coords (sweep geometry)

List<FrameLandmarks> synth({
  required double Function(double tSec) dispH,
  double durationSec = 15,
  double fps = 20,
  double sigmaUnits = 0.01,
  int seed = 7,
  bool singleEyeSaw = false,
  double dupRate = 0.0,
}) {
  final rnd = math.Random(seed);
  final g = Gauss(rnd);
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  FrameLandmarks? prev;
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final dH = dispH(t);
    double nI() => g.next() * sigmaUnits * _lw;
    double nC() => g.next() * sigmaUnits * _lw * 0.5;
    final both = !singleEyeSaw || i.isEven;
    final f = FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: Pt(0.36 + dH * _lw + nI(), 0.50 + nI()),
      irisR: both ? Pt(0.66 + dH * _lw + nI(), 0.50 + nI()) : null,
      canthusLi: Pt(0.30 + nC(), 0.50 + nC()),
      canthusLo: Pt(0.42 + nC(), 0.50 + nC()),
      canthusRi: both ? Pt(0.60 + nC(), 0.50 + nC()) : null,
      canthusRo: both ? Pt(0.72 + nC(), 0.50 + nC()) : null,
      confidence: 1.0,
    );
    if (prev != null && dupRate > 0 && rnd.nextDouble() < dupRate) {
      // Duplicate the previous frame's geometry at the new timestamp
      // (what OPTION_CLOSEST returns when the source has no new frame).
      frames.add(FrameLandmarks(
        tMs: f.tMs,
        irisL: prev.irisL,
        irisR: prev.irisR,
        canthusLi: prev.canthusLi,
        canthusLo: prev.canthusLo,
        canthusRi: prev.canthusRi,
        canthusRo: prev.canthusRo,
        confidence: prev.confidence,
      ));
    } else {
      frames.add(f);
      prev = f;
    }
  }
  return frames;
}

void main() {
  test('R1 sigma at 12 fps with heavy jitter (internal + sidecar value)',
      () {
    // Fixation, true per-point noise sigma 0.06 u, sampled at 12 fps:
    // every gap is 83 ms > the 80 ms diff-pair window.
    final frames = synth(
        dispH: (_) => 0, fps: 12, sigmaUnits: 0.06, durationSec: 15);
    final a = analyzeCapture(frames);
    // ignore: avoid_print
    print('R1 sigmaU=${a.sigmaU.toStringAsFixed(4)} '
        'abstained=${a.sigmaAbstained} gate=${a.gateReason} '
        'fps=${a.fps.toStringAsFixed(1)} triRaw=${a.result.combined.name}');
  });

  test('R1b sigma at 20 fps with the same heavy jitter (control)', () {
    final frames = synth(
        dispH: (_) => 0, fps: 20, sigmaUnits: 0.06, durationSec: 15);
    final a = analyzeCapture(frames);
    // ignore: avoid_print
    print('R1b sigmaU=${a.sigmaU.toStringAsFixed(4)} '
        'abstained=${a.sigmaAbstained} gate=${a.gateReason} '
        'fps=${a.fps.toStringAsFixed(1)} triRaw=${a.result.combined.name}');
  });

  test('R2 beatCountHigh on a borderline 2 Hz series', () {
    final frames =
        synth(dispH: saw(2, 0.05, 1), sigmaUnits: 0.03, durationSec: 15);
    final r = analyzeIrisSeriesV3(frames);
    // ignore: avoid_print
    print('R2 beats=${r.horizontal.beatCount} '
        'beatsHigh=${r.horizontal.beatCountHigh} '
        'tri=${r.horizontal.triState.name}');
  });

  test('R3 sawtooth carried by single-eye frames only', () {
    // Every second frame has only the left eye; the sawtooth is in
    // BOTH eyes' signal when present - but no frame ever has two-eye
    // confirmation of the same instant as its neighbour... control
    // first: same sawtooth, both eyes always present.
    final both = synth(dispH: saw(2, 0.08, 1), sigmaUnits: 0.01);
    final single =
        synth(dispH: saw(2, 0.08, 1), sigmaUnits: 0.01, singleEyeSaw: true);
    final rb = analyzeIrisSeriesV3(both);
    final rs = analyzeIrisSeriesV3(single);
    // ignore: avoid_print
    print('R3 bothEyes tri=${rb.horizontal.triState.name} '
        'beats=${rb.horizontal.beatCount} | singleEyeAlternate '
        'tri=${rs.horizontal.triState.name} '
        'beats=${rs.horizontal.beatCount} '
        'validFrac=${rs.horizontal.validFraction.toStringAsFixed(2)}');
  });

  test('R5 duplicate frames: sigma deflation + verdict', () {
    final clean = synth(dispH: saw(2, 0.08, 1), sigmaUnits: 0.02);
    final dup =
        synth(dispH: saw(2, 0.08, 1), sigmaUnits: 0.02, dupRate: 0.4);
    final fixClean = synth(dispH: (_) => 0, sigmaUnits: 0.02);
    final fixDup = synth(dispH: (_) => 0, sigmaUnits: 0.02, dupRate: 0.4);
    final a = analyzeCapture(clean), b = analyzeCapture(dup);
    final c = analyzeCapture(fixClean), d = analyzeCapture(fixDup);
    // ignore: avoid_print
    print('R5 nys clean sigma=${a.sigmaU.toStringAsFixed(4)} '
        'tri=${a.result.combined.name} beats=${a.result.horizontal.beatCount}'
        ' | dup40 sigma=${b.sigmaU.toStringAsFixed(4)} '
        'tri=${b.result.combined.name} beats=${b.result.horizontal.beatCount}'
        ' || fixation clean sigma=${c.sigmaU.toStringAsFixed(4)} '
        '| dup40 sigma=${d.sigmaU.toStringAsFixed(4)} '
        'tri=${d.result.combined.name}');
  });

  test('R6 debug trace: clean 3.5 Hz and 5 Hz, excursion 0.08', () {
    final lines = <String>[];
    irisV3Debug = lines.add;
    for (final f in [3.5, 5.0]) {
      lines.clear();
      final frames = synth(dispH: saw(f, 0.08, 1), sigmaUnits: 0.01);
      final r = analyzeIrisSeriesV3(frames);
      // ignore: avoid_print
      print('R6 f=$f tri=${r.horizontal.triState.name} '
          'beats=${r.horizontal.beatCount} debug=[${lines.join(' ; ')}]');
    }
    irisV3Debug = null;
  });
}
