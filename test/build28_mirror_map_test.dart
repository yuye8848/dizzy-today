// Build28 (item 8): mirror-audit pins. The audit report
// (镜面方向核对_2026-11-23.md, project archive) traces the sign
// chain from sensor to label; these tests pin the links that
// live in Dart, with constructed series in IMAGE coordinates
// (the synth builder below places landmarks in image space,
// positive displacement = toward image right):
//  * a sawtooth whose fast phase steps toward image right is
//    labelled 'right' by the frozen detector, its mirror image
//    'left' - the detector's labels are image-frame, exactly as
//    the sidecar's dir_h_image name states;
//  * the displayed series keeps the same sign (positive =
//    toward image right; the painter draws positive up);
//  * the sanctioned anatomical conversion flips the horizontal
//    label and passes the vertical through - it is a pure
//    presentation-layer mapping, pending the on-device
//    directed-gaze protocol in the audit report.
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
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

/// 2 Hz sawtooth, fast phase stepping toward image LEFT: the
/// slow phase drifts up (+0.04) and the fast phase snaps back
/// down. (Build26's saw2 shape.)
double sawFastLeft(double t) {
  const period = 0.5, fastDur = 0.04;
  final ph = t % period;
  if (ph < period - fastDur) return -0.04 + 0.08 * ph / (period - fastDur);
  final k = (ph - (period - fastDur)) / fastDur;
  return 0.04 - 0.08 * k;
}

/// Its exact mirror: fast phase steps toward image RIGHT.
double sawFastRight(double t) => -sawFastLeft(t);

void main() {
  group('detector labels are image-frame (frozen v3, unchanged)', () {
    test('fast phase toward image right is labelled right', () {
      final a = analyzeCapture(synth(dispH: sawFastRight),
          source: FrameSource.offlineFrames);
      expect(a.result.combined.name, 'suspectedNystagmus');
      expect(a.result.horizontal.fastPhaseDirection, 'right');
    });

    test('fast phase toward image left is labelled left', () {
      final a = analyzeCapture(synth(dispH: sawFastLeft),
          source: FrameSource.offlineFrames);
      expect(a.result.combined.name, 'suspectedNystagmus');
      expect(a.result.horizontal.fastPhaseDirection, 'left');
    });

    test('display series keeps the image sign (step right reads +)',
        () {
      final s = displaySeriesH(
          synth(dispH: (t) => t < 15 ? 0.0 : 0.22, sigmaUnits: 0.001));
      expect(s.first, lessThan(0));
      expect(s.last, greaterThan(0));
    });
  });

  group('anatomical conversion (presentation layer only)', () {
    test('horizontal flips', () {
      expect(anatomicalFastPhaseDirection('right', horizontal: true),
          'left');
      expect(anatomicalFastPhaseDirection('left', horizontal: true),
          'right');
    });

    test('vertical passes through', () {
      expect(anatomicalFastPhaseDirection('down', horizontal: false),
          'down');
      expect(
          anatomicalFastPhaseDirection('up', horizontal: false), 'up');
    });

    test('null and unknown values pass through untouched', () {
      expect(anatomicalFastPhaseDirection(null, horizontal: true),
          isNull);
      expect(anatomicalFastPhaseDirection(null, horizontal: false),
          isNull);
    });
  });
}
