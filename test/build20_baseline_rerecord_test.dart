// Build20 defect-2: the baseline detail page gains a
// "re-record baseline" entry. Through build19 an existing
// baseline opened this page with no way back into recording,
// and the home page's record-baseline button only renders on a
// 'none'/'mild' check-in day - a user who had just recorded a
// baseline (or checked in as an attack) had NO re-record entry
// anywhere (user report 2026-11-22: "没有再次录制的按键").
//
// This test pins the entry's presence on the page. The store
// side it relies on - loadBaselinesFrom newest-first with older
// baselines retained - is already pinned by
// record_store_test.dart. The button is not tapped here: the
// recorder needs a real camera, which the test environment
// does not have; the push target is the same RecordPage route
// the home page uses.
import 'dart:io';

import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tmp;

  setUpAll(() async {
    tmp = await Directory.systemTemp.createTemp('fm3_b20_rerecord');
  });

  tearDownAll(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  setUp(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (call) async => tmp.path,
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
  });

  testWidgets('baseline detail page shows the re-record entry',
      (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.reset);
    final stamp = DateTime(2026, 11, 22, 8, 18).millisecondsSinceEpoch;
    final baseline = StoredAttack(
      stamp: stamp,
      startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
      recordedSeconds: 30,
      mode: 'baseline',
      recorderKey: 'self',
      qcCode: 'good',
    );
    await tester.pumpWidget(MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      home: BaselineDetailPage(baseline: baseline),
    ));
    // The wave load does real file IO (no sidecar in the temp
    // dir -> the fallback card); give it event-loop turns.
    for (var i = 0; i < 15; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(
      find.text('重新录制基线'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.text('重新录制基线'), findsOneWidget);
    expect(
      find.ancestor(
          of: find.text('重新录制基线'), matching: find.byType(OutlinedButton)),
      findsOneWidget,
    );
  });
}
