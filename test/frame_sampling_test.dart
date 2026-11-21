// Route A sampling plan: the timestamps pulled from a recorded mp4
// must be deterministic, inside the video, and capped - with the
// achieved rate reported (never a silent downgrade).
import 'package:dizzy_today/frame_sampling.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('planSamples', () {
    test('30 s at 20 fps gives 600 samples at 50 ms spacing', () {
      final p = planSamples(durationMs: 30000);
      expect(p.timesMs.length, 600);
      expect(p.timesMs.first, 0);
      expect(p.timesMs[1] - p.timesMs[0], 50);
      expect(p.timesMs.last, lessThan(30000));
      expect(p.effectiveFps, closeTo(20.0, 1e-9));
    });

    test('10 s at 20 fps gives 200 samples', () {
      final p = planSamples(durationMs: 10000);
      expect(p.timesMs.length, 200);
      expect(p.effectiveFps, closeTo(20.0, 1e-9));
    });

    test('60 s at 20 fps holds the full rate under the 1200 cap', () {
      // Build18 (audit proposal 1): the old 600 cap respaced a 60 s
      // recording to 10 fps, structurally below the gate's fps line.
      final p = planSamples(durationMs: 60000);
      expect(p.timesMs.length, 1200);
      expect(p.effectiveFps, closeTo(20.0, 1e-9));
      expect(p.timesMs.last, lessThan(60000));
    });

    test('long video is capped at maxFrames and respaced evenly', () {
      final p = planSamples(durationMs: 90000);
      expect(p.timesMs.length, 1200);
      // The cap drops the achieved rate - and the plan SAYS so.
      expect(p.effectiveFps, closeTo(1200 / 90.0, 1e-9));
      expect(p.timesMs.last, lessThan(90000));
      // Even spacing.
      final steps = [
        for (var i = 1; i < p.timesMs.length; i++)
          p.timesMs[i] - p.timesMs[i - 1]
      ];
      expect(steps.toSet().length, lessThanOrEqualTo(2)); // rounding only
    });

    test('timestamps are strictly increasing and inside the video', () {
      final p = planSamples(durationMs: 23456, targetFps: 15, maxFrames: 100);
      for (var i = 0; i < p.timesMs.length; i++) {
        expect(p.timesMs[i], inInclusiveRange(0, 23455));
        if (i > 0) expect(p.timesMs[i], greaterThan(p.timesMs[i - 1]));
      }
      expect(p.timesMs.length, 100);
    });

    test('degenerate inputs give an empty plan, not a crash', () {
      expect(planSamples(durationMs: 0).timesMs, isEmpty);
      expect(planSamples(durationMs: -5).timesMs, isEmpty);
      expect(planSamples(durationMs: 0).effectiveFps, 0);
    });

    test('sub-second clip still yields its first frame', () {
      final p = planSamples(durationMs: 300);
      expect(p.timesMs, isNotEmpty);
      expect(p.timesMs.first, 0);
      expect(p.timesMs.last, lessThan(300));
    });
  });

  group('chunkTimes (build17 chunked extraction)', () {
    test('600 timestamps at chunk 30 give 20 full chunks', () {
      final times = planSamples(durationMs: 30000).timesMs;
      final chunks = chunkTimes(times, 30);
      expect(chunks.length, 20);
      expect(chunks.every((c) => c.length == 30), isTrue);
      // Order and coverage are exact: concatenating the chunks
      // reproduces the plan, so progress done/total accounting and
      // the native startIndex naming line up chunk by chunk.
      expect(chunks.expand((c) => c).toList(), times);
    });

    test('remainder chunk is short, never padded', () {
      final chunks = chunkTimes([0, 50, 100, 150, 200], 2);
      expect(chunks.map((c) => c.length).toList(), [2, 2, 1]);
      expect(chunks.last, [200]);
    });

    test('empty plan chunks to nothing; bad chunk size throws', () {
      expect(chunkTimes(const [], 30), isEmpty);
      expect(() => chunkTimes([0], 0), throwsArgumentError);
    });
  });

  group('AnalysisClock (build17 180 s budget)', () {
    test('not exceeded inside the budget, exceeded past it', () {
      var now = 100000;
      final clock = AnalysisClock(limitMs: 180000, nowMs: () => now);
      expect(clock.exceeded, isFalse);
      now += 179999;
      expect(clock.exceeded, isFalse);
      expect(clock.remainingMs, 1);
      now += 1;
      expect(clock.exceeded, isTrue);
      expect(clock.elapsedMs, 180000);
    });

    test('timeout error names stage and progress', () {
      final clock = AnalysisClock(limitMs: 180000, nowMs: () => 0);
      expect(
        clock.timeoutError(stage: 'extract', done: 120, total: 600),
        'timeout: stage=extract done=120 total=600 limit_ms=180000',
      );
    });

    test('chunk loop aborts at the deadline between chunks', () {
      // Simulates the video_frames_real loop structure with a fake
      // clock: each chunk costs 60 s of budget, so a 180 s budget
      // must stop the loop after 3 chunks with a timeout value -
      // the behaviour build16 lacked entirely.
      var now = 0;
      final clock = AnalysisClock(limitMs: 180000, nowMs: () => now);
      final times = planSamples(durationMs: 30000).timesMs; // 600
      final chunks = chunkTimes(times, 30);
      var done = 0;
      String? error;
      for (final c in chunks) {
        if (clock.exceeded) {
          error = clock.timeoutError(
              stage: 'extract', done: done, total: times.length);
          break;
        }
        now += 60000; // one chunk of native work
        done += c.length;
      }
      expect(done, 90);
      expect(error, 'timeout: stage=extract done=90 total=600 limit_ms=180000');
    });
  });

  group('estimateAnalysisRemainingMs (build17 ETA)', () {
    test('null too early, too little done, or complete', () {
      expect(
          estimateAnalysisRemainingMs(
              elapsedMs: 2000, doneUnits: 100, totalUnits: 1200),
          isNull);
      expect(
          estimateAnalysisRemainingMs(
              elapsedMs: 30000, doneUnits: 60, totalUnits: 1200),
          isNull); // 5% done
      expect(
          estimateAnalysisRemainingMs(
              elapsedMs: 30000, doneUnits: 1200, totalUnits: 1200),
          isNull);
      expect(
          estimateAnalysisRemainingMs(
              elapsedMs: 30000, doneUnits: 0, totalUnits: 1200),
          isNull);
    });

    test('proportional estimate once a real share is done', () {
      // 30 s elapsed for the first half -> about 30 s more.
      expect(
          estimateAnalysisRemainingMs(
              elapsedMs: 30000, doneUnits: 600, totalUnits: 1200),
          30000);
      // 10 s for a quarter -> about 30 s more.
      expect(
          estimateAnalysisRemainingMs(
              elapsedMs: 10000, doneUnits: 300, totalUnits: 1200),
          30000);
    });
  });
}
