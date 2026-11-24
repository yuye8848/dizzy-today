// Gravity-anchor pitch precision regeneration (2026-11-24).
//
// Why this file exists: the build19 delivery reported the gravity
// anchor reading "30.005 deg against a 30 deg truth", but the
// on-disk battery (test/head_pose_test.dart) only asserts
// closeTo(30, 5) - a +/-5 deg tolerance cannot support a
// three-decimal figure, and the precise value had no on-disk
// source (provenance table, missing-source list item 4). This
// test feeds the IDENTICAL synthetic inputs as the existing
// gravity-anchor tests (same tilt accel series, same LCG noise
// stream, seed 7, same 20 ms grid, same 6 s span) through the
// same reconstructHeadPose path and PRINTS the pitch readouts,
// so the precise value is regenerated from source, not recalled.
//
// Variants:
//   A: the existing 'static tilt' input (noisy gyro, seed 7).
//      Its last-frame pitch is the direct counterpart of the
//      build19 claim.
//   B: noise-free gyro (all zeros), same accel - isolates the
//      anchor path itself (basis from the first accel second).
//   C: the existing 'converges' input (first accel second
//      unusable, |a| = 20) - the complementary filter alone
//      must find the tilt; last-frame pitch printed.
// Assertions stay at the existing battery's +/-5 deg sanity
// level; the printed values are the deliverable, and no printed
// value is asserted equal to any previously reported figure.
import 'dart:math' as math;

import 'package:dizzy_today/head_pose.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic pseudo-noise (LCG) - copied verbatim from
/// test/head_pose_test.dart so the noise stream is identical.
class _Noise {
  int _s;
  _Noise(this._s);
  double next() {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return _s / 0x7fffffff * 2 - 1; // [-1, 1)
  }
}

List<ImuSample> _series(
  int durMs,
  (double, double, double) Function(int tMs) rate, {
  int stepMs = 20,
}) =>
    [
      for (var t = 0; t <= durMs; t += stepMs)
        ImuSample(t, rate(t).$1, rate(t).$2, rate(t).$3)
    ];

String _f(double v) => v.toStringAsFixed(6);

void main() {
  // Identical construction to the gravity-anchor group in
  // test/head_pose_test.dart: constant tilt accel (device held
  // at pitch-back 30 deg), one shared _Noise(7) stream feeding
  // the gyro series axis by axis, sample by sample.
  final tiltAccel = _series(6000, (t) => (
        0.0,
        9.81 * math.cos(30 * math.pi / 180),
        -9.81 * math.sin(30 * math.pi / 180),
      ));
  final noise = _Noise(7);
  final gyroNoise = _series(
      6000, (t) => (noise.next() * 0.01, noise.next() * 0.01, noise.next() * 0.01));

  test('A: static tilt, noisy gyro (existing test input) - print pitch', () {
    final track = reconstructHeadPose(gyro: gyroNoise, accel: tiltAccel);
    expect(track.hasAccel, isTrue);
    final first = track.frames.first;
    final last = track.frames.last;
    print('POSE_ANCHOR_A first_t=${first.tMs} first_pitch_deg=${_f(first.pitchDeg)}');
    for (final t in [1000, 2000, 3000, 4500]) {
      final fr = track.frameAt(t);
      if (fr != null) {
        print('POSE_ANCHOR_A t=${fr.tMs} pitch_deg=${_f(fr.pitchDeg)}');
      }
    }
    print('POSE_ANCHOR_A last_t=${last.tMs} last_pitch_deg=${_f(last.pitchDeg)} '
        'last_yaw_deg=${_f(last.yawDeg)} last_roll_deg=${_f(last.rollDeg)}');
    expect(last.pitchDeg, closeTo(30, 5));
    expect(last.pitchDeg.isFinite, isTrue);
  });

  test('B: static tilt, noise-free gyro - print pitch', () {
    final gyroZero = _series(6000, (t) => (0.0, 0.0, 0.0));
    final track = reconstructHeadPose(gyro: gyroZero, accel: tiltAccel);
    expect(track.hasAccel, isTrue);
    final first = track.frames.first;
    final last = track.frames.last;
    print('POSE_ANCHOR_B first_t=${first.tMs} first_pitch_deg=${_f(first.pitchDeg)}');
    print('POSE_ANCHOR_B last_t=${last.tMs} last_pitch_deg=${_f(last.pitchDeg)} '
        'last_yaw_deg=${_f(last.yawDeg)} last_roll_deg=${_f(last.rollDeg)}');
    expect(last.pitchDeg, closeTo(30, 5));
    expect(last.pitchDeg.isFinite, isTrue);
  });

  test('C: unusable first accel second (existing converge input) - print pitch',
      () {
    final accel = _series(6000, (t) => t < 1000
        ? (0.0, 20.0, 0.0)
        : (
            0.0,
            9.81 * math.cos(30 * math.pi / 180),
            -9.81 * math.sin(30 * math.pi / 180),
          ));
    final track = reconstructHeadPose(gyro: gyroNoise, accel: accel);
    expect(track.hasAccel, isTrue);
    final first = track.frames.first;
    final last = track.frames.last;
    print('POSE_ANCHOR_C first_t=${first.tMs} first_pitch_deg=${_f(first.pitchDeg)}');
    print('POSE_ANCHOR_C last_t=${last.tMs} last_pitch_deg=${_f(last.pitchDeg)} '
        'last_yaw_deg=${_f(last.yawDeg)} last_roll_deg=${_f(last.rollDeg)}');
    expect(first.pitchDeg.abs(), lessThan(5));
    expect(last.pitchDeg, closeTo(30, 5));
    expect(last.pitchDeg.isFinite, isTrue);
  });
}
