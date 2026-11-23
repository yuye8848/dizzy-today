// Build27 item 1 tests: slow motion / frame stepping / waveform
// tap seek, and the invariant that makes them safe - the head-pose
// frame is a PURE function of the video position, so a position
// reached at 0.25x, reached by stepping, or reached by a waveform
// tap renders the identical pose.

import 'dart:math' as math;

import 'package:dizzy_today/head_pose.dart';
import 'package:dizzy_today/replay.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('frameStepMsForFps', () {
    test('one step is one analysis frame', () {
      expect(frameStepMsForFps(20), 50);
      expect(frameStepMsForFps(25), 40);
      expect(frameStepMsForFps(30), 33);
      expect(frameStepMsForFps(10), 100);
    });
    test('degenerate rates fall back to the 20 fps grid', () {
      expect(frameStepMsForFps(0), 50);
      expect(frameStepMsForFps(-12), 50);
      expect(frameStepMsForFps(double.nan), 50);
      expect(frameStepMsForFps(double.infinity), 50);
    });
    test('absurd rates still move at least 1 ms', () {
      expect(frameStepMsForFps(5000), 1);
    });
  });

  group('fractionToMs', () {
    test('maps the tap fraction onto the duration', () {
      expect(fractionToMs(0, 30000), 0);
      expect(fractionToMs(0.5, 30000), 15000);
      expect(fractionToMs(1, 30000), 30000);
      expect(fractionToMs(0.25, 30000), 7500);
    });
    test('clamps out-of-range taps and empty durations', () {
      expect(fractionToMs(1.4, 30000), 30000);
      expect(fractionToMs(-0.2, 30000), 0);
      expect(fractionToMs(0.5, 0), 0);
      expect(fractionToMs(0.5, -100), 0);
    });
  });

  group('ReplayLink', () {
    test('a tap before the player publishes a duration is a no-op',
        () {
      final link = ReplayLink();
      link.seekToFraction(0.5);
      expect(link.seekRequestMs.value, isNull);
      link.dispose();
    });
    test('taps convert through the published duration', () {
      final link = ReplayLink()..durationMs = 30000;
      link.seekToFraction(0.25);
      expect(link.seekRequestMs.value, 7500);
      link.seekToFraction(2.0);
      expect(link.seekRequestMs.value, 30000);
      link.dispose();
    });
  });

  group('position -> head pose mapping is transport-independent', () {
    // A 3 s track: still, yaw left 90 deg during 1-2 s, still.
    final gyro = <ImuSample>[
      for (var t = 0; t <= 3000; t += 20)
        ImuSample(t, 0, (t >= 1000 && t < 2000) ? math.pi / 2 : 0.0, 0),
    ];
    final track = reconstructHeadPose(gyro: gyro);

    test('track is available on the 50 ms pose grid', () {
      expect(track.available, isTrue);
      expect(track.frames.first.tMs, 0);
      expect(track.frames.last.tMs, greaterThanOrEqualTo(2950));
    });

    test('same position, same pose - at 1x, at 0.25x, and by steps',
        () {
      // Positions visited playing at 1x (50 ms video steps).
      final at1x = [for (var p = 0; p <= 3000; p += 50) p];
      // Positions visited playing at 0.25x: the wall clock runs
      // 4x slower, but the video positions visited are the same
      // set - that is the whole point of position-based sync.
      final atQuarter = [for (var w = 0; w * 0.25 <= 3000; w += 200) (w * 0.25).round()];
      expect(atQuarter, at1x);
      // Positions visited by frame stepping from the start at the
      // record's 20 fps analysis rate.
      final step = frameStepMsForFps(20);
      final bySteps = [for (var p = 0; p <= 3000; p += step) p];
      expect(bySteps, at1x);
      for (final positions in [at1x, atQuarter, bySteps]) {
        final poses = [
          for (final p in positions) track.frameAt(p)!.yawDeg
        ];
        expect(poses, [
          for (final p in at1x) track.frameAt(p)!.yawDeg
        ]);
      }
      // And the poses actually move: still -> turned -> still.
      expect(track.frameAt(500)!.yawDeg.abs(), lessThan(2));
      expect(track.frameAt(2500)!.yawDeg, closeTo(90, 3));
    });

    test('a waveform tap lands on the same pose as playing there',
        () {
      final tapMs = fractionToMs(0.5, 3000);
      expect(tapMs, 1500);
      final viaTap = track.frameAt(tapMs)!;
      final viaPlay = track.frameAt(1500)!;
      expect(viaTap.tMs, viaPlay.tMs);
      expect(viaTap.yawDeg, viaPlay.yawDeg);
      // Mid-turn at 1.5 s: about half the 90 deg rotation.
      expect(viaTap.yawDeg, closeTo(45, 6));
    });

    test('stepping advances the pose frame one grid step at a time',
        () {
      final step = frameStepMsForFps(20);
      var pos = 1000;
      final seen = <int>[];
      for (var i = 0; i < 4; i++) {
        pos += step;
        seen.add(track.frameAt(pos)!.tMs);
      }
      expect(seen, [1050, 1100, 1150, 1200]);
      // Stepping backwards retraces the same frames.
      pos -= step;
      expect(track.frameAt(pos)!.tMs, 1150);
    });

    test('positions clamp to the track ends', () {
      expect(track.frameAt(-500)!.tMs, track.frames.first.tMs);
      expect(track.frameAt(999999)!.tMs, track.frames.last.tMs);
    });
  });
}
