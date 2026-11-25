// Build36 item E: the baseline-comparison pair must be ONE
// scale.
//
// The defect (device screenshot, 2026-11-25): on the attack
// detail page, opening "compare with my baseline" drew the
// attack waveform and the baseline waveform in two cards,
// each autoscaled to its own series - a flat baseline with
// one deep spike and a beating attack filled their frames
// alike, so the comparison compared nothing. The PDF path
// has shared one range since build27 (sharedWaveRange, both
// charts); the app pair now does the same: the detail page
// computes report.dart's sharedWaveRange over both series
// and hands it to both WaveCards, and the painter uses an
// imposed range verbatim. The range comes from the data -
// the baseline's deep spike included, never clipped.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:dizzy_today/report.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_video_platform.dart';

FrameLandmarks _frame(int tMs, double u) => FrameLandmarks(
      tMs: tMs,
      irisL: Pt(0.33 + u * 0.06, 0.42),
      irisR: Pt(0.67 + u * 0.06, 0.42),
      canthusLi: const Pt(0.36, 0.42),
      canthusLo: const Pt(0.30, 0.42),
      canthusRi: const Pt(0.70, 0.42),
      canthusRo: const Pt(0.64, 0.42),
    );

List<FrameLandmarks> _beating() => [
      for (var i = 0; i < 40; i++)
        _frame(i * 50, 0.08 * math.sin(i * 2 * math.pi / 10))
    ];

/// Flat, except ONE deep spike - the shape in the user's
/// screenshot, which per-card autoscaling made invisible as
/// a difference.
List<FrameLandmarks> _spiked() => [
      for (var i = 0; i < 40; i++) _frame(i * 50, i == 20 ? -2.5 : 0.0)
    ];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('wavePainterRange (pure)', () {
    test('an imposed shared range wins verbatim for BOTH '
        'series - the painter-level identity', () {
      const shared = (-2.9, 0.35);
      final attack = analyzeCapture(_beating()).seriesH;
      final baseline = analyzeCapture(_spiked()).seriesH;
      expect(wavePainterRange(attack, shared), shared);
      expect(wavePainterRange(baseline, shared), shared);
      expect(wavePainterRange(attack, shared),
          wavePainterRange(baseline, shared),
          reason: 'two cards, one range, exactly');
    });

    test('no imposed range: the series\' own min/max, with '
        'the flat-band expansion', () {
      expect(wavePainterRange(const [0.1, -0.2, 0.05], null),
          (-0.2, 0.1));
      final (lo, hi) = wavePainterRange(const [0.5, 0.5], null);
      expect(hi - lo, greaterThanOrEqualTo(0.02));
    });

    test('sharedWaveRange spans the deep spike and is '
        'order-independent', () {
      final attack = analyzeCapture(_beating()).seriesH;
      final baseline = analyzeCapture(_spiked()).seriesH;
      final r1 = sharedWaveRange(attack, baseline);
      final r2 = sharedWaveRange(baseline, attack);
      expect(r1, r2);
      expect(r1.$1, lessThan(-1.0),
          reason: 'the spike sets the floor - not clipped');
      expect(r1.$2, greaterThan(0.05));
    });
  });

  group('AttackDetail comparison pair (widget)', () {
    late Directory docsDir;
    late StoredAttack attackRec;
    const atkStamp = 880071, baseStamp = 880072;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b36_scale');
      final media = Directory('${docsDir.path}/media/proto');
      await media.create(recursive: true);
      VideoPlayerPlatform.instance = FakeVideoPlayerPlatform();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (call) async => docsDir.path);
      // All disk writes happen HERE, in setUp's real async
      // context (the fake-zone rule): a done attack with a
      // beating wave sidecar, a done baseline with the spiked
      // one.
      StoredAttack rec(int stamp, String mode) => StoredAttack(
            stamp: stamp,
            startedAt: DateTime(2026, 11, 25, 9, 0),
            recordedSeconds: 30,
            mode: mode,
            recorderKey: 'self',
            qcCode: 'good',
            waveSummary: const {'analysis_state': 'done'},
          );
      await saveMeta(rec(atkStamp, 'attack'));
      await saveMeta(rec(baseStamp, 'baseline'));
      await File('${media.path}/$atkStamp.wave.json').writeAsString(
          jsonEncode({
            'series': [for (final f in _beating()) frameToJson(f)]
          }));
      await File('${media.path}/$baseStamp.wave.json').writeAsString(
          jsonEncode({
            'series': [for (final f in _spiked()) frameToJson(f)]
          }));
      // Loaded HERE: awaiting a real file read inside a
      // testWidgets body deadlocks the fake zone (the same
      // rule as writes - the first version of this test hung
      // on exactly this line in the body).
      attackRec = (await loadRecordByStamp(atkStamp))!;
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'), null);
      await docsDir.delete(recursive: true);
    });

    testWidgets(
        'with the comparison open, both WaveCards carry the '
        'SAME shared range, spanning the baseline spike',
        (tester) async {
      tester.view.physicalSize = const Size(1000, 6000);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: AttackDetail(attack: attackFromStored(attackRec)),
      ));
      // Let the sidecar futures land (real IO), pumping
      // between real-async sleeps.
      for (var i = 0; i < 60; i++) {
        await tester
            .runAsync(() => Future<void>.delayed(
                const Duration(milliseconds: 20)));
        await tester.pump();
        if (find.byType(WaveCard).evaluate().isNotEmpty &&
            find.text('Compare with my baseline').evaluate().isNotEmpty) {
          break;
        }
      }
      expect(find.byType(WaveCard), findsOneWidget,
          reason: 'before the comparison opens: the attack '
              'card alone');
      final closedCard =
          tester.widget<WaveCard>(find.byType(WaveCard));
      expect(closedCard.sharedRange, isNull,
          reason: 'comparison closed: own autoscale, as before');

      await tester.tap(find.text('Compare with my baseline'));
      for (var i = 0; i < 60; i++) {
        await tester
            .runAsync(() => Future<void>.delayed(
                const Duration(milliseconds: 20)));
        await tester.pump();
        if (find.byType(WaveCard).evaluate().length >= 2) break;
      }
      final cards =
          tester.widgetList<WaveCard>(find.byType(WaveCard)).toList();
      expect(cards, hasLength(2),
          reason: 'attack card + baseline card, both built');
      final attackCard = cards[0], baselineCard = cards[1];
      expect(attackCard.sharedRange, isNotNull);
      expect(baselineCard.sharedRange, isNotNull);
      expect(attackCard.sharedRange, baselineCard.sharedRange,
          reason: 'ONE range object for the pair');
      final expected = sharedWaveRange(
          attackCard.wave.seriesH, baselineCard.wave.seriesH);
      expect(attackCard.sharedRange, expected,
          reason: 'and it is the joint range over both series');
      expect(attackCard.sharedRange!.$1, lessThan(-1.0),
          reason: 'the baseline spike is inside the range, '
              'not clipped away');
      await tester.pumpWidget(const SizedBox());
    });
  });
}
