// Build39: home timeline attack-row alignment lock.
//
// Bug (user screenshot, 2026-11-26): on the home 今日时间线， an
// attack row's 发作记录 label and its verdict Chip （未见眼震） sat
// at different vertical centres - the chip hung lower than the
// text. Cause: the row's Row used CrossAxisAlignment.start while
// the Chip (~32 px) is much taller than the text line (~19 px),
// so top-alignment put their centres ~half the height difference
// apart. Fix: the attack row centres its children vertically.
//
// Harness mirrors build30_home_test: real app shell, zh locale,
// path_provider redirected to a seeded temp dir holding one of
// today's attack records with a finished notSeen verdict.
import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Directory? currentDir;

  int at(int h, int m) {
    final n = DateTime.now();
    return DateTime(n.year, n.month, n.day, h, m).millisecondsSinceEpoch;
  }

  setUpAll(() async {
    final d = await Directory.systemTemp.createTemp('fm3_b39_align');
    currentDir = d;
    final today = checkinDayKey(DateTime.now());
    await File('${d.path}/checkins.json').writeAsString(jsonEncode({
      today: <Map<String, dynamic>>[],
    }));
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
  });

  tearDownAll(() async {
    try {
      await currentDir?.delete(recursive: true);
    } catch (_) {}
  });

  setUp(() {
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

  testWidgets('build39 timeline row alignment: attack label and '
      'verdict chip share one vertical centre', (tester) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(const DizzyApp());
    for (var i = 0; i < 30; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      if (find.byType(Chip).evaluate().isNotEmpty) break;
    }
    expect(tester.takeException(), isNull);

    final chip = find.byType(Chip);
    expect(chip, findsOneWidget);
    // The 发作记录 label inside the same Row as the chip.
    final row = find.ancestor(of: chip, matching: find.byType(Row)).first;
    final label = find.descendant(of: row, matching: find.text('发作记录'));
    expect(label, findsOneWidget);
    final time = find.descendant(of: row, matching: find.text('08:15'));
    expect(time, findsOneWidget);

    final chipCentre = tester.getCenter(chip);
    final labelCentre = tester.getCenter(label);
    final timeCentre = tester.getCenter(time);
    expect((labelCentre.dy - chipCentre.dy).abs(), lessThan(1.0),
        reason: '发作记录 label centre vs chip centre vertical offset');
    expect((timeCentre.dy - chipCentre.dy).abs(), lessThan(1.0),
        reason: 'time text centre vs chip centre vertical offset');
  });
}
