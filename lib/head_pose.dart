// Head-pose reconstruction from a recording's IMU sidecar (build19,
// 2026-11-22). Pure Dart (dart:math only) so the math is unit-testable
// without Flutter or plugins.
//
// HONESTY CONTRACT - what this module can and cannot claim:
// The sidecar carries a gyroscope series (angular velocity, rad/s)
// and, from build19 recordings on, an accelerometer series (m/s^2,
// gravity included). There is NO magnetometer and NO absolute
// attitude reference, so the reconstructed pose is never an absolute
// body position:
//   - gyro only (every pre-build19 record): orientation integrated
//     from the start pose - all three angles are RELATIVE TO THE
//     STARTING POSITION. A still-segment bias estimate is subtracted
//     first to keep drift down, but slow drift is not eliminated.
//   - gyro + accel (build19 and later): pitch and roll are anchored
//     to gravity by a complementary (Mahony P) correction, so they
//     are relative to gravity; yaw has no external anchor and stays
//     relative to the start.
// The UI labels carry exactly this distinction (see the headPoseBasis*
// strings). Nothing here produces a positional diagnosis.
//
// Frames and conventions:
//   Device frame = Android sensor frame (x right of screen, y up
//   along screen, z out of screen toward the viewer). The head proxy
//   faces the screen, so in device coords the head's facing direction
//   is (0,0,-1) and its up is (0,1,0).
//   World frame = device frame at t0, re-based when accel exists so
//   world +y is the measured gravity-up at t0.
//   Euler readout (degrees): yaw about world up (+ = turned left,
//   from the facing geometry: rotating the facing vector toward the
//   head's own left), pitch from the facing vector's elevation
//   (+ = face up = pitched back, - = pitched forward), roll of the
//   head-up vector around the facing axis (+ = tilted right,
//   - = tilted left). The unit tests pin these signs against
//   synthetic single-axis rotations.

import 'dart:math' as math;

/// One IMU sample: timestamp (ms since recording start) + vector.
/// Used for both gyroscope (rad/s) and accelerometer (m/s^2) series.
class ImuSample {
  final int tMs;
  final double x, y, z;
  const ImuSample(this.tMs, this.x, this.y, this.z);

  double get magnitude => math.sqrt(x * x + y * y + z * z);

  factory ImuSample.fromJson(Map<String, dynamic> j) => ImuSample(
        (j['t'] as num).toInt(),
        (j['x'] as num).toDouble(),
        (j['y'] as num).toDouble(),
        (j['z'] as num).toDouble(),
      );

  Map<String, dynamic> toJson() => {'t': tMs, 'x': x, 'y': y, 'z': z};
}

/// Parse a .gyro.json sidecar (already jsonDecoded). Old files carry
/// only 'samples' (gyro); build19 files add 'accel'. A missing or
/// malformed series parses as empty - never invented.
({List<ImuSample> gyro, List<ImuSample> accel}) parseImuSidecar(
    Map<String, dynamic> j) {
  List<ImuSample> series(String key) {
    final raw = j[key];
    if (raw is! List) return const [];
    final out = <ImuSample>[];
    for (final e in raw) {
      if (e is Map<String, dynamic>) {
        try {
          out.add(ImuSample.fromJson(e));
        } catch (_) {
          // Skip a malformed sample rather than failing the record.
        }
      }
    }
    return out;
  }

  return (gyro: series('samples'), accel: series('accel'));
}

/// Minimal quaternion (w, x, y, z), Hamilton convention.
class Quat {
  final double w, x, y, z;
  const Quat(this.w, this.x, this.y, this.z);
  static const identity = Quat(1, 0, 0, 0);

  Quat operator *(Quat o) => Quat(
        w * o.w - x * o.x - y * o.y - z * o.z,
        w * o.x + x * o.w + y * o.z - z * o.y,
        w * o.y - x * o.z + y * o.w + z * o.x,
        w * o.z + x * o.y - y * o.x + z * o.w,
      );

  Quat get conjugate => Quat(w, -x, -y, -z);

  double get norm => math.sqrt(w * w + x * x + y * y + z * z);

  Quat normalized() {
    final n = norm;
    if (n < 1e-12) return identity;
    return Quat(w / n, x / n, y / n, z / n);
  }

  /// Rotation of [angleRad] about the unit axis (ax, ay, az).
  factory Quat.axisAngle(double ax, double ay, double az, double angleRad) {
    final half = angleRad / 2;
    final s = math.sin(half);
    return Quat(math.cos(half), ax * s, ay * s, az * s);
  }

  /// Rotate vector (vx, vy, vz) by this quaternion.
  (double, double, double) rotate(double vx, double vy, double vz) {
    final q = this * Quat(0, vx, vy, vz) * conjugate;
    return (q.x, q.y, q.z);
  }
}

/// Which single component dominates a pose frame (for the text label).
enum PoseDominant { neutral, turnLeft, turnRight, pitchFwd, pitchBack, tiltLeft, tiltRight }

/// One reconstructed pose on the output grid (~20 Hz).
class HeadPoseFrame {
  final int tMs;
  final double yawDeg; // + = turned left (relative to start)
  final double pitchDeg; // + = face up / pitched back, - = pitched forward
  final double rollDeg; // + = tilted right, - = tilted left
  final Quat quat; // device->world orientation at tMs
  const HeadPoseFrame({
    required this.tMs,
    required this.yawDeg,
    required this.pitchDeg,
    required this.rollDeg,
    required this.quat,
  });

  /// Dominant component, with a deadband so a near-start pose reads
  /// as neutral instead of jittering between labels.
  PoseDominant get dominant {
    final ay = yawDeg.abs(), ap = pitchDeg.abs(), ar = rollDeg.abs();
    final m = math.max(ay, math.max(ap, ar));
    if (m < 5) return PoseDominant.neutral;
    if (m == ay) return yawDeg > 0 ? PoseDominant.turnLeft : PoseDominant.turnRight;
    if (m == ap) return pitchDeg > 0 ? PoseDominant.pitchBack : PoseDominant.pitchFwd;
    return rollDeg > 0 ? PoseDominant.tiltRight : PoseDominant.tiltLeft;
  }

  double get dominantDeg {
    switch (dominant) {
      case PoseDominant.turnLeft:
      case PoseDominant.turnRight:
        return yawDeg.abs();
      case PoseDominant.pitchFwd:
      case PoseDominant.pitchBack:
        return pitchDeg.abs();
      case PoseDominant.tiltLeft:
      case PoseDominant.tiltRight:
        return rollDeg.abs();
      case PoseDominant.neutral:
        return 0;
    }
  }
}

/// A reconstructed pose track. [available] false is the failure
/// VALUE: no gyro (or too little of it) means no pose, and the UI
/// shows no replay area at all rather than a fabricated still head.
class HeadPoseTrack {
  final List<HeadPoseFrame> frames;
  final bool hasAccel;
  final double biasX, biasY, biasZ; // estimated gyro bias (rad/s, device frame)
  const HeadPoseTrack({
    required this.frames,
    required this.hasAccel,
    this.biasX = 0,
    this.biasY = 0,
    this.biasZ = 0,
  });

  bool get available => frames.length >= 2;

  static const unavailable =
      HeadPoseTrack(frames: [], hasAccel: false);

  /// Pose at time [tMs]: latest frame at or before t, clamped to the
  /// track ends. Null when unavailable.
  HeadPoseFrame? frameAt(int tMs) {
    if (!available) return null;
    var lo = 0, hi = frames.length - 1;
    if (tMs <= frames.first.tMs) return frames.first;
    if (tMs >= frames.last.tMs) return frames.last;
    while (lo < hi) {
      final mid = (lo + hi + 1) ~/ 2;
      if (frames[mid].tMs <= tMs) {
        lo = mid;
      } else {
        hi = mid - 1;
      }
    }
    return frames[lo];
  }
}

/// Gyro bias from still segments: samples whose angular speed is
/// under [stillThresholdRadS] are treated as the device at rest, so
/// their mean IS the bias. Falls back to zero bias when too few
/// still samples exist (a recording in constant motion) - honest
/// "no correction" rather than a correction invented from motion.
(double, double, double) estimateGyroBias(List<ImuSample> gyro,
    {double stillThresholdRadS = 0.05}) {
  var sx = 0.0, sy = 0.0, sz = 0.0, n = 0;
  for (final g in gyro) {
    if (g.magnitude < stillThresholdRadS) {
      sx += g.x;
      sy += g.y;
      sz += g.z;
      n++;
    }
  }
  final needed = math.max(20, (gyro.length * 0.15).ceil());
  if (n < needed) return (0, 0, 0);
  return (sx / n, sy / n, sz / n);
}

/// Quaternion of the rotation whose matrix rows are r1, r2, r3
/// (R v = (r1·v, r2·v, r3·v)).
Quat _quatFromRows((double, double, double) r1, (double, double, double) r2,
    (double, double, double) r3) {
  final m00 = r1.$1, m01 = r1.$2, m02 = r1.$3;
  final m10 = r2.$1, m11 = r2.$2, m12 = r2.$3;
  final m20 = r3.$1, m21 = r3.$2, m22 = r3.$3;
  final trace = m00 + m11 + m22;
  double w, x, y, z;
  if (trace > 0) {
    final s = math.sqrt(trace + 1.0) * 2;
    w = 0.25 * s;
    x = (m21 - m12) / s;
    y = (m02 - m20) / s;
    z = (m10 - m01) / s;
  } else if (m00 > m11 && m00 > m22) {
    final s = math.sqrt(1.0 + m00 - m11 - m22) * 2;
    w = (m21 - m12) / s;
    x = 0.25 * s;
    y = (m01 + m10) / s;
    z = (m02 + m20) / s;
  } else if (m11 > m22) {
    final s = math.sqrt(1.0 + m11 - m00 - m22) * 2;
    w = (m02 - m20) / s;
    x = (m01 + m10) / s;
    y = 0.25 * s;
    z = (m12 + m21) / s;
  } else {
    final s = math.sqrt(1.0 + m22 - m00 - m11) * 2;
    w = (m10 - m01) / s;
    x = (m02 + m20) / s;
    y = (m12 + m21) / s;
    z = 0.25 * s;
  }
  return Quat(w, x, y, z).normalized();
}

(double, double, double) _cross(
        (double, double, double) a, (double, double, double) b) =>
    (
      a.$2 * b.$3 - a.$3 * b.$2,
      a.$3 * b.$1 - a.$1 * b.$3,
      a.$1 * b.$2 - a.$2 * b.$1
    );

double _dot((double, double, double) a, (double, double, double) b) =>
    a.$1 * b.$1 + a.$2 * b.$2 + a.$3 * b.$3;

(double, double, double) _norm((double, double, double) v) {
  final n = math.sqrt(_dot(v, v));
  if (n < 1e-12) return (0, 0, 0);
  return (v.$1 / n, v.$2 / n, v.$3 / n);
}

/// Reconstruct the pose track from the sidecar series.
///
/// [gyro]: angular velocity samples (rad/s, device frame).
/// [accel]: accelerometer samples (m/s^2, gravity included, device
/// frame); empty for pre-build19 records.
/// Output grid: [targetHz] frames per second.
HeadPoseTrack reconstructHeadPose({
  required List<ImuSample> gyro,
  List<ImuSample> accel = const [],
  int targetHz = 20,
}) {
  final hasAccel = accel.length >= 5;
  if (gyro.length < 10) return HeadPoseTrack.unavailable;
  final g = [...gyro]..sort((a, b) => a.tMs.compareTo(b.tMs));
  final spanMs = g.last.tMs - g.first.tMs;
  if (spanMs < 400) return HeadPoseTrack.unavailable;
  final a = hasAccel ? ([...accel]..sort((x, b) => x.tMs.compareTo(b.tMs))) : const <ImuSample>[];

  final bias = estimateGyroBias(g);

  // --- World basis (columns expressed in device coords). With
  // accel, world +y is the gravity-up measured over the first
  // quasi-static second; without it, world = device frame at t0.
  var bx = (1.0, 0.0, 0.0), by = (0.0, 1.0, 0.0), bz = (0.0, 0.0, 1.0);
  if (hasAccel) {
    var sx = 0.0, sy = 0.0, sz = 0.0, n = 0;
    final t0 = a.first.tMs;
    for (final s in a) {
      if (s.tMs - t0 > 1000) break;
      final m = s.magnitude;
      if (m > 5 && m < 15) {
        sx += s.x;
        sy += s.y;
        sz += s.z;
        n++;
      }
    }
    if (n >= 3) {
      final up = _norm((sx / n, sy / n, sz / n));
      if (up != (0.0, 0.0, 0.0)) {
        final ref = up.$3.abs() < 0.9 ? (0.0, 0.0, 1.0) : (0.0, 1.0, 0.0);
        final d = _dot(ref, up);
        final z = _norm((ref.$1 - up.$1 * d, ref.$2 - up.$2 * d, ref.$3 - up.$3 * d));
        if (z != (0.0, 0.0, 0.0)) {
          by = up;
          bz = z;
          bx = _cross(by, bz);
        }
      }
    }
  }
  // The orientation q maps device coords -> world-basis coords:
  // R(q) = B^T * R(q_raw), so at t0 (q_raw = identity) q starts as
  // the quaternion of B^T (rows bx, by, bz). Gyro samples arrive in
  // the ROTATING device frame, so each step rotates the sample by
  // the CURRENT q into the world basis before integrating - a fixed
  // t0 transform of the samples would be wrong beyond small angles.
  var q = _quatFromRows(bx, by, bz);

  // Accel lookup pointer (raw device-coords samples).
  var aIdx = 0;
  (double, double, double)? accelAt(int tMs) {
    if (!hasAccel) return null;
    while (aIdx < a.length - 1 && a[aIdx + 1].tMs <= tMs) {
      aIdx++;
    }
    final s = a[aIdx];
    return (s.x, s.y, s.z);
  }

  const kp = 2.0; // complementary (Mahony P) gain, 1/s
  final stepMs = math.max(1, (1000 / targetHz).round());
  var nextGrid = g.first.tMs;
  final frames = <HeadPoseFrame>[];

  HeadPoseFrame snapshot(int tMs, Quat qq) {
    // Head facing / up in world coords (device-coords definitions
    // rotated by the orientation).
    final f = qq.rotate(0, 0, -1);
    final h = qq.rotate(0, 1, 0);
    final pitch = math.asin(f.$2.clamp(-1.0, 1.0)) * 180 / math.pi;
    var fh = (f.$1, 0.0, f.$3);
    final fhn = math.sqrt(_dot(fh, fh));
    var yaw = 0.0;
    if (fhn > 1e-6) {
      fh = (fh.$1 / fhn, 0.0, fh.$3 / fhn);
      const f0 = (0.0, 0.0, -1.0);
      yaw = math.atan2(_dot(_cross(f0, fh), (0.0, 1.0, 0.0)), _dot(f0, fh)) *
          180 /
          math.pi;
    }
    final hf = (
      h.$1 - f.$1 * _dot(h, f),
      h.$2 - f.$2 * _dot(h, f),
      h.$3 - f.$3 * _dot(h, f)
    );
    var roll = 0.0;
    final hfn = math.sqrt(_dot(hf, hf));
    if (hfn > 1e-6) {
      final hfnv = (hf.$1 / hfn, hf.$2 / hfn, hf.$3 / hfn);
      const h0 = (0.0, 1.0, 0.0);
      roll = math.atan2(_dot(_cross(h0, hfnv), f), _dot(h0, hfnv)) *
          180 /
          math.pi;
    }
    return HeadPoseFrame(
        tMs: tMs, yawDeg: yaw, pitchDeg: pitch, rollDeg: roll, quat: qq);
  }

  frames.add(snapshot(g.first.tMs, q));
  nextGrid += stepMs;
  for (var i = 1; i < g.length; i++) {
    final dtMs = g[i].tMs - g[i - 1].tMs;
    if (dtMs <= 0 || dtMs > 1000) continue; // gap: hold pose, no invented motion
    final dt = dtMs / 1000.0;
    // Bias lives in the device frame; subtract there, then rotate
    // the corrected rate into the world basis with the current q.
    final wDev = (g[i].x - bias.$1, g[i].y - bias.$2, g[i].z - bias.$3);
    var w = q.rotate(wDev.$1, wDev.$2, wDev.$3);
    if (hasAccel) {
      final am = accelAt(g[i].tMs);
      if (am != null) {
        final m = math.sqrt(_dot(am, am));
        // Correct only when quasi-static (|a| near 1 g): during
        // real acceleration the gravity direction is unknowable
        // from this sensor alone.
        if (m > 6.5 && m < 13.0) {
          final aHat = (am.$1 / m, am.$2 / m, am.$3 / m);
          // Predicted up in device coords = R(q)^T * world up.
          final uPred = q.conjugate.rotate(0, 1, 0);
          final eDev = _cross(aHat, uPred);
          final eW = q.rotate(eDev.$1, eDev.$2, eDev.$3);
          w = (w.$1 + kp * eW.$1, w.$2 + kp * eW.$2, w.$3 + kp * eW.$3);
        }
      }
    }
    final wMag = math.sqrt(_dot(w, w));
    if (wMag > 1e-9) {
      final dq = Quat.axisAngle(w.$1 / wMag, w.$2 / wMag, w.$3 / wMag, wMag * dt);
      q = (dq * q).normalized();
    }
    while (nextGrid <= g[i].tMs) {
      frames.add(snapshot(nextGrid, q));
      nextGrid += stepMs;
    }
  }
  if (frames.last.tMs < g.last.tMs) {
    frames.add(snapshot(g.last.tMs, q));
  }
  if (frames.length < 2) return HeadPoseTrack.unavailable;
  return HeadPoseTrack(
    frames: frames,
    hasAccel: hasAccel,
    biasX: bias.$1,
    biasY: bias.$2,
    biasZ: bias.$3,
  );
}
