// Build36 item D: the wait-or-background choice and the
// honest countdown.
//
// The user's words (2026-11-25): after stopping a recording
// you should be able to CHOOSE - wait on the completion page
// (with a countdown) or let the analysis run in the
// background - and the analysing cards should carry the
// countdown too. The honesty rules pinned here:
//  * the countdown is anchored on ~2 minutes and calibrated
//    by route-A stage progress when progress exists;
//  * it ticks down as time passes;
//  * past the estimate it must NOT sit at 0:00 or pretend to
//    be done - it reads "still analysing" (item B's truthful
//    state takes over);
//  * both choices are present and reachable on the completion
//    pages while the job runs.

import 'dart:async';
import 'dart:io';

import 'package:dizzy_today/analysis_queue.dart';
import 'package:dizzy_today/frame_sampling.dart';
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

StoredAttack _record(
  int stamp, {
  String? videoPath,
  Duration age = Duration.zero,
  int recordedSeconds = 30,
}) {
  final landed = DateTime.now().subtract(age);
  return StoredAttack(
    stamp: stamp,
    startedAt: landed.subtract(Duration(seconds: recordedSeconds)),
    recordedSeconds: recordedSeconds,
    mode: 'attack',
    recorderKey: 'self',
    qcCode: 'good',
    videoPath: videoPath,
    waveSummary: const {'analysis_state': 'pending'},
  );
}

AnalysisOutcome _outcome(int stamp) => AnalysisOutcome(
    stamp: stamp,
    record: null,
    waveSummary: const {'analysis_state': 'done'},
    analysis: null,
    saved: true);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('analysisRemaining (pure)', () {
    final t0 = DateTime(2026, 11, 25, 12, 0, 0);

    test('anchored on ~2 minutes and ticks down with time', () {
      expect(analysisRemaining(startedAt: t0, now: t0),
          const Duration(seconds: 120));
      expect(
          analysisRemaining(
              startedAt: t0, now: t0.add(const Duration(seconds: 30))),
          const Duration(seconds: 90));
      expect(
          analysisRemaining(
              startedAt: t0, now: t0.add(const Duration(seconds: 119))),
          const Duration(seconds: 1));
      final r10 = analysisRemaining(
          startedAt: t0, now: t0.add(const Duration(seconds: 10)))!;
      final r20 = analysisRemaining(
          startedAt: t0, now: t0.add(const Duration(seconds: 20)))!;
      final r30 = analysisRemaining(
          startedAt: t0, now: t0.add(const Duration(seconds: 30)))!;
      expect(r10 > r20 && r20 > r30, isTrue,
          reason: 'the estimate strictly decreases as time passes');
    });

    test('past the estimate: null, never a frozen 0:00', () {
      expect(
          analysisRemaining(
              startedAt: t0, now: t0.add(const Duration(seconds: 120))),
          isNull);
      expect(
          analysisRemaining(
              startedAt: t0, now: t0.add(const Duration(minutes: 10))),
          isNull);
    });

    test('stage progress calibrates the projection', () {
      // Halfway through extraction at 30 s in: a quarter of
      // the whole pass is done, projecting 90 s left.
      expect(
          analysisRemaining(
              startedAt: t0,
              now: t0.add(const Duration(seconds: 30)),
              progress: const AnalysisProgress(
                  AnalysisStage.extracting, 30, 60)),
          const Duration(seconds: 90));
      // Halfway through the analysis stage at 60 s in: three
      // quarters done, projecting 20 s left.
      expect(
          analysisRemaining(
              startedAt: t0,
              now: t0.add(const Duration(seconds: 60)),
              progress: const AnalysisProgress(
                  AnalysisStage.analyzing, 30, 60)),
          const Duration(seconds: 20));
      // A completed progress report must not divide by zero or
      // pin the estimate: the plain anchor rule applies.
      expect(
          analysisRemaining(
              startedAt: t0,
              now: t0.add(const Duration(seconds: 30)),
              progress: const AnalysisProgress(
                  AnalysisStage.analyzing, 60, 60)),
          const Duration(seconds: 90));
    });
  });

  group('coordinator progress plumbing', () {
    test('the running job\'s stage, start time and the spec\'s '
        'own callback are all wired; both clear at settle',
        () async {
      final coord = AnalysisCoordinator();
      final gate = Completer<void>();
      AnalysisProgress? ownCallback;
      coord.body = (spec) async {
        spec.onProgress
            ?.call(const AnalysisProgress(AnalysisStage.extracting, 3, 10));
        await gate.future;
        return _outcome(spec.stamp);
      };
      final events = <(int, AnalysisProgress)>[];
      final sub = coord.progressEvents.listen(events.add);
      final job = coord.enqueue(AnalysisJobSpec(
        stamp: 880050,
        mode: 'attack',
        videoPath: null,
        liveFrames: const [],
        liveStats: null,
        captureQc: 'good',
        onProgress: (p) => ownCallback = p,
      ));
      // Wait for the map AND the broadcast delivery: the map
      // write is synchronous inside the progress callback, the
      // stream event lands a beat later.
      for (var i = 0;
          i < 100 &&
              (coord.lastProgressFor(880050) == null || events.isEmpty);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(coord.jobStartedAt(880050), isNotNull);
      expect(coord.lastProgressFor(880050)?.done, 3);
      expect(coord.lastProgressFor(880050)?.total, 10);
      expect(ownCallback?.done, 3,
          reason: 'the spec\'s own onProgress still fires');
      expect(events, hasLength(1));
      expect(events.single.$1, 880050);
      gate.complete();
      await job;
      expect(coord.jobStartedAt(880050), isNull);
      expect(coord.lastProgressFor(880050), isNull);
      await sub.cancel();
    });
  });

  group('completion-page choice + detail countdown (widget)', () {
    late Directory docsDir;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b36_wait');
      await Directory('${docsDir.path}/media/proto').create(recursive: true);
      // Written here, in setUp's real async context - never
      // inside a testWidgets body (fake-zone deadlock rule).
      for (final stamp in [880061, 880062]) {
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

    /// Block the singleton coordinator's queue with one gated
    /// job; [alsoQueue] stamps queue behind it (active but not
    /// started - their countdown anchors on the record's
    /// landing time). Returns the release function.
    Future<void> Function() blockQueue(List<int> alsoQueue) {
      final coord = AnalysisCoordinator.instance;
      final gate = Completer<void>();
      coord.body = (spec) async {
        await gate.future;
        return _outcome(spec.stamp);
      };
      final jobs = <Future<AnalysisOutcome>>[
        coord.enqueue(_spec(880060)),
        for (final s in alsoQueue) coord.enqueue(_spec(s)),
      ];
      return () async {
        gate.complete();
        await Future.wait(jobs);
        coord.body = null;
      };
    }

    testWidgets(
        'baseline completion page: both choices are offered; '
        'waiting shows the live stage and keeps the way out',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final release = await blockQueue([880051]);
      // The queued stamp is the page's pending record: the job
      // is active (queued behind the blocker), so the page
      // opens in its analysing state.
      await tester.pumpWidget(wrap(const BaselineDonePage(
          saved: true, pendingStamp: 880051)));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Wait for the analysis to finish'),
          findsOneWidget);
      expect(find.text('Analyse in the background'), findsOneWidget);
      expect(find.textContaining('s left'), findsWidgets,
          reason: 'the countdown rides along with the choice');
      await tester.tap(find.text('Wait for the analysis to finish'));
      await tester.pump();
      expect(find.text('Analyzing recording…'), findsOneWidget,
          reason: 'waiting shows the live stage, not a spinner '
              'alone');
      expect(find.text('Wait for the analysis to finish'),
          findsNothing);
      expect(find.text('Analyse in the background'), findsOneWidget,
          reason: 'the background exit stays reachable while '
              'waiting');
      await release();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('attack completion page: both choices offered',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final release = await blockQueue([880052]);
      await tester.pumpWidget(wrap(SavedPage(
          record: _record(880052), pendingStamp: 880052)));
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Wait for the analysis to finish'),
          findsOneWidget);
      expect(find.text('Analyse in the background'), findsOneWidget);
      expect(find.textContaining('s left'), findsWidgets);
      await release();
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'detail countdown past the estimate reads "Still '
        'analysing…", never 0:00; a fresh one counts down',
        (tester) async {
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final release = await blockQueue([880061, 880062]);
      final stale = _record(880061,
          videoPath: '${docsDir.path}/media/proto/880061.mp4',
          age: const Duration(seconds: 130));
      await tester.pumpWidget(
          wrap(AttackDetail(attack: attackFromStored(stale))));
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Still analysing…'), findsWidgets,
          reason: 'the queued job started 130 s ago by the '
              'landing anchor: past the estimate, the line '
              'switches instead of freezing at zero');
      expect(find.textContaining('s left'), findsNothing);
      expect(find.textContaining('0:00'), findsNothing);
      await tester.pumpWidget(const SizedBox());

      final fresh = _record(880062,
          videoPath: '${docsDir.path}/media/proto/880062.mp4',
          age: const Duration(seconds: 10));
      await tester.pumpWidget(
          wrap(AttackDetail(attack: attackFromStored(fresh))));
      for (var i = 0; i < 16; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('s left'), findsWidgets,
          reason: 'landed 10 s ago: about 110 s left');
      expect(find.text('Still analysing…'), findsNothing);
      await release();
      await tester.pumpWidget(const SizedBox());
    });
  });
}
