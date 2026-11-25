// Build36: pending analyses must not hang at "analysing"
// forever.
//
// The defect (device, 2026-11-25): a record stopped at 14:08
// entered the build35 background queue; the app was swiped
// away, the job died with the process, and 29 minutes later
// the record still read "Analysing · ready in about 2
// minutes". Two holes: (1) the ONLY enqueue call site was the
// stop path - app start, the archive and the detail pages
// never looked for pending records again; (2) a crashed job
// settled silently, leaving its record 'pending' with no
// retry and no honest label.
//
// The fix pinned here:
//  * recoverPendingAnalyses() scans the store (app start /
//    archive entry / detail entry all call it) and re-enqueues
//    every pending record that has a video, through the same
//    serial coordinator - never twice for one stamp;
//  * a throwing job settles as unsaved, does not wedge the
//    queue, and its record is retried by the next scan;
//  * the detail pages' wording follows the job: the ~2-minute
//    hint shows only while a job is queued or running, and a
//    record pending >10 minutes with no job running reads
//    "Analysis incomplete", not "Analysing".

import 'dart:async';
import 'dart:io';

import 'package:dizzy_today/analysis_queue.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_video_platform.dart';

AnalysisJobSpec _spec(int stamp) => AnalysisJobSpec(
      stamp: stamp,
      mode: 'attack',
      videoPath: null,
      liveFrames: const [],
      liveStats: null,
      captureQc: 'good',
    );

/// A record that landed [age] ago (startedAt + recordedSeconds
/// = landed [age] before now) in the given lifecycle state.
StoredAttack _record(
  int stamp, {
  String mode = 'attack',
  String state = 'pending',
  String? videoPath,
  Duration age = Duration.zero,
  int recordedSeconds = 30,
}) {
  final landed = DateTime.now().subtract(age);
  return StoredAttack(
    stamp: stamp,
    startedAt: landed.subtract(Duration(seconds: recordedSeconds)),
    recordedSeconds: recordedSeconds,
    mode: mode,
    recorderKey: 'self',
    qcCode: 'good',
    videoPath: videoPath,
    waveSummary: {'analysis_state': state},
  );
}

AnalysisOutcome _outcome(int stamp, {bool saved = true}) => AnalysisOutcome(
    stamp: stamp,
    record: null,
    waveSummary: const {'analysis_state': 'done'},
    analysis: null,
    saved: saved);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('coordinator dedupe (build36)', () {
    test('enqueueing an active stamp returns the live job; the '
        'body runs once', () async {
      final coord = AnalysisCoordinator();
      var calls = 0;
      final gate = Completer<void>();
      coord.body = (spec) async {
        calls++;
        await gate.future;
        return _outcome(spec.stamp);
      };
      final f1 = coord.enqueue(_spec(42));
      final f2 = coord.enqueue(_spec(42));
      expect(identical(f1, f2), isTrue,
          reason: 'the second enqueue must join the live job');
      gate.complete();
      await f1;
      await f2;
      expect(calls, 1, reason: 'one record, one pass');
      expect(coord.isActive(42), isFalse);
      // After the job settles the stamp is free again (a later
      // recovery scan may enqueue a genuinely new pass).
      final f3 = coord.enqueue(_spec(42));
      await f3;
      expect(calls, 2);
    });
  });

  group('recoverPendingAnalyses over the real store', () {
    late Directory docsDir;
    late Directory mediaDir;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b36_recovery');
      mediaDir = Directory('${docsDir.path}/media/proto');
      await mediaDir.create(recursive: true);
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

    Future<String> seedVideo(int stamp) async {
      final f = File('${mediaDir.path}/$stamp.mp4');
      await f.writeAsBytes(List.filled(64, 3));
      return f.path;
    }

    /// Wait until every stamp has a settled outcome. Polls
    /// lastOutcomeFor rather than the completions stream: the
    /// stream is broadcast, so a job that settles before a
    /// listener attaches (a fake body settles in a microtask)
    /// would be missed and the wait would race.
    Future<Set<int>> awaitOutcomes(
        AnalysisCoordinator coord, Set<int> stamps) async {
      final got = <int>{};
      for (var i = 0; i < 500 && !got.containsAll(stamps); i++) {
        for (final s in stamps) {
          if (coord.lastOutcomeFor(s) != null) got.add(s);
        }
        if (got.containsAll(stamps)) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      return got;
    }

    test(
        'startup recovery runs pre-existing pending records to '
        'done; video-less pending and recording drafts are left '
        'alone', () async {
      const atk = 880001, base = 880002, noVideo = 880003,
          draft = 880004, doneRec = 880005;
      await saveMeta(_record(atk, videoPath: await seedVideo(atk)));
      await saveMeta(
          _record(base, mode: 'baseline', videoPath: await seedVideo(base)));
      // Pending but its video file is gone: nothing to analyse,
      // the record keeps its placeholder semantics.
      await saveMeta(_record(noVideo,
          videoPath: '${mediaDir.path}/$noVideo.mp4'));
      // A 'recording' draft is not pending: never enqueued.
      await saveMeta(_record(draft,
          state: 'recording', videoPath: await seedVideo(draft)));
      await saveMeta(_record(doneRec,
          state: 'done', videoPath: await seedVideo(doneRec)));

      final coord = AnalysisCoordinator(); // production body
      final enqueued = await recoverPendingAnalyses(coordinator: coord);
      expect(enqueued.toSet(), {atk, base});
      final settled = await awaitOutcomes(coord, {atk, base});
      expect(settled, {atk, base});
      expect((await loadRecordByStamp(atk))!.analysisState, 'done');
      expect((await loadRecordByStamp(base))!.analysisState, 'done');
      expect((await loadRecordByStamp(noVideo))!.analysisState, 'pending',
          reason: 'no video: not enqueued, not settled, not lost');
      expect((await loadRecordByStamp(draft))!.analysisState, 'recording');
    });

    test(
        'a throwing job does not wedge the queue, stays pending, '
        'and is retried by the next recovery scan', () async {
      const bad = 880012, good = 880011; // bad is newer: runs first
      await saveMeta(_record(bad, videoPath: await seedVideo(bad)));
      await saveMeta(_record(good, videoPath: await seedVideo(good)));
      final coord = AnalysisCoordinator();
      final calls = <int>[];
      coord.body = (spec) async {
        calls.add(spec.stamp);
        if (spec.stamp == bad) throw StateError('boom');
        return _outcome(spec.stamp); // settles without a disk write
      };
      final first = await recoverPendingAnalyses(coordinator: coord);
      expect(first.toSet(), {bad, good});
      final settled = await awaitOutcomes(coord, {bad, good});
      expect(settled, {bad, good});
      expect(calls, [bad, good],
          reason: 'the job behind the crashed one still ran');
      expect(coord.lastOutcomeFor(bad)!.saved, isFalse);
      expect((await loadRecordByStamp(bad))!.analysisState, 'pending',
          reason: 'a crashed pass leaves the record pending');

      // Next scan (the production body this time): the failed
      // record is picked up again and settles for real. Wait on
      // the DISK state, not the outcome slot: lastOutcomeFor
      // still holds scan 1's crashed outcome and would release
      // the wait before scan 2's pass has even run.
      coord.body = null;
      final second = await recoverPendingAnalyses(coordinator: coord);
      expect(second, contains(bad));
      for (var i = 0;
          i < 500 &&
              (await loadRecordByStamp(bad))!.analysisState != 'done';
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect((await loadRecordByStamp(bad))!.analysisState, 'done');
    });

    test('racing scans never double-enqueue a stamp', () async {
      final coord = AnalysisCoordinator();
      var calls = 0;
      final gate = Completer<void>();
      coord.body = (spec) async {
        calls++;
        await gate.future;
        return _outcome(spec.stamp);
      };
      final rec = _record(880021, videoPath: '/virtual/880021.mp4');
      Future<List<int>> scan() => recoverPendingAnalyses(
            coordinator: coord,
            loadRecords: () async => [rec],
            videoPresent: (_) => true,
          );
      final results = await Future.wait([scan(), scan(), scan()]);
      final claimed = [for (final r in results) ...r];
      expect(claimed, [880021],
          reason: 'exactly one scan may claim the record');
      gate.complete();
      await awaitOutcomes(coord, {880021});
      expect(calls, 1, reason: 'one record, one pass, however '
          'many scans raced');
    });
  });

  group('pending wording (pure)', () {
    final now = DateTime(2026, 11, 25, 14, 37);
    StoredAttack aged(Duration age) => StoredAttack(
          stamp: 880031,
          startedAt: now.subtract(age).subtract(const Duration(seconds: 30)),
          recordedSeconds: 30,
          mode: 'attack',
          recorderKey: 'self',
          qcCode: 'good',
          waveSummary: const {'analysis_state': 'pending'},
        );

    test('isStalePending: the 10-minute line', () {
      expect(aged(const Duration(minutes: 9)).isStalePending(now), isFalse);
      expect(aged(const Duration(minutes: 10)).isStalePending(now), isFalse,
          reason: 'exactly at the threshold is not beyond it');
      expect(aged(const Duration(minutes: 10, seconds: 1))
          .isStalePending(now), isTrue);
      // The device case: 29 minutes.
      expect(aged(const Duration(minutes: 29)).isStalePending(now), isTrue);
    });

    test('pendingDisplayFor: hint only with a live job; stale '
        'without one is incomplete', () {
      final fresh = aged(const Duration(minutes: 2));
      expect(pendingDisplayFor(fresh, jobActive: true, now: now),
          PendingDisplay.active);
      expect(pendingDisplayFor(fresh, jobActive: false, now: now),
          PendingDisplay.waiting);
      final stale = aged(const Duration(minutes: 29));
      expect(pendingDisplayFor(stale, jobActive: false, now: now),
          PendingDisplay.incomplete);
      expect(pendingDisplayFor(stale, jobActive: true, now: now),
          PendingDisplay.active,
          reason: 'a resumed job earns the analysing label back');
    });
  });

  group('AttackDetail pending wording (widget)', () {
    late Directory docsDir;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b36_detail');
      await Directory('${docsDir.path}/media/proto').create(recursive: true);
      // The dummy videos are written HERE, in setUp's real
      // async context: awaiting a real file write inside a
      // testWidgets body deadlocks the fake zone (the roi
      // harness's writeSidecar rule) - the first version of
      // these tests hung for exactly that reason.
      for (final stamp in [880041, 880042]) {
        await File('${docsDir.path}/media/proto/$stamp.mp4')
            .writeAsBytes(List.filled(64, 3));
      }
      VideoPlayerPlatform.instance = FakeVideoPlayerPlatform();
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

    Widget wrap(Widget child) => MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: child,
        );

    Future<void> pumpDetail(WidgetTester tester, StoredAttack rec) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // Fake-zone pumps, the fullscreen harness's style: the
      // assertions read the chip/card the page builds from the
      // record it was handed, not the disk futures behind it
      // (those stay in flight harmlessly). What deadlocked the
      // first version of these tests was not the pump at all:
      // the test bodies awaited real file writes, which a
      // testWidgets body must never do (see setUp).
      await tester.pumpWidget(wrap(AttackDetail(attack: attackFromStored(rec))));
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    testWidgets(
        'stale pending (the 29-minute device case): reads '
        '"Analysis incomplete", no 2-minute hint, re-analysis '
        'entry present', (tester) async {
      const stamp = 880041;
      final rec = _record(stamp,
          videoPath: '${docsDir.path}/media/proto/$stamp.mp4',
          age: const Duration(minutes: 29));
      await pumpDetail(tester, rec);
      expect(find.text('Analysis incomplete'), findsWidgets,
          reason: 'chip and card both drop the analysing label');
      expect(find.text('Analysing'), findsNothing);
      expect(
          find.text(
              'The report will be ready in about 2 minutes. You can leave this page — progress is shown in the archive.'),
          findsNothing,
          reason: 'no job is running: the promise must not print');
      expect(find.byIcon(Icons.refresh), findsOneWidget,
          reason: 'the manual re-analysis entry stays reachable');
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'fresh pending with a live job: "Analysing" plus the '
        '~2-minute hint', (tester) async {
      final coord = AnalysisCoordinator.instance;
      final savedBody = coord.body;
      final gate = Completer<void>();
      coord.body = (spec) async {
        await gate.future;
        return _outcome(spec.stamp);
      };
      const stamp = 880042;
      final job = coord.enqueue(_spec(stamp));
      final rec = _record(stamp,
          videoPath: '${docsDir.path}/media/proto/$stamp.mp4',
          age: const Duration(minutes: 1));
      await pumpDetail(tester, rec);
      expect(find.text('Analysing'), findsWidgets);
      expect(
          find.text(
              'The report will be ready in about 2 minutes. You can leave this page — progress is shown in the archive.'),
          findsOneWidget);
      expect(find.text('Analysis incomplete'), findsNothing);
      gate.complete();
      await job;
      coord.body = savedBody;
      await tester.pumpWidget(const SizedBox());
    });
  });
}
