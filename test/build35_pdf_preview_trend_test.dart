// Build35, item D: the visit-report PREVIEW did not match the
// PDF it previews.
//
// Root cause: _PdfPreviewState computed the trend (computeTrend)
// and handed it to buildReportPdf - the PDF has carried the
// trend block since build27 item 3 - but the preview page's own
// build() never rendered it: overview card, waveform card and
// the notes switches only. What the user checked on the preview
// page was not what the doctor received.
//
// Fix: the preview renders the trend block between the overview
// and the waveform, from the SAME TrendData instance, under the
// SAME guards as report.dart: hasContent -> title + summary
// line; !sparse -> weekly / duration / DHI charts (drawn from
// trend.weeklyCounts / trend.durationBuckets / trend.dhiPoints,
// never recomputed); no content -> no block.
//
// These tests seed the real store and pin all three shapes,
// and pin the summary line's numbers to a directly computed
// computeTrend over the same fixture - the same-source contract.

import 'dart:io';

import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:dizzy_today/report.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docsDir;

  setUp(() async {
    docsDir = await Directory.systemTemp.createTemp('b35_pdfprev');
    await Directory('${docsDir.path}/media/proto').create(recursive: true);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => docsDir.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    await docsDir.delete(recursive: true);
  });

  StoredAttack atk(DateTime at, {String dur = ''}) => StoredAttack(
        stamp: at.millisecondsSinceEpoch,
        startedAt: at,
        recordedSeconds: 30,
        mode: 'attack',
        recorderKey: 'self',
        qcCode: 'good',
        durationKey: dur,
        severity: 3,
      );

  Widget wrap() => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const PdfPreview(),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  // The en summary format from app_en.arb, with the numbers a
  // direct computeTrend over the fixture produces.
  String expectedSummary(TrendData t) =>
      'Attacks in the last 30 days: ${t.attacks30} · in the last 90 days: ${t.attacks90} · DHI records in the window: ${t.dhiPoints.length}';

  testWidgets(
      'non-sparse fixture: preview shows the trend title, the '
      'same-source summary line and the charts', (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    DateTime daysAgo(int n) => now.subtract(Duration(days: n));
    final attacks = [
      atk(daysAgo(1), dur: 'dur1'),
      atk(daysAgo(8), dur: 'dur2'),
      atk(daysAgo(15), dur: 'dur3'),
      atk(daysAgo(40), dur: 'dur4'),
    ];
    final dhis = [
      StoredDhi(
          ts: daysAgo(5).millisecondsSinceEpoch, total: 40, answers: const []),
      StoredDhi(
          ts: daysAgo(20).millisecondsSinceEpoch,
          total: 55,
          answers: const []),
    ];
    await tester.runAsync(() async {
      for (final a in attacks) {
        await saveMeta(a);
      }
      for (final d in dhis) {
        await saveDhiResult(d);
      }
    });
    final t = computeTrend(attacks: attacks, dhiHistory: dhis, now: now);
    expect(t.hasContent, isTrue);
    expect(t.sparse, isFalse);
    expect(t.attacks30, 3);
    expect(t.attacks90, 4);

    await tester.pumpWidget(wrap());
    await settle(tester);
    expect(find.text('Trend (last 90 days)'), findsOneWidget,
        reason: 'the preview must render the trend block the PDF carries');
    expect(find.text(expectedSummary(t)), findsOneWidget,
        reason:
            'the preview summary must be the PDF summary, from the same TrendData');
    expect(find.byKey(pdfPreviewTrendChartsKey), findsOneWidget,
        reason: 'a non-sparse trend renders its charts');
    expect(find.text('Attacks per week'), findsOneWidget);
    expect(find.text('Attack duration'), findsOneWidget);
    expect(find.text('DHI score'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
      'sparse fixture: title + summary render, but NO chart elements',
      (tester) async {
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final now = DateTime.now();
    final attacks = [atk(now.subtract(const Duration(days: 2)))];
    await tester.runAsync(() async {
      await saveMeta(attacks.single);
    });
    final t =
        computeTrend(attacks: attacks, dhiHistory: const [], now: now);
    expect(t.hasContent, isTrue);
    expect(t.sparse, isTrue);

    await tester.pumpWidget(wrap());
    await settle(tester);
    expect(find.text('Trend (last 90 days)'), findsOneWidget);
    expect(find.text(expectedSummary(t)), findsOneWidget);
    expect(find.byKey(pdfPreviewTrendChartsKey), findsNothing,
        reason: 'a sparse trend is counts-only, exactly like the PDF');
    expect(find.text('Attacks per week'), findsNothing);
    expect(find.text('DHI score'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('empty fixture: no trend block at all', (tester) async {
    await tester.pumpWidget(wrap());
    await settle(tester);
    expect(find.text('Trend (last 90 days)'), findsNothing);
    expect(find.byKey(pdfPreviewTrendChartsKey), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
