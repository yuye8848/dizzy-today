// Build20 defect-3: the waveform card's gated sub-line must name
// the gate that ACTUALLY failed. Through build19 a single fixed
// sentence ("light or frame rate did not meet the conditions")
// rendered for every gated card, so a highNoise abstention - the
// user's 2026-11-22 baseline: fps 20.0 passing, sigma 0.1195 u
// over the 0.09 route-A line - blamed the frame rate. The card
// now maps gateReason -> copy (lowFps / highNoise), while
// insufficientData keeps the headline alone and an allowed
// verdict shows no sub-line at all. Because the detail pages
// re-derive CaptureAnalysis from the sidecar with the same
// analyzeCapture, pinning the card pins both paths.
//
// Fixtures follow build18_gate_test.dart geometry (eye width
// 0.10, noiseless canthi; iris jitter sets the axis noise).
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

FrameLandmarks _frame(int tMs, double uH, double uV,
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

List<FrameLandmarks> _saw({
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
      _frame(
        (i * 1000 / fps).round(),
        -ampU / 2 + ampU * ((i / fps * freqHz) % 1.0),
        0,
        noiseH: noiseH,
        noiseV: noiseV,
        rng: rng,
      )
  ];
}

Future<void> _pumpCard(WidgetTester tester, CaptureAnalysis wave) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('zh'),
    localizationsDelegates: S.localizationsDelegates,
    supportedLocales: S.supportedLocales,
    home: Scaffold(body: SingleChildScrollView(child: WaveCard(wave: wave))),
  ));
  await tester.pump();
}

const _fpsText = '仅展示波形：帧率未达到判定条件';
const _noiseText = '仅展示波形：画面抖动（噪声）过大，未达到判定条件';

void main() {
  testWidgets('lowFps gate: the sub-line blames the frame rate',
      (tester) async {
    final wave = analyzeCapture(
        _saw(fps: 12, freqHz: 2, ampU: 0.08, seconds: 25));
    expect(wave.gateReason, 'lowFps',
        reason: 'fixture must land on lowFps (fps=${wave.fps})');
    await _pumpCard(tester, wave);
    expect(find.text(_fpsText), findsOneWidget);
    expect(find.text(_noiseText), findsNothing);
  });

  testWidgets('highNoise gate at a passing fps: the sub-line '
      'blames the noise, not the frame rate', (tester) async {
    // The user's exact failure shape: fps comfortably over the
    // line, sigma between the live (0.028) and route-A (0.09)
    // lines, judged on the live-stream line.
    final wave = analyzeCapture(
      _saw(fps: 25, freqHz: 2, ampU: 0.08, noiseH: 0.07, noiseV: 0.07),
      source: FrameSource.liveStream,
    );
    expect(wave.fps, greaterThanOrEqualTo(20));
    expect(wave.gateReason, 'highNoise',
        reason: 'fixture must land on highNoise '
            '(sigma=${wave.sigmaGateValueU})');
    await _pumpCard(tester, wave);
    expect(find.text(_noiseText), findsOneWidget);
    expect(find.text(_fpsText), findsNothing);
  });

  testWidgets('insufficientData: headline only, no gated sub-line',
      (tester) async {
    final wave = analyzeCapture(const []);
    expect(wave.gateReason, 'insufficientData');
    await _pumpCard(tester, wave);
    expect(find.text('录制质量不足，未做判定'), findsOneWidget);
    expect(find.text(_fpsText), findsNothing);
    expect(find.text(_noiseText), findsNothing);
  });

  testWidgets('gate ok: verdict shown, no gated sub-line',
      (tester) async {
    final wave = analyzeCapture(
      _saw(fps: 25, freqHz: 2, ampU: 0.08),
      source: FrameSource.offlineFrames,
    );
    expect(wave.gateReason, 'ok',
        reason: 'fixture must pass the gate (fps=${wave.fps}, '
            'sigma=${wave.sigmaGateValueU})');
    expect(wave.triAllowed, isTrue);
    await _pumpCard(tester, wave);
    expect(find.text(_fpsText), findsNothing);
    expect(find.text(_noiseText), findsNothing);
    expect(find.text('录制质量不足，未做判定'), findsNothing);
  });
}
