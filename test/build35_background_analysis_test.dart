// Build35, item A: background analysis.
//
// Through build34 the record page ran the offline analysis
// inline after stop: the user waited on the page for the whole
// pass. Build35 lands the record as 'pending' at stop and runs
// the analysis on a serial background queue; completion pages
// flip in place when their record's job lands.
//
// These tests pin the contract:
//  * the queue is serial - a second job's body does not start
//    until the first settles, and enqueue() returns immediately
//    with the job still running (the "stop returns before the
//    analysis completes" property at the seam the record page
//    uses);
//  * the production finisher merges its done summary into the
//    record AS IT STANDS ON DISK (a backfill save / remark that
//    landed mid-analysis survives), writes the wave sidecar,
//    and - deletion guard - writes NOTHING for a record whose
//    meta disappeared mid-analysis;
//  * the completion page shows "Saved · Analysing" + the
//    ~2-minute hint while its job runs and flips in place to
//    the verdict when it lands;
//  * a pending record's detail-page re-analysis entry stands
//    down while its job is active and is reachable when no job
//    exists (the app-killed resume path).

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/analysis_queue.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

AnalysisJobSpec _spec(int stamp) => AnalysisJobSpec(
      stamp: stamp,
      mode: 'attack',
      videoPath: null,
      liveFrames: const [],
      liveStats: null,
      captureQc: 'good',
    );

StoredAttack _record(int stamp,
        {Map<String, dynamic>? waveSummary,
        String durationKey = '',
        String remark = ''}) =>
    StoredAttack(
      stamp: stamp,
      startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
      recordedSeconds: 30,
      mode: 'attack',
      recorderKey: 'self',
      qcCode: 'good',
      videoPath: '/nonexistent/$stamp.mp4',
      waveSummary: waveSummary,
      durationKey: durationKey,
      remark: remark,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AnalysisCoordinator serialisation', () {
    test('enqueue returns at once; jobs run one at a time, in order',
        () async {
      final coord = AnalysisCoordinator();
      final started = <int>[];
      final gates = <int, Completer<void>>{1: Completer(), 2: Completer()};
      coord.body = (spec) async {
        started.add(spec.stamp);
        await gates[spec.stamp]!.future;
        return AnalysisOutcome(
            stamp: spec.stamp,
            record: null,
            waveSummary: const {'analysis_state': 'done'},
            analysis: null,
            saved: true);
      };
      final f1 = coord.enqueue(_spec(1));
      final f2 = coord.enqueue(_spec(2));
      // Both enqueues returned while job 1 is still blocked:
      // the stop path is released immediately.
      expect(coord.isActive(1), isTrue);
      expect(coord.isActive(2), isTrue);
      await Future<void>.delayed(Duration.zero);
      expect(started, [1],
          reason: 'job 2 must not start while job 1 is running');
      gates[1]!.complete();
      final o1 = await f1;
      expect(o1.stamp, 1);
      await Future<void>.delayed(Duration.zero);
      expect(started, [1, 2], reason: 'job 2 starts once job 1 settles');
      expect(coord.isActive(1), isFalse);
      expect(coord.lastOutcomeFor(1), isNotNull);
      gates[2]!.complete();
      await f2;
      expect(coord.isActive(2), isFalse);
    });

    test('a crashing job settles as unsaved and never wedges the queue',
        () async {
      final coord = AnalysisCoordinator();
      var calls = 0;
      coord.body = (spec) async {
        calls++;
        if (spec.stamp == 1) throw StateError('boom');
        return AnalysisOutcome(
            stamp: spec.stamp,
            record: null,
            waveSummary: const {'analysis_state': 'done'},
            analysis: null,
            saved: true);
      };
      final o1 = await coord.enqueue(_spec(1));
      expect(o1.saved, isFalse);
      final o2 = await coord.enqueue(_spec(2));
      expect(o2.saved, isTrue);
      expect(calls, 2);
    });
  });

  group('runRecordAnalysisJob (the production finisher)', () {
    late Directory docsDir;
    late Directory mediaDir;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b35_bg');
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

    test(
        'pending -> done: the done summary merges into the record as '
        'it stands on disk (backfill fields + remark survive)', () async {
      const stamp = 777001;
      // The record as the backfill save left it mid-analysis:
      // still 'pending', but carrying the user's fields.
      await saveMeta(_record(stamp,
          waveSummary: const {'analysis_state': 'pending'},
          durationKey: 'dur2',
          remark: 'felt worse lying down'));
      final outcome = await runRecordAnalysisJob(_spec(stamp));
      expect(outcome.saved, isTrue);
      final after = await loadRecordByStamp(stamp);
      expect(after, isNotNull);
      expect(after!.analysisState, 'done');
      expect(after.durationKey, 'dur2',
          reason: 'the finisher must not clobber the backfill save');
      expect(after.remark, 'felt worse lying down');
      expect(outcome.record!.durationKey, 'dur2');
      // The wave sidecar landed next to the meta.
      final wave = File('${mediaDir.path}/$stamp.wave.json');
      expect(await wave.exists(), isTrue);
      final wj = jsonDecode(await wave.readAsString())
          as Map<String, dynamic>;
      expect(wj['mode'], 'attack');
    });

    test('deletion guard: a record deleted mid-analysis is not '
        'resurrected - no meta, no sidecar', () async {
      const stamp = 777002;
      await saveMeta(_record(stamp,
          waveSummary: const {'analysis_state': 'pending'}));
      await deleteRecordFiles(stamp); // the archive delete lands
      final outcome = await runRecordAnalysisJob(_spec(stamp));
      expect(outcome.saved, isFalse);
      expect(outcome.record, isNull);
      expect(await loadRecordByStamp(stamp), isNull,
          reason: 'the finisher must not rewrite a deleted record');
      expect(
          await File('${mediaDir.path}/$stamp.wave.json').exists(), isFalse,
          reason: 'not even the sidecar may be written');
      // The computed summary still travels with the outcome (the
      // record page arms its retry draft from it).
      expect(outcome.waveSummary?['analysis_state'], 'done');
    });
  });

  group('completion page + re-analysis entry', () {
    Widget wrap(Widget child) => MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: child),
        );

    testWidgets(
        'BaselineDonePage shows the analysing state, then flips in '
        'place to the verdict when its job lands', (tester) async {
      final coord = AnalysisCoordinator.instance;
      final gate = Completer<void>();
      final savedBody = coord.body;
      coord.body = (spec) async {
        await gate.future;
        return AnalysisOutcome(
            stamp: spec.stamp,
            record: _record(spec.stamp,
                waveSummary: const {
                  'analysis_state': 'done',
                  'tri_display': 'notSeen',
                }),
            waveSummary: const {
              'analysis_state': 'done',
              'tri_display': 'notSeen',
            },
            analysis: null,
            saved: true);
      };
      const stamp = 777003;
      final job = coord.enqueue(_spec(stamp));
      await tester.pumpWidget(wrap(const BaselineDonePage(
          summary: 'Recorded 30 s', saved: true, pendingStamp: stamp)));
      await tester.pump();
      expect(find.text('Saved · Analysing'), findsOneWidget);
      expect(
          find.text(
              'The report will be ready in about 2 minutes. You can leave this page — progress is shown in the archive.'),
          findsOneWidget);
      gate.complete();
      await job;
      await tester.pump();
      expect(find.text('Saved · Analysing'), findsNothing,
          reason: 'the page flips in place when the analysis lands');
      expect(find.text('No nystagmus seen'), findsOneWidget,
          reason: 'the verdict replaces the analysing state');
      coord.body = savedBody;
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'ReanalyzeSection stands down while the record\'s background '
        'job is active, and is reachable when none is', (tester) async {
      final coord = AnalysisCoordinator.instance;
      final gate = Completer<void>();
      final savedBody = coord.body;
      coord.body = (spec) async {
        await gate.future;
        return AnalysisOutcome(
            stamp: spec.stamp,
            record: null,
            waveSummary: const {'analysis_state': 'done'},
            analysis: null,
            saved: true);
      };
      const stamp = 777004;
      final record = _record(stamp,
          waveSummary: const {'analysis_state': 'pending'});
      // No job: the resume entry is reachable (app-killed case).
      await tester.pumpWidget(wrap(ReanalyzeSection(
          record: record, onDone: (_) {})));
      await tester.pump();
      expect(find.byIcon(Icons.refresh), findsOneWidget);
      // Job active: the entry stands down to the analysing row.
      final job = coord.enqueue(_spec(stamp));
      await tester.pumpWidget(wrap(ReanalyzeSection(
          record: record, onDone: (_) {})));
      await tester.pump();
      expect(find.byIcon(Icons.refresh), findsNothing);
      expect(find.text('Analysing'), findsOneWidget);
      gate.complete();
      await job;
      coord.body = savedBody;
      await tester.pumpWidget(const SizedBox());
    });
  });
}
