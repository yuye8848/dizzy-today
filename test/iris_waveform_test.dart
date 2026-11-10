// Synthetic ground-truth tests for the iris waveform pipeline (step 6 spike).
//
// A scripted sawtooth (slow drift + fast reset) is rendered as landmark
// frames in an eye-corner reference geometry, with Gaussian jitter and
// blink dropouts added. The pipeline must recover the beat count and the
// fast-phase direction from the landmarks alone. These are engineering-QA
// tolerances for the spike, not product accuracy claims.

import 'dart:math' as math;

import 'package:dizzy_today/iris_waveform.dart';
import 'package:flutter_test/flutter_test.dart';

/// Build frames for a synthetic eye: eye corners fixed, iris centre moving
/// horizontally with displacement d(t) in eye-width units.
List<FrameLandmarks> synth({
  required double Function(double tSec) dispH,
  double durationSec = 10,
  double fps = 30,
  double jitter = 0.01,
  List<(double, double)> blinks = const [], // (start, end) seconds
  int seed = 42,
}) {
  final rnd = math.Random(seed);
  double noise() => (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * jitter;
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final inBlink = blinks.any((b) => t >= b.$1 && t <= b.$2);
    // Eye geometry (normalised image coords): left eye corners at
    // (0.30,0.50)/(0.42,0.50), iris centre = midpoint + d * width.
    const lw = 0.12;
    final d = dispH(t);
    final irisL = Pt(0.36 + d * lw + noise(), 0.50 + noise() * 0.3);
    final irisR = Pt(0.66 + d * lw + noise(), 0.50 + noise() * 0.3);
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: inBlink ? null : irisL,
      irisR: inBlink ? null : irisR,
      canthusLi: const Pt(0.30, 0.50),
      canthusLo: const Pt(0.42, 0.50),
      canthusRi: const Pt(0.60, 0.50),
      canthusRo: const Pt(0.72, 0.50),
      confidence: inBlink ? 0.0 : 1.0,
    ));
  }
  return frames;
}

/// Sawtooth displacement: slow drift at spv units/s, fast reset at each
/// period boundary. Fast-phase direction = sign of the reset velocity.
double Function(double) sawtooth(double freqHz, double spv) {
  final period = 1.0 / freqHz;
  return (t) {
    final ph = (t % period) / period; // 0..1
    return -spv * period * (ph - 0.5); // drift one way, snap back
  };
}

void main() {
  test('recovers 2 Hz right-beating nystagmus', () {
    // Slow phase drifts left (-), fast phase snaps right (+).
    final r = analyzeIrisSeries(synth(dispH: sawtooth(2.0, 0.6)));
    expect(r.triState, TriState.suspectedNystagmus);
    expect(r.beatCount, inInclusiveRange(17, 23)); // 20 beats in 10 s
    expect(r.fastPhaseDirection, 'right');
  });

  test('recovers 3.5 Hz left-beating nystagmus', () {
    final r = analyzeIrisSeries(synth(dispH: sawtooth(3.5, -0.8)));
    expect(r.triState, TriState.suspectedNystagmus);
    expect(r.beatCount, inInclusiveRange(30, 40)); // 35 beats in 10 s
    expect(r.fastPhaseDirection, 'left');
  });

  test('steady fixation is not flagged', () {
    final r = analyzeIrisSeries(synth(dispH: (_) => 0.0));
    expect(r.triState, TriState.notSeen);
  });

  test('blinks do not create false beats', () {
    final r = analyzeIrisSeries(synth(
      dispH: sawtooth(2.0, 0.6),
      blinks: const [(2.0, 2.15), (4.5, 4.65), (7.0, 7.15)],
    ));
    expect(r.triState, TriState.suspectedNystagmus);
    expect(r.beatCount, inInclusiveRange(15, 23));
  });

  test('mostly-lost tracking is insufficient quality', () {
    final r = analyzeIrisSeries(synth(
      dispH: sawtooth(2.0, 0.6),
      blinks: const [(0.5, 9.5)],
    ));
    expect(r.triState, TriState.insufficientQuality);
  });
}
