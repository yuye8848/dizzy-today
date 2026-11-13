// Archive note-card regression (build17, 2026-11-13).
//
// Through build16 the archive page rendered the ARB demo strings
// noteCardTitle/noteCardSub as a note card UNCONDITIONALLY: on a
// fresh install the user was shown a "note" dated Nov 6 about ear
// pressure after a flight that they never wrote. The card now
// renders the latest REAL note from record_store, or nothing.
// These tests pin both halves against a mocked app-documents dir.
import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

const _demoTitle = '笔记 — 11 月 6 日';
const _demoSub = '坐完飞机后左耳发闷，连着两晚没睡好。';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory docs;

  setUp(() async {
    docs = await Directory.systemTemp.createTemp('dizzy_archive_test');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => docs.path,
    );
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    await docs.delete(recursive: true);
  });

  Widget wrap() => MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: const ArchivePage(),
      );

  // The archive page loads via real file IO; inside the
  // testWidgets fake-async zone those futures only complete under
  // runAsync, so pump the page there, let the loads finish in real
  // time, then render the resolved state with a normal pump.
  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.pumpWidget(wrap());
      await Future<void>.delayed(const Duration(milliseconds: 400));
    });
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('fresh install: no fake note card, honest empty summary',
      (tester) async {
    localeNotifier.value = const Locale('zh');
    await settle(tester);
    expect(find.text(_demoTitle), findsNothing);
    expect(find.text(_demoSub), findsNothing);
    // The monthly card must be the honest empty text, not counts.
    expect(find.textContaining('本月还没有记录'), findsOneWidget);
  });

  testWidgets('real note in store: card shows the real note only',
      (tester) async {
    final note = {
      'ts': 1794000000000,
      'title': '复诊前夜记录',
      'body': '昨晚耳鸣明显，今早好转。',
      'include_in_report': false,
    };
    // Real file IO must run OUTSIDE the testWidgets fake-async
    // zone: awaiting it in the test body deadlocks the suite (the
    // first version of this test hung the whole run for exactly
    // this reason - the app code under test was never the problem).
    await tester.runAsync(() =>
        File('${docs.path}/notes.json').writeAsString(jsonEncode([note])));
    // Tall viewport: the archive ListView is lazy, so the note
    // card (below the monthly + baseline cards) is only built
    // when it fits/scrolls into view - give it room to fit.
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    localeNotifier.value = const Locale('zh');
    await settle(tester);
    expect(find.text(_demoTitle), findsNothing);
    expect(find.text(_demoSub), findsNothing);
    expect(find.text('复诊前夜记录'), findsOneWidget);
    expect(find.text('昨晚耳鸣明显，今早好转。'), findsOneWidget);
  });
}
