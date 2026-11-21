// Head-pose reconstruction tests (build19, 2026-11-22).
//
// Declared tolerances (asserted below, reported with the build):
//   pure single-axis rotations: +/-2 deg on the driven axis,
//     <2 deg leakage on the other two
//   still-with-bias: recovered bias within 0.004 rad/s per axis,
//     final angles < 2 deg after 10 s (uncorrected drift ~15 deg)
//   gravity anchoring (complementary filter): settles within
//     +/-5 deg of the accel-implied tilt
import 'dart:math' as math;

import 'package:dizzy_today/head_pose.dart';
import 'package:flutter_test/flutter_test.dart';

/// Deterministic pseudo-noise (LCG) so the battery is stable on
/// every SDK, unlike dart:math Random(seed) whose algorithm is
/// implementation-defined.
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

void main() {
  group('pure rotations (gyro only)', () {
    test('yaw +90 deg about device y reads as turned left 90', () {
      final gyro = _series(3000, (t) =>
          (t >= 1000 && t < 2000) ? (0.0, math.pi / 2, 0.0) : (0.0, 0.0, 0.0));
      final track = reconstructHeadPose(gyro: gyro);
      expect(track.available, isTrue);
      expect(track.hasAccel, isFalse);
      final f = track.frames.last;
      expect(f.yawDeg, closeTo(90, 2));
      expect(f.pitchDeg.abs(), lessThan(2));
      expect(f.rollDeg.abs(), lessThan(2));
      expect(f.dominant, PoseDominant.turnLeft);
      expect(f.dominantDeg, closeTo(90, 2));
    });

    test('pitch +45 deg about device x reads as pitched back 45', () {
      final gyro = _series(2000, (t) =>
          (t >= 500 && t < 1500) ? (math.pi / 4, 0.0, 0.0) : (0.0, 0.0, 0.0));
      final f = reconstructHeadPose(gyro: gyro).frames.last;
      expect(f.pitchDeg, closeTo(45, 2));
      expect(f.yawDeg.abs(), lessThan(2));
      expect(f.rollDeg.abs(), lessThan(2));
      expect(f.dominant, PoseDominant.pitchBack);
    });

    test('roll +30 deg about device z reads as tilted left 30', () {
      final gyro = _series(2000, (t) =>
          (t >= 500 && t < 1500) ? (0.0, 0.0, math.pi / 6) : (0.0, 0.0, 0.0));
      final f = reconstructHeadPose(gyro: gyro).frames.last;
      expect(f.rollDeg, closeTo(-30, 2));
      expect(f.yawDeg.abs(), lessThan(2));
      expect(f.pitchDeg.abs(), lessThan(2));
      expect(f.dominant, PoseDominant.tiltLeft);
    });
  });

  test('still recording with constant gyro bias: bias recovered, no drift',
      () {
    final noise = _Noise(42);
    const bias = (0.02, -0.015, 0.01);
    final gyro = _series(10000, (t) => (
          bias.$1 + noise.next() * 0.004,
          bias.$2 + noise.next() * 0.004,
          bias.$3 + noise.next() * 0.004,
        ));
    final track = reconstructHeadPose(gyro: gyro);
    expect(track.biasX, closeTo(bias.$1, 0.004));
    expect(track.biasY, closeTo(bias.$2, 0.004));
    expect(track.biasZ, closeTo(bias.$3, 0.004));
    final f = track.frames.last;
    expect(f.yawDeg.abs(), lessThan(2));
    expect(f.pitchDeg.abs(), lessThan(2));
    expect(f.rollDeg.abs(), lessThan(2));
    expect(f.dominant, PoseDominant.neutral);
  });

  group('gravity anchoring (gyro + accel)', () {
    // Device held at a constant pitch-back 30 deg: accel measures
    // gravity-up in device coords, gyro sees only noise.
    final tiltAccel = _series(6000, (t) => (
          0.0,
          9.81 * math.cos(30 * math.pi / 180),
          -9.81 * math.sin(30 * math.pi / 180),
        ));
    final noise = _Noise(7);
    final gyroNoise = _series(
        6000, (t) => (noise.next() * 0.01, noise.next() * 0.01, noise.next() * 0.01));

    test('static tilt reads pitch 30 from the gravity anchor', () {
      final track = reconstructHeadPose(gyro: gyroNoise, accel: tiltAccel);
      expect(track.hasAccel, isTrue);
      final f = track.frames.last;
      expect(f.pitchDeg, closeTo(30, 5));
      expect(f.yawDeg.abs(), lessThan(5));
    });

    test('same gyro without accel stays near zero (anchor does the work)',
        () {
      final f = reconstructHeadPose(gyro: gyroNoise).frames.last;
      expect(f.pitchDeg.abs(), lessThan(5));
    });

    test('filter converges when the first second of accel is unusable',
        () {
      // First second: |a| = 20 m/s^2 (device being moved into
      // place) - outside both the basis window and the correction
      // gate, so the world basis starts as identity and only the
      // complementary correction can find the tilt.
      final accel = _series(6000, (t) => t < 1000
          ? (0.0, 20.0, 0.0)
          : (
              0.0,
              9.81 * math.cos(30 * math.pi / 180),
              -9.81 * math.sin(30 * math.pi / 180),
            ));
      final track = reconstructHeadPose(gyro: gyroNoise, accel: accel);
      expect(track.frames.first.pitchDeg.abs(), lessThan(5));
      expect(track.frames.last.pitchDeg, closeTo(30, 5));
    });
  });

  group('sidecar parsing (old/new dual compatibility)', () {
    test('pre-build19 sidecar (gyro only) parses with empty accel', () {
      final imu = parseImuSidecar({
        'mode': 'attack',
        'samples': [
          {'t': 0, 'x': 0.1, 'y': 0.0, 'z': 0.0},
          {'t': 20, 'x': 0.2, 'y': 0.0, 'z': 0.0},
        ],
      });
      expect(imu.gyro.length, 2);
      expect(imu.gyro[1].x, 0.2);
      expect(imu.accel, isEmpty);
    });

    test('build19 sidecar parses both series; malformed rows skipped', () {
      final imu = parseImuSidecar({
        'mode': 'baseline',
        'samples': [
          {'t': 0, 'x': 0.0, 'y': 0.0, 'z': 0.0},
        ],
        'accel': [
          {'t': 0, 'x': 0.0, 'y': 9.81, 'z': 0.0},
          {'t': 'bad', 'x': 0.0, 'y': 9.81, 'z': 0.0},
          'junk',
        ],
      });
      expect(imu.gyro.length, 1);
      expect(imu.accel.length, 1);
      expect(imu.accel.first.y, 9.81);
    });

    test('missing series parse as empty, never invented', () {
      final imu = parseImuSidecar({'mode': 'attack'});
      expect(imu.gyro, isEmpty);
      expect(imu.accel, isEmpty);
    });
  });

  group('availability is a value, not a fabrication', () {
    test('too few gyro samples -> unavailable, frameAt null', () {
      final track = reconstructHeadPose(
          gyro: _series(100, (t) => (0.0, 0.0, 0.0)));
      expect(track.available, isFalse);
      expect(track.frameAt(0), isNull);
    });

    test('empty gyro -> unavailable', () {
      expect(reconstructHeadPose(gyro: const []).available, isFalse);
    });

    test('frameAt clamps to the track ends', () {
      final gyro = _series(3000, (t) =>
          (t >= 1000 && t < 2000) ? (0.0, math.pi / 2, 0.0) : (0.0, 0.0, 0.0));
      final track = reconstructHeadPose(gyro: gyro);
      expect(track.frameAt(-500), same(track.frames.first));
      expect(track.frameAt(999999), same(track.frames.last));
      final mid = track.frameAt(1500)!;
      expect(mid.tMs, lessThanOrEqualTo(1500));
      expect(mid.yawDeg, closeTo(45, 3));
    });
  });
}
