// Build18 gate tests (audit proposals 1/2/4, signed off 2026-11-22):
// per-chain sigma lines, the 1200-frame sampling cap, and the
// dual-axis sigma gate. Geometry follows iris_capture_test.dart:
// eye width 0.10, centres 0.35 / 0.65, canthi noiseless, so the
// displacement noise of an axis is the iris jitter on that axis
// (uniform +-a per eye; the fused MAD estimate reads ~0.577a).
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/frame_sampling.dart';
import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';

FrameLandmarks frameHV(int tMs, double uH, double uV,
    {double noiseH = 0, double noiseV = 0, math.Random? rng}) {
  double j(double a) => a == 0 ? 0 : (rng!.nextDouble() - 0.5) * 2 * a;
  Pt iris(double cx) =>
      Pt(cx + (uH + j(noiseH)) * 0.10, 0.5 + (uV + j(noiseV)) * 0.10);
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

List<FrameLandmarks> sawHV({
  required double fps,
  required double freqHz,
  required double ampU,
  double seconds = 12,
  double noiseH = 0,
  double noiseV = 0,
  int seed = 5,
}) {
  final rng = math.Random(seed);
  final n = (fps * seconds).round();
  return [
    for (int i = 0; i < n; i++)
      frameHV(
        (i * 1000 / fps).round(),
        -ampU / 2 + ampU * ((i / fps * freqHz) % 1.0),
        0,
        noiseH: noiseH,
        noiseV: noiseV,
        rng: rng,
      )
  ];
}

void main() {
  group('proposal 2: sigma line follows the chain', () {
    // Noise tuned so the fused sigmaHat lands between the two lines
    // (~0.04 u): the SAME frames must fail the live-stream line and
    // pass the route-A line.
    final frames = sawHV(fps: 25, freqHz: 2, ampU: 0.08, noiseH: 0.07, noiseV: 0.07);

    test('fixture sigma sits between the two lines', () {
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      expect(a.sigmaGateValueU, greaterThan(kGateMaxSigmaULive),
          reason: 'sigmaGateValueU=${a.sigmaGateValueU}');
      expect(a.sigmaGateValueU, lessThan(kGateMaxSigmaUOffline),
          reason: 'sigmaGateValueU=${a.sigmaGateValueU}');
      expect(a.sigmaAbstained, isFalse);
      expect(a.sigmaVAbstained, isFalse);
    });

    test('live stream: gated off as highNoise at the 0.028 line', () {
      final a = analyzeCapture(frames, source: FrameSource.liveStream);
      expect(a.sigmaGateLineU, kGateMaxSigmaULive);
      expect(a.gateReason, 'highNoise');
      expect(a.triAllowed, isFalse);
      expect(a.displayTri, TriState.insufficientQuality);
    });

    test('offline frames: same series passes at the 0.09 line', () {
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      expect(a.sigmaGateLineU, kGateMaxSigmaUOffline);
      expect(a.gateReason, 'ok');
      expect(a.triAllowed, isTrue);
    });

    test('default source is the live-stream line (legacy callers)', () {
      final a = analyzeCapture(frames);
      expect(a.source, FrameSource.liveStream);
      expect(a.sigmaGateLineU, kGateMaxSigmaULive);
      expect(a.gateReason, 'highNoise');
    });

    test('sidecar records sigma_u_v and the applied line', () {
      final off = analyzeCapture(frames, source: FrameSource.offlineFrames);
      final scOff = waveSidecar(frames, off, mode: 'attack', extract: const {});
      expect(scOff['sigma_gate'], kGateMaxSigmaUOffline);
      expect(scOff['sigma_u_v'], isNotNull);
      expect(scOff['sigma_u_v'], closeTo(off.sigmaUV, 1e-12));
      final live = analyzeCapture(frames);
      final scLive = waveSidecar(frames, live, mode: 'attack');
      expect(scLive['sigma_gate'], kGateMaxSigmaULive);
    });

    test('sidecar source maps back to the chain', () {
      expect(frameSourceFromSidecar(const {'source': 'offline_frames'}),
          FrameSource.offlineFrames);
      expect(frameSourceFromSidecar(const {'source': 'live_stream'}),
          FrameSource.liveStream);
      // Pre-route-A sidecars carry no source field: live by construction.
      expect(frameSourceFromSidecar(const {}), FrameSource.liveStream);
    });
  });

  group('proposal 4: the sigma gate judges the worse axis', () {
    test('clean H verdict is blocked by a noisy vertical axis', () {
      final frames =
          sawHV(fps: 25, freqHz: 2, ampU: 0.08, noiseH: 0.004, noiseV: 0.20);
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      // The horizontal axis itself produced a verdict...
      expect(a.result.horizontal.triState, TriState.suspectedNystagmus,
          reason: 'beats=${a.result.horizontal.beatCount}');
      // ...but the gate compares max(sigmaH, sigmaV), and sigmaV is
      // above even the wider offline line, so nothing is displayed.
      expect(a.sigmaUV, greaterThan(kGateMaxSigmaUOffline),
          reason: 'sigmaUV=${a.sigmaUV}');
      expect(a.sigmaGateValueU, a.sigmaUV);
      expect(a.gateReason, 'highNoise');
      expect(a.triAllowed, isFalse);
      // And under the live line, a fortiori.
      final live = analyzeCapture(frames, source: FrameSource.liveStream);
      expect(live.gateReason, 'highNoise');
    });

    test('control: same H signal with a clean vertical axis passes', () {
      final frames =
          sawHV(fps: 25, freqHz: 2, ampU: 0.08, noiseH: 0.004, noiseV: 0.004);
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      expect(a.gateReason, 'ok', reason: 'sigmaV=${a.sigmaUV}');
      expect(a.triAllowed, isTrue);
      expect(a.displayTri, TriState.suspectedNystagmus);
    });
  });

  group('proposal 1: sampling cap 1200', () {
    test('45 s keeps the 20 fps plan (old cap respaced it to 13.3)', () {
      final p = planSamples(durationMs: 45000);
      expect(p.timesMs.length, 900);
      expect(p.effectiveFps, closeTo(20.0, 1e-9));
    });

    test('60 s is the last duration that holds 20 fps', () {
      final p = planSamples(durationMs: 60000);
      expect(p.timesMs.length, 1200);
      expect(p.effectiveFps, closeTo(20.0, 1e-9));
    });

    test('30 s plan is unchanged from build17 (600 samples)', () {
      final p = planSamples(durationMs: 30000);
      expect(p.timesMs.length, 600);
      expect(p.effectiveFps, closeTo(20.0, 1e-9));
    });
  });
}
