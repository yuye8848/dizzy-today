// Build30 items 2-4: the home event timeline.
//
// Pinned behaviours:
//   * today's attack records merge into the timeline at read
//     time (seeded as a record-store meta file - checkins.json
//     deliberately contains NO attack entry, and the summary
//     still counts the attack);
//   * rows render in time order across the two sources;
//   * the summary line reads attacks-today / latest attack time /
//     current state = the latest entry of either kind;
//   * tapping a state button APPENDS an event (the store file
//     gains a second event; nothing is overwritten);
//   * per-event undo removes exactly that event from disk;
//   * an attack row opens the attack detail page;
//   * a busy day at a small viewport with 1.5x text still lays
//     out and scrolls to the SOS row (the home page has shipped
//     a blank/overflow regression twice - builds 17 and 20).
//
// Harness mirrors build20_home_test: real app shell, zh locale,
// path_provider redirected to seeded temp dirs; all dart:io in
// setUpAll or inside tester.runAsync (awaiting IO in the fake-
// async test body deadlocks).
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

  int at(int h, int m) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, h, m).millisecondsSinceEpoch;
  }

  setUpAll(() async {
    final today = checkinDayKey(DateTime.now());

    Future<Directory> seed(String name, Map<String, dynamic> checkins,
        {bool attackToday = false}) async {
      final d = await Directory.systemTemp.createTemp('fm3_b30_$name');
      await File('${d.path}/checkins.json')
          .writeAsString(jsonEncode(checkins));
      if (attackToday) {
        final proto = Directory('${d.path}/media/proto');
        await proto.create(recursive: true);
        final stamp = at(8, 15);
        await File('${proto.path}/$stamp.meta.json').writeAsString(jsonEncode({
          'stamp': stamp,
          'started_at': stamp,
          'recorded_seconds': 30,
          'mode': 'attack',
          'recorder': 'self',
          'duration': '',
          'trigger': '',
          'symptoms': <String>[],
          'severity': 3,
          'qc': 'good',
          'video': null,
          'wave': {
            'analysis_state': 'done',
            'tri_display': 'notSeen',
            'beats_h': 0,
            'fps': 20.0,
            'sigma_u_h': 0.004,
            'frames': 600,
          },
        }));
      }
      dirs[name] = d;
      return d;
    }

    await seed('merged', {
      today: [
        {'state': 'none', 'ts': at(9, 0)},
        {
          'state': 'mild',
          'ts': at(10, 30),
          'severity': 2,
          'trigger': 'poorSleep',
          'duration': 'hour',
        },
      ],
    }, attackToday: true);
    await seed('append', {
      today: [
        {'state': 'none', 'ts': at(9, 0)},
      ],
    });
    await seed('undo', {
      today: [
        {'state': 'none', 'ts': at(9, 0)},
        {'state': 'mild', 'ts': at(10, 0), 'severity': 2},
      ],
    });
    await seed('busy', {
      today: [
        {'state': 'none', 'ts': at(7, 0)},
        {'state': 'mild', 'ts': at(8, 0), 'severity': 1},
        {'state': 'none', 'ts': at(9, 0)},
        {'state': 'mild', 'ts': at(10, 0), 'severity': 3},
        {'state': 'none', 'ts': at(11, 0)},
      ],
    }, attackToday: true);
  });

  tearDownAll(() async {
    for (final d in dirs.values) {
      try {
        await d.delete(recursive: true);
      } catch (_) {}
    }
  });

  setUp(() {
    currentDir = dirs['merged'];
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

  Future<void> pumpShell(WidgetTester tester, Finder until) async {
    await tester.pumpWidget(const DizzyApp());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      if (until.evaluate().isNotEmpty) return;
    }
    fail('marker never appeared: $until');
  }

  Future<List<dynamic>> diskEvents(WidgetTester tester, Directory dir) async {
    final raw = await tester.runAsync(() async {
      final f = File('${dir.path}/checkins.json');
      if (!await f.exists()) return '';
      return f.readAsString();
    });
    if (raw == null || raw.isEmpty) return const [];
    final all = jsonDecode(raw) as Map<String, dynamic>;
    final v = all[checkinDayKey(DateTime.now())];
    return v is List ? v : const [];
  }

  Future<void> settleDisk(WidgetTester tester, Directory dir,
      bool Function(List<dynamic>) test) async {
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      if (test(await diskEvents(tester, dir))) return;
    }
    fail('stored events never matched');
  }

  testWidgets('merged timeline: records and check-ins interleave '
      'by time; summary counts the record-store attack',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['merged'];
    await pumpShell(tester, find.text('发作记录'));
    expect(tester.takeException(), isNull);
    // Summary: 1 attack (from the record store - checkins.json
    // holds no attack entry), latest 08:15, current = the 10:30
    // mild event.
    expect(find.textContaining('今天发作 1 次'), findsOneWidget);
    expect(find.textContaining('最近一次 08:15'), findsOneWidget);
    expect(find.textContaining('当前：有点晕'), findsOneWidget);
    // The attack row carries its tri-state chip.
    expect(find.text('未见眼震'), findsOneWidget);
    // Time order across sources: 08:15 attack < 09:00 none <
    // 10:30 mild.
    final yAtk = tester.getTopLeft(find.text('08:15')).dy;
    final yNone = tester.getTopLeft(find.text('09:00')).dy;
    final yMild = tester.getTopLeft(find.text('10:30')).dy;
    expect(yAtk < yNone && yNone < yMild, isTrue);
    // Attack button present alongside the day's events.
    expect(find.text('发作了，开始录制'), findsOneWidget);
  });

  testWidgets('attack row opens the attack detail page',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['merged'];
    await pumpShell(tester, find.text('发作记录'));
    await tester.tap(find.text('发作记录'));
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      if (find.byType(AttackDetail).evaluate().isNotEmpty) break;
    }
    expect(tester.takeException(), isNull);
    expect(find.byType(AttackDetail), findsOneWidget);
  });

  testWidgets('state button appends an event instead of '
      'overwriting the day', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['append'];
    await pumpShell(tester, find.text('今日时间线'));
    expect(await diskEvents(tester, currentDir!), hasLength(1));
    // The state button is the first 不晕 in tree order (the
    // timeline row below it is the second).
    await tester.tap(find.text('不晕').first);
    await settleDisk(tester, currentDir!,
        (ev) => ev.length == 2 && ev.every((e) => e['state'] == 'none'));
    expect(tester.takeException(), isNull);
    // Button + two event rows.
    expect(find.text('不晕'), findsNWidgets(3));
  });

  testWidgets('per-event undo removes exactly that event',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['undo'];
    await pumpShell(tester, find.text('撤销'));
    expect(find.text('撤销'), findsNWidgets(2));
    // Undo the LATER (mild) row: its undo button is the second.
    await tester.tap(find.text('撤销').last);
    await settleDisk(tester, currentDir!,
        (ev) => ev.length == 1 && ev.single['state'] == 'none');
    expect(tester.takeException(), isNull);
    // The mild row is gone; its button label remains (the state
    // button), the none row remains.
    expect(find.text('有点晕'), findsOneWidget);
    expect(find.text('不晕'), findsNWidgets(2));
    expect(find.text('撤销'), findsOneWidget);
  });

  testWidgets('busy day at 360x640 with 1.5x text: no overflow, '
      'SOS reachable by scrolling', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    currentDir = dirs['busy'];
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
      if (find.text('发作记录').evaluate().isNotEmpty) break;
    }
    expect(tester.takeException(), isNull);
    expect(find.text('发作了，开始录制'), findsOneWidget);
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
