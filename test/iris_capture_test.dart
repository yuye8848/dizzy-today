// Iris capture layer tests (roadmap step 7 wiring, 2026-11-11):
// serialization round-trip, fps math, and the per-recording tri-state
// gate (fps >= 20 and sigma <= 0.03 u, the v3 validated envelope).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';

/// Build frames whose fused horizontal displacement follows [uOf]
/// (eye-width units). Canthi: left eye outer (0.30,0.5) inner (0.40,0.5);
/// right eye outer (0.60,0.5) inner (0.70,0.5) in image coords, so
/// eye-width = 0.10 and centres are 0.35 / 0.65.
FrameLandmarks frameAt(int tMs, double u, {double noise = 0, math.Random? rng}) {
  double j() => noise == 0 ? 0 : (rng!.nextDouble() - 0.5) * 2 * noise;
  Pt iris(double cx) => Pt(cx + (u + j()) * 0.10, 0.5 + j() * 0.10);
  return FrameLandmarks(
    tMs: tMs,
    irisL: iris(0.35),
    irisR: iris(0.65),
    canthusLi: const Pt(0.40, 0.5),
    canthusLo: const Pt(0.30, 0.5),
    canthusRi: const Pt(0.70, 0.5),
    canthusRo: const Pt(0.60, 0.5),
  );
}

List<FrameLandmarks> sawtooth({
  required double fps,
  required double freqHz,
  required double ampU,
  double seconds = 12,
  double noise = 0,
  int seed = 3,
}) {
  final rng = math.Random(seed);
  final n = (fps * seconds).round();
  return [
    for (int i = 0; i < n; i++)
      frameAt(
        (i * 1000 / fps).round(),
        -ampU / 2 + ampU * ((i / fps * freqHz) % 1.0),
        noise: noise,
        rng: rng,
      )
  ];
}

void main() {
  test('frames JSON round-trip preserves values', () {
    final frames = sawtooth(fps: 25, freqHz: 2, ampU: 0.08);
    final back = framesFromJson(framesToJson(frames));
    expect(back.length, frames.length);
    for (int i = 0; i < frames.length; i++) {
      expect(back[i].tMs, frames[i].tMs);
      expect(back[i].irisL!.x, closeTo(frames[i].irisL!.x, 1e-12));
      expect(back[i].canthusRo!.y, 0.5);
    }
  });

  test('captureFps from timestamps', () {
    final frames = [
      for (int i = 0; i <= 10; i++) frameAt(i * 100, 0),
    ];
    expect(captureFps(frames), closeTo(10.0, 1e-9));
    expect(captureFps(const []), 0);
  });

  test('in-envelope sawtooth: tri-state allowed and suspected', () {
    final a = analyzeCapture(sawtooth(fps: 25, freqHz: 2, ampU: 0.08, noise: 0.004));
    expect(a.fps, closeTo(25, 0.6));
    expect(a.triAllowed, isTrue, reason: 'gate=${a.gateReason} sigma=${a.sigmaU}');
    expect(a.displayTri, TriState.suspectedNystagmus);
    expect(a.beatCount, greaterThan(10));
  });

  test('dim-light rate (15 fps): waveform kept, tri-state gated off', () {
    final a = analyzeCapture(sawtooth(fps: 15, freqHz: 2, ampU: 0.08, noise: 0.004));
    expect(a.fps, closeTo(15, 0.6));
    expect(a.triAllowed, isFalse);
    expect(a.gateReason, 'lowFps');
    expect(a.displayTri, TriState.insufficientQuality);
    expect(a.seriesH.length, greaterThan(100)); // waveform still shown
  });

  test('pure noise above the envelope: gated off as highNoise', () {
    // Per-eye uniform noise +-0.12 u; the fused series the detector
    // consumes still reads sigmaHat well above the 0.028 gate line.
    final a = analyzeCapture(sawtooth(fps: 25, freqHz: 0, ampU: 0, noise: 0.12));
    expect(a.sigmaU, greaterThan(0.028));
    expect(a.triAllowed, isFalse);
    expect(a.displayTri, TriState.insufficientQuality);
    expect(a.gateReason, anyOf('highNoise', 'insufficientData'));
  });

  test('too few frames: insufficientData', () {
    final a = analyzeCapture(sawtooth(fps: 25, freqHz: 2, ampU: 0.08, seconds: 0.2));
    expect(a.gateReason, 'insufficientData');
    expect(a.displayTri, TriState.insufficientQuality);
  });

  test('sidecar carries raw + display verdicts and gate fields', () {
    final frames = sawtooth(fps: 15, freqHz: 2, ampU: 0.08, noise: 0.004);
    final sc = waveSidecar(frames, analyzeCapture(frames), mode: 'attack');
    expect(sc['mode'], 'attack');
    expect(sc['gate'], 'lowFps');
    expect(sc['tri_display'], 'insufficientQuality');
    expect((sc['series'] as List).length, frames.length);
  });

  // Audit 2026-11-12: async collection can deliver frames out of
  // order; the analysis layer sorts defensively, so a reversed
  // series must give the identical verdict.
  test('out-of-order frames give the same verdict as sorted ones', () {
    final sorted = sawtooth(fps: 25, freqHz: 2, ampU: 0.08, noise: 0.004);
    final reversed = sorted.reversed.toList();
    final a = analyzeCapture(sorted);
    final b = analyzeCapture(reversed);
    expect(b.gateReason, a.gateReason);
    expect(b.displayTri, a.displayTri);
    expect(b.fps, a.fps);
    expect(b.beatCount, a.beatCount);
  });

  // Audit 2026-11-12: the gate's fps is the rate of frames the
  // detector can actually consume (geometry present), not the raw
  // stream rate - a stream of geometry-less frames must not pass.
  test('validFps counts usable frames only; captureFps counts all', () {
    final frames = <FrameLandmarks>[
      for (int i = 0; i < 300; i++)
        i % 10 == 0
            // Distinct geometry per usable frame (audit 2026-11-21:
            // bit-identical frames are duplicates by definition and
            // validFps now deduplicates them; the old fixture's
            // identical frames modelled a case that cannot occur
            // with real landmark output).
            ? frameAt(i * 40, i * 0.0001)
            : FrameLandmarks(tMs: i * 40),
    ];
    expect(captureFps(frames), closeTo(25.0, 0.5));
    expect(validFps(frames), closeTo(2.5, 0.2));
    expect(framesFromJson(framesToJson(frames)).length, 300);
  });
}
