// Build20 defect-1 regression: the home page rendered COMPLETELY
// BLANK on the user's phone (build19, screenshot 2026-11-22 08:09 -
// title bar and bottom nav present, body white).
//
// Root cause: build17 wrapped the home Column in a
// SingleChildScrollView + ConstrainedBox(minHeight: viewport).
// ConstrainedBox passes an UNBOUNDED maxHeight through, and the
// Column's Spacer (a flex child) cannot lay out in unbounded
// height: debug builds throw "RenderFlex children have non-zero
// flex but incoming height constraints are unbounded", release
// builds paint nothing. The fix adds IntrinsicHeight so the
// column gets a finite height. The pre-existing layout test
// missed this because its error collector swallowed every
// non-"overflowed by" exception and it never asserted that any
// home content exists; these tests assert CONTENT.
//
// Harness notes: the real app shell (DizzyApp, onboardingDone,
// zh via localeNotifier, real gen-l10n delegates) with
// path_provider redirected to temp dirs whose checkins.json is
// seeded in setUpAll. All dart:io happens in setUpAll (real
// async) - awaiting IO inside the test body deadlocks the
// fake-async zone. The check-in load lands over several real-IO
// hops, so the settle loop pumps until the marker appears.
import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dirs = <String, Directory>{};
  Directory? currentDir;

  setUpAll(() async {
    final today = checkinDayKey(DateTime.now());
    final seeds = <String, Map<String, dynamic>>{
      'empty': {},
      'none': {
        today: {'state': 'none', 'ts': 1},
      },
      'mild': {
        today: {
          'state': 'mild',
          'severity': 3,
          'trigger': 'poorSleep',
          'duration': 'dur2',
          'ts': 1,
        },
      },
    };
    for (final e in seeds.entries) {
      final d = await Directory.systemTemp.createTemp('fm3_b20_${e.key}');
      await File('${d.path}/checkins.json')
          .writeAsString(jsonEncode(e.value));
      dirs[e.key] = d;
    }
  });

  tearDownAll(() async {
    for (final d in dirs.values) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
  });

  setUp(() {
    currentDir = dirs['empty'];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => currentDir!.path,
    );
    SharedPreferences.setMockInitialValues({});
    onboardingDone = true;
    localeNotifier.value = const Locale('zh');
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
  });

  /// Pump the app, then alternate real-IO windows and frames until
  /// [until] matches (the persisted check-in load needs several
  /// event-loop turns to land its setState).
  Future<void> pumpShell(WidgetTester tester, Finder until) async {
    await tester.pumpWidget(const DizzyApp());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      if (until.evaluate().isNotEmpty) return;
    }
  }

  testWidgets('home body renders: no check-in today shows the '
      'date, the question, the always-on attack button and the '
      'empty timeline', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['empty'];
    await pumpShell(tester, find.text('今天还没有记录'));
    expect(tester.takeException(), isNull);
    // Date line (e.g. "11 月 22 日，星期六") above the question.
    expect(find.textContaining('月'), findsWidgets);
    expect(find.text('今天晕了吗？'), findsOneWidget);
    expect(find.text('不晕'), findsOneWidget);
    expect(find.text('有点晕'), findsOneWidget);
    // Build30: the attack entry is the permanent recording
    // button, not a state that a check-in can replace.
    expect(find.text('发作了，开始录制'), findsOneWidget);
    expect(find.text('今天还没有记录'), findsOneWidget);
    expect(find.textContaining('今天发作 0 次'), findsOneWidget);
  });

  testWidgets('home body renders: checked in none today (v1 '
      'single-entry day reads as one timeline event)', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['none'];
    await pumpShell(tester, find.textContaining('当前：不晕'));
    expect(tester.takeException(), isNull);
    expect(find.text('今天晕了吗？'), findsOneWidget);
    // The attack button survives the check-in (the build29
    // regression this redesign removes).
    expect(find.text('发作了，开始录制'), findsOneWidget);
    // 不晕 appears twice: the state button AND the timeline row.
    expect(find.text('不晕'), findsNWidgets(2));
    expect(find.textContaining('当前：不晕'), findsOneWidget);
    expect(find.textContaining('录一段我现在的眼睛'), findsOneWidget);
  });

  testWidgets('home body renders: checked in mild today',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['mild'];
    await pumpShell(tester, find.textContaining('当前：有点晕'));
    expect(tester.takeException(), isNull);
    expect(find.textContaining('当前：有点晕'), findsOneWidget);
    // The mild event's fields render on its timeline row.
    expect(find.textContaining('严重程度'), findsOneWidget);
    expect(find.textContaining('录一段我现在的眼睛'), findsOneWidget);
  });

  testWidgets('home at 1.5x font on a small viewport: content '
      'complete and scrollable down to the SOS row', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['none'];
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: c!,
      ),
      home: const HomePage(),
    ));
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      if (find.textContaining('当前：不晕').evaluate().isNotEmpty) break;
    }
    expect(tester.takeException(), isNull);
    expect(find.text('今天晕了吗？'), findsOneWidget);
    expect(find.textContaining('当前：不晕'), findsOneWidget);
    // The SOS row sits at the very bottom of the scrollable body;
    // it must be reachable by scrolling, with no overflow error
    // on the way (an overflow would surface via takeException).
    await tester.scrollUntilVisible(
      find.text('SOS — 这次发作很严重时请长按'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('SOS — 这次发作很严重时请长按'), findsOneWidget);
  });
}
