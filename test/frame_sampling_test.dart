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

    test('long video is capped at maxFrames and respaced evenly', () {
      final p = planSamples(durationMs: 90000);
      expect(p.timesMs.length, 600);
      // The cap drops the achieved rate - and the plan SAYS so.
      expect(p.effectiveFps, closeTo(600 / 90.0, 1e-9));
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
}
