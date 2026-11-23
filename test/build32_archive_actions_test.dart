// Build32 item B: archive record delete + remark.
//
// Pinned behaviours:
//   * delete removes the whole file set (mp4 + gyro + wave +
//     meta) and nothing else; a record with missing sidecars
//     still deletes cleanly;
//   * a USER-chosen deletion steps the archive guard's sentinel
//     down with it, so runArchiveGuardIn latches NO alarm where
//     the same drop without the note WOULD alarm (the counter-
//     case is pinned too - it is why the note exists);
//   * deleting the only baseline clears baseline state: the
//     store reads empty again (every surface derives presence
//     from the store, so a fresh recording is offered);
//   * remark round-trips: model json, save/load through the
//     meta file, edit, clear; an old meta without the key reads
//     as empty;
//   * the archive row previews the remark and its menu drives
//     the full delete flow (confirm dialog -> files gone ->
//     reload callback);
//   * the build30 home timeline is a read-time merge: a record
//     deleted from the store is simply not there on the next
//     home load.
import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/archive_guard.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

StoredAttack rec(int stamp,
        {String mode = 'attack', String remark = ''}) =>
    StoredAttack(
      stamp: stamp,
      startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
      recordedSeconds: 30,
      mode: mode,
      recorderKey: 'self',
      qcCode: 'good',
      videoPath: '$stamp.mp4',
      waveSummary: const {
        'analysis_state': 'done',
        'tri_display': 'notSeen',
        'beats_h': 0,
        'fps': 20.0,
        'sigma_u_h': 0.004,
        'frames': 600,
      },
      remark: remark,
    );

Future<Directory> seedRecord(Directory media, StoredAttack r,
    {bool sidecars = true}) async {
  await saveMetaTo(media, r);
  await File('${media.path}/${r.stamp}.mp4').writeAsString('video');
  if (sidecars) {
    await File('${media.path}/${r.stamp}.gyro.json')
        .writeAsString('{"samples":[]}');
    await File('${media.path}/${r.stamp}.wave.json')
        .writeAsString('{"analysis_state":"done"}');
  }
  return media;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('delete: the whole file set', () {
    test('all four files removed, neighbours untouched', () async {
      final root = await Directory.systemTemp.createTemp('fm3_b32_del');
      addTearDown(() => root.delete(recursive: true));
      final media = Directory('${root.path}/media/proto');
      await media.create(recursive: true);
      await seedRecord(media, rec(111));
      await seedRecord(media, rec(222));
      expect(await deleteRecordFilesFrom(media, 111), isTrue);
      for (final ext in recordFileExtensions) {
        expect(await File('${media.path}/111$ext').exists(), isFalse,
            reason: ext);
        expect(await File('${media.path}/222$ext').exists(), isTrue,
            reason: 'neighbour $ext');
      }
      final left = await loadAttacksFrom(media);
      expect(left.map((r) => r.stamp), [222]);
    });

    test('missing sidecars still delete cleanly', () async {
      final root = await Directory.systemTemp.createTemp('fm3_b32_del2');
      addTearDown(() => root.delete(recursive: true));
      final media = Directory('${root.path}/media/proto');
      await media.create(recursive: true);
      await seedRecord(media, rec(333), sidecars: false);
      expect(await deleteRecordFilesFrom(media, 333), isTrue);
      expect(await loadAttacksFrom(media), isEmpty);
    });
  });

  group('guard: a user-chosen deletion never alarms', () {
    test('sentinel steps down per deletion; guard stays silent',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('guard_last_count', 3);
      await prefs.setInt('guard_last_build', 32);
      await noteUserRecordDeletionIn(prefs);
      expect(prefs.getInt('guard_last_count'), 2);
      await noteUserRecordDeletionIn(prefs);
      expect(prefs.getInt('guard_last_count'), 1);

      final root = await Directory.systemTemp.createTemp('fm3_b32_guard');
      addTearDown(() => root.delete(recursive: true));
      final media = Directory('${root.path}/media/proto');
      await media.create(recursive: true);
      await seedRecord(media, rec(111));
      await runArchiveGuardIn(
          docsDir: root, mediaDir: media, prefs: prefs, build: 32);
      expect(prefs.getString('guard_alarm_json'), isNull);
      expect(prefs.getInt('guard_last_count'), 1);
    });

    test('counter-case: the same drop WITHOUT the note alarms',
        () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('guard_last_count', 3);
      await prefs.setInt('guard_last_build', 32);
      final root = await Directory.systemTemp.createTemp('fm3_b32_guard2');
      addTearDown(() => root.delete(recursive: true));
      final media = Directory('${root.path}/media/proto');
      await media.create(recursive: true);
      await seedRecord(media, rec(111));
      await runArchiveGuardIn(
          docsDir: root, mediaDir: media, prefs: prefs, build: 32);
      expect(prefs.getString('guard_alarm_json'), isNotNull);
    });

    test('no sentinel yet: the note is a no-op', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      await noteUserRecordDeletionIn(prefs);
      expect(prefs.getInt('guard_last_count'), isNull);
    });
  });

  group('baseline deletion clears baseline state', () {
    test('store reads empty after the baseline is deleted', () async {
      final root = await Directory.systemTemp.createTemp('fm3_b32_base');
      addTearDown(() => root.delete(recursive: true));
      final media = Directory('${root.path}/media/proto');
      await media.create(recursive: true);
      await seedRecord(media, rec(444, mode: 'baseline'));
      expect(await loadBaselinesFrom(media), hasLength(1));
      expect(await deleteRecordFilesFrom(media, 444), isTrue);
      expect(await loadBaselinesFrom(media), isEmpty);
    });
  });

  group('remark round-trip', () {
    test('model json: present, absent (old meta), edited, cleared',
        () {
      final r = rec(555, remark: '发作前吃了感冒药');
      final back = StoredAttack.fromJson(r.toJson());
      expect(back.remark, '发作前吃了感冒药');
      final old = Map<String, dynamic>.from(r.toJson())..remove('remark');
      expect(StoredAttack.fromJson(old).remark, '');
      expect(r.copyWith(remark: '改了').remark, '改了');
      expect(r.copyWith(remark: '').remark, '');
      expect(r.copyWith().remark, '发作前吃了感冒药');
    });

    test('through the meta file: save, edit, clear', () async {
      final root = await Directory.systemTemp.createTemp('fm3_b32_remark');
      addTearDown(() => root.delete(recursive: true));
      final media = Directory('${root.path}/media/proto');
      await media.create(recursive: true);
      await saveMetaTo(media, rec(666, remark: '第一条'));
      var all = await loadAttacksFrom(media);
      expect(all.single.remark, '第一条');
      await saveMetaTo(media, all.single.copyWith(remark: '第二条'));
      all = await loadAttacksFrom(media);
      expect(all.single.remark, '第二条');
      await saveMetaTo(media, all.single.copyWith(remark: ''));
      all = await loadAttacksFrom(media);
      expect(all.single.remark, '');
      // The stored json carries the key (forward compatibility).
      final raw = jsonDecode(
          await File('${media.path}/666.meta.json').readAsString());
      expect(raw['remark'], '');
    });
  });

  group('archive row: remark preview + menu delete flow', () {
    late Directory docs;
    late Directory media;

    setUp(() async {
      docs = await Directory.systemTemp.createTemp('fm3_b32_row');
      media = Directory('${docs.path}/media/proto');
      await media.create(recursive: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => docs.path,
      );
      SharedPreferences.setMockInitialValues({});
      localeNotifier.value = const Locale('zh');
    });

    tearDown(() async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              null);
      await docs.delete(recursive: true);
    });

    testWidgets('preview shows; menu delete confirms and removes',
        (tester) async {
      final r = rec(777, remark: '备注预览甲');
      await tester.runAsync(() async {
        await seedRecord(media, r);
      });
      var returned = 0;
      final s = await S.delegate.load(const Locale('zh'));
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => attackCard(
              ctx,
              s,
              attackFromStored(r),
              onReturn: () => returned++,
            ),
          ),
        ),
      ));
      await tester.pump();
      expect(find.text('备注预览甲'), findsOneWidget);
      expect(find.byIcon(Icons.more_vert), findsOneWidget);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      expect(find.text('删除记录'), findsOneWidget);
      expect(find.text('编辑备注'), findsOneWidget);
      await tester.tap(find.text('删除记录'));
      await tester.pumpAndSettle();
      // Second confirmation, permanence stated.
      expect(find.text('删除这条记录？'), findsOneWidget);
      expect(find.textContaining('永久删除'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, '删除'));
      // The delete chain crosses zones: dialog pop (fake) ->
      // platform channel + real file IO -> guard note -> the
      // reload callback. Alternate real-time windows with pumps
      // until the callback lands (bounded; a chain that never
      // completes fails the expect below, not the clock).
      for (var i = 0; i < 20 && returned == 0; i++) {
        await tester.runAsync(() =>
            Future<void>.delayed(const Duration(milliseconds: 150)));
        await tester.pump();
      }
      expect(returned, 1);
      final stillThere = await tester.runAsync(() async {
        return [
          for (final ext in recordFileExtensions)
            await File('${media.path}/777$ext').exists()
        ];
      });
      expect(stillThere, everyElement(isFalse));
      // The guard sentinel was created by the launch guard in
      // other flows; here no sentinel existed, so the note was
      // a no-op and no alarm state appeared either way.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('guard_alarm_json'), isNull);
    });

    testWidgets('cancel at the dialog deletes nothing', (tester) async {
      final r = rec(888);
      await tester.runAsync(() async {
        await seedRecord(media, r);
      });
      final s = await S.delegate.load(const Locale('zh'));
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('zh'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => attackCard(ctx, s, attackFromStored(r)),
          ),
        ),
      ));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('删除记录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      final stillThere = await tester.runAsync(() async {
        return [
          await File('${media.path}/888.meta.json').exists(),
          await File('${media.path}/888.mp4').exists(),
        ];
      });
      expect(stillThere, everyElement(isTrue));
    });
  });

  group('home timeline: a deleted record is gone on reload', () {
    testWidgets('read-time merge has nothing left to merge',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2340);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      // ALL dart:io inside runAsync: awaiting real IO in the
      // fake-async test body deadlocks (the build30 harness
      // header's standing warning - this test's first version
      // hung the full 10 minutes on exactly that).
      late final Directory docs;
      late final Directory media;
      final n = DateTime.now();
      final stamp =
          DateTime(n.year, n.month, n.day, 8, 15).millisecondsSinceEpoch;
      await tester.runAsync(() async {
        docs = await Directory.systemTemp.createTemp('fm3_b32_home');
        media = Directory('${docs.path}/media/proto');
        await media.create(recursive: true);
        await File('${docs.path}/checkins.json').writeAsString('{}');
        await seedRecord(media, rec(stamp));
      });
      addTearDown(() => docs.delete(recursive: true));
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
        const MethodChannel('plugins.flutter.io/path_provider'),
        (call) async => docs.path,
      );
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(
                const MethodChannel('plugins.flutter.io/path_provider'),
                null);
      });
      SharedPreferences.setMockInitialValues({});
      onboardingDone = true;
      localeNotifier.value = const Locale('zh');

      Future<void> pumpHome() async {
        await tester.pumpWidget(const DizzyApp());
        for (var i = 0; i < 30; i++) {
          await tester.runAsync(() =>
              Future<void>.delayed(const Duration(milliseconds: 100)));
          await tester.pump();
          if (find.textContaining('今天发作 1 次').evaluate().isNotEmpty ||
              find.textContaining('今天发作 0 次').evaluate().isNotEmpty) {
            return;
          }
        }
        fail('home summary never appeared');
      }

      await pumpHome();
      expect(find.textContaining('今天发作 1 次'), findsOneWidget);

      await tester.runAsync(() async {
        expect(await deleteRecordFilesFrom(media, stamp), isTrue);
      });
      // Full unmount, then a fresh home load: the merge reads
      // the store again and the record is simply absent.
      await tester.pumpWidget(const SizedBox());
      await pumpHome();
      expect(find.textContaining('今天发作 0 次'), findsOneWidget);
      expect(find.text('08:15'), findsNothing);
    });
  });
}
