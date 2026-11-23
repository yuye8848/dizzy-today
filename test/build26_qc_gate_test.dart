// Build26 workflow B: the beat flood and the capture-QC gate.
//
// Evidence base (probe run 2026-11-23, constructions below):
//   * A clean voluntary gaze STAIRCASE - the guidance text's
//     front/left/right steps, user-paced - produces ZERO beats
//     through the frozen v3 detector, with or without smooth
//     wander (P1/P2). Voluntary saccade steps do not flood it:
//     steps alternate sign (consistency < 0.8) and there is no
//     rhythm to fold.
//   * A rhythmic SAWTOOTH in the landmark ESTIMATE (5 Hz,
//     excursion 0.05 u, sigma 0.005) floods to ~149 verified
//     beats and a suspected verdict (P10). To the detector that
//     waveform IS a 5 Hz nystagmus; at the incident's implied
//     ~6.7 Hz it is the reported 207. The sawtooth enters the
//     series when the mesh rings on a badly captured face - in
//     the incident the face sat at the frame edge under a 78 deg
//     head tilt, and the app's own live QC graded the capture
//     'poor' while the verdict display never consulted it.
//   * There is no timed gaze protocol to mask: the guidance is
//     a static line of text, no step timestamps are recorded.
//
// The fix pinned here is the data model's standing invariant
// (qc=poor -> insufficient_quality), implemented in
// analyzeCapture's gate and in StoredAttack.triKey - the frozen
// detector and every threshold are untouched, and the raw
// verdict stays in the analysis result / sidecar for audit.
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/record_store.dart';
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

const double _lw = 0.12;

List<FrameLandmarks> synth({
  required double Function(double tSec) dispH,
  double durationSec = 30,
  double fps = 20,
  double sigmaUnits = 0.005,
  int seed = 7,
}) {
  final rnd = math.Random(seed);
  final g = Gauss(rnd);
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final dH = dispH(t);
    double nI() => g.next() * sigmaUnits * _lw;
    double nC() => g.next() * sigmaUnits * _lw * 0.5;
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: Pt(0.36 + dH * _lw + nI(), 0.50 + nI()),
      irisR: Pt(0.66 + dH * _lw + nI(), 0.50 + nI()),
      canthusLi: Pt(0.30 + nC(), 0.50 + nC()),
      canthusLo: Pt(0.42 + nC(), 0.50 + nC()),
      canthusRi: Pt(0.60 + nC(), 0.50 + nC()),
      canthusRo: Pt(0.72 + nC(), 0.50 + nC()),
      confidence: 1.0,
    ));
  }
  return frames;
}

double stairs(double t) {
  if (t < 6) return 0.0;
  if (t < 12) return 0.22;
  if (t < 18) return -0.22;
  if (t < 24) return 0.0;
  return 0.22;
}

double saw5(double t) {
  const period = 0.2, fastDur = 0.04;
  final ph = t % period;
  if (ph < period - fastDur) return -0.025 + 0.05 * ph / (period - fastDur);
  final k = (ph - (period - fastDur)) / fastDur;
  return 0.025 - 0.05 * k;
}

double saw2(double t) {
  const period = 0.5, fastDur = 0.04;
  final ph = t % period;
  if (ph < period - fastDur) return -0.04 + 0.08 * ph / (period - fastDur);
  final k = (ph - (period - fastDur)) / fastDur;
  return 0.04 - 0.08 * k;
}

void main() {
  group('mechanism pins (frozen detector, unchanged)', () {
    test('voluntary gaze staircase: zero beats, not seen', () {
      final a = analyzeCapture(synth(dispH: stairs),
          source: FrameSource.offlineFrames);
      expect(a.result.combined.name, 'notSeen');
      expect(a.beatCount, 0);
    });

    test('estimate sawtooth 5 Hz floods raw beats (the 207 shape)',
        () {
      final a = analyzeCapture(synth(dispH: saw5, seed: 43),
          source: FrameSource.offlineFrames);
      expect(a.result.combined.name, 'suspectedNystagmus');
      expect(a.beatCount, greaterThan(100));
    });
  });

  group('capture-QC gate', () {
    test('poor capture: display abstains, raw verdict preserved',
        () {
      final frames = synth(dispH: saw5, seed: 43);
      final a = analyzeCapture(frames,
          source: FrameSource.offlineFrames, captureQc: 'poor');
      expect(a.gateReason, 'poorCaptureQc');
      expect(a.triAllowed, isFalse);
      expect(a.displayTri.name, 'insufficientQuality');
      // The raw detector verdict is NOT rewritten - it stays
      // available for audit, exactly like the fps/sigma gates.
      expect(a.result.combined.name, 'suspectedNystagmus');
      expect(a.beatCount, greaterThan(100));
      final sc = waveSidecar(frames, a, mode: 'baseline');
      expect(sc['gate'], 'poorCaptureQc');
      expect(sc['capture_qc'], 'poor');
      expect(sc['tri_raw'], 'suspectedNystagmus');
      expect(sc['tri_display'], 'insufficientQuality');
    });

    test('good capture: true nystagmus still displays (no blunting)',
        () {
      final a = analyzeCapture(synth(dispH: saw2),
          source: FrameSource.offlineFrames, captureQc: 'good');
      expect(a.gateReason, 'ok');
      expect(a.displayTri.name, 'suspectedNystagmus');
    });

    test('marginal capture does not gate (invariant names poor)',
        () {
      final a = analyzeCapture(synth(dispH: saw5, seed: 43),
          source: FrameSource.offlineFrames, captureQc: 'marginal');
      expect(a.gateReason, 'ok');
      expect(a.displayTri.name, 'suspectedNystagmus');
    });

    test('no capture context: behaviour unchanged', () {
      final a = analyzeCapture(synth(dispH: saw5, seed: 43),
          source: FrameSource.offlineFrames);
      expect(a.gateReason, 'ok');
      expect(a.captureQc, isNull);
    });
  });

  group('StoredAttack.triKey read-time invariant', () {
    StoredAttack rec(String qc, String tri) => StoredAttack(
          stamp: 1,
          startedAt: DateTime.fromMillisecondsSinceEpoch(0),
          recordedSeconds: 30,
          mode: 'baseline',
          recorderKey: 'self',
          qcCode: qc,
          waveSummary: {'analysis_state': 'done', 'tri_display': tri},
        );

    test('poor + stored suspected -> insufficientQuality', () {
      expect(rec('poor', 'suspectedNystagmus').triKey,
          'insufficientQuality');
    });
    test('poor + stored notSeen -> insufficientQuality', () {
      expect(rec('poor', 'notSeen').triKey, 'insufficientQuality');
    });
    test('good + stored suspected -> suspected', () {
      expect(rec('good', 'suspectedNystagmus').triKey, 'suspected');
    });
    test('marginal + stored notSeen -> noneSeen', () {
      expect(rec('marginal', 'notSeen').triKey, 'noneSeen');
    });
  });
}
