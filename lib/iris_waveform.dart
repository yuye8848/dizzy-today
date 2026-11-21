// Iris trajectory -> nystagmus waveform pipeline (roadmap step 6 spike).
//
// Pure Dart, no Flutter dependencies: the same code runs in the app and in
// tests. Input is a per-frame landmark series as produced by the MediaPipe
// Face Landmarker (478 landmarks; iris centres at indices 468 / 473,
// eye corners at 33/133 (left) and 362/263 (right) in image coordinates).
//
// Method (see en/iris_module_technical_plan_2026-11-10.md):
//   1. Per eye, express the iris centre in an eye-corner reference frame
//      (origin = canthus midpoint, unit = inter-canthus distance), which
//      cancels head translation and most head rotation.
//   2. Average both eyes when they agree; flag frames where they disagree
//      or landmarks are missing (blink / tracking loss) as invalid.
//   3. Interpolate invalid gaps <= 150 ms; longer gaps split the series.
//   4. Velocity by smoothed central differences.
//   5. Fast phases = short velocity excursions well above the robust
//      baseline; beats are counted from them; the fast-phase direction is
//      the majority sign; slow-phase velocity = median velocity outside
//      fast-phase windows.
//   6. Tri-state output: suspected nystagmus / not seen / insufficient
//      quality. Wording in the product never goes beyond this.
//
// Tolerances are NOT frozen here; they are set on the spike start day
// before results are seen (roadmap step 12 discipline).

import 'dart:math' as math;

class Pt {
  final double x, y;
  const Pt(this.x, this.y);
}

/// One video frame's landmarks of interest, in normalised image coords.
class FrameLandmarks {
  final int tMs;
  final Pt? irisL, irisR; // MediaPipe 468 / 473
  final Pt? canthusLi, canthusLo, canthusRi, canthusRo;
  final double confidence; // 0..1, tracker-reported or heuristic
  const FrameLandmarks({
    required this.tMs,
    this.irisL,
    this.irisR,
    this.canthusLi,
    this.canthusLo,
    this.canthusRi,
    this.canthusRo,
    this.confidence = 1.0,
  });
}

class WaveformSample {
  final int tMs;
  final double posH; // normalised horizontal displacement (eye-width units)
  final double posV;
  final double velH; // units / second
  final bool valid;
  const WaveformSample(this.tMs, this.posH, this.posV, this.velH, this.valid);
}

enum TriState { suspectedNystagmus, notSeen, insufficientQuality }

/// True when two frames carry bit-identical landmark geometry.
/// Audit round 2026-11-21: MediaMetadataRetriever with
/// OPTION_CLOSEST returns the SAME source frame for several plan
/// timestamps whenever the source frame rate is below the sampling
/// rate (measured: 120/299 consecutive duplicate pairs in the
/// step-12 bad_lowfps series, a 12 fps source sampled at 20 fps).
/// A duplicate carries no new information, but as a "sample" it
/// deflates the noise estimate (zero diffs) and inflates the
/// achieved frame rate. The mesh is deterministic on identical
/// input, so bit-identical geometry across all eight points is a
/// reliable duplicate signature; genuinely different images do not
/// produce it.
bool framesIdentical(FrameLandmarks a, FrameLandmarks b) {
  bool ptEq(Pt? x, Pt? y) =>
      (x == null && y == null) ||
      (x != null && y != null && x.x == y.x && x.y == y.y);
  return ptEq(a.irisL, b.irisL) &&
      ptEq(a.irisR, b.irisR) &&
      ptEq(a.canthusLi, b.canthusLi) &&
      ptEq(a.canthusLo, b.canthusLo) &&
      ptEq(a.canthusRi, b.canthusRi) &&
      ptEq(a.canthusRo, b.canthusRo);
}

class WaveformResult {
  final List<WaveformSample> samples;
  final TriState triState;
  final int beatCount;
  final String? fastPhaseDirection; // 'left' | 'right' | 'up' | 'down'
  final double? slowPhaseVelocity; // eye-width units / s (display only)
  final double validFraction;
  final List<(int, int)> suspectedSegmentsMs;
  const WaveformResult({
    required this.samples,
    required this.triState,
    required this.beatCount,
    required this.fastPhaseDirection,
    required this.slowPhaseVelocity,
    required this.validFraction,
    required this.suspectedSegmentsMs,
  });
}

double? _eyeDisp(Pt? iris, Pt? inner, Pt? outer, bool horizontal) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  final cx = (inner.x + outer.x) / 2;
  final cy = (inner.y + outer.y) / 2;
  return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
}

WaveformResult analyzeIrisSeries(List<FrameLandmarks> frames) {
  if (frames.length < 10) {
    return const WaveformResult(
      samples: [],
      triState: TriState.insufficientQuality,
      beatCount: 0,
      fastPhaseDirection: null,
      slowPhaseVelocity: null,
      validFraction: 0,
      suspectedSegmentsMs: [],
    );
  }
  final n = frames.length;
  final posH = List<double?>.filled(n, null);
  final posV = List<double?>.filled(n, null);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    final lh = _eyeDisp(f.irisL, f.canthusLi, f.canthusLo, true);
    final rh = _eyeDisp(f.irisR, f.canthusRi, f.canthusRo, true);
    final lv = _eyeDisp(f.irisL, f.canthusLi, f.canthusLo, false);
    final rv = _eyeDisp(f.irisR, f.canthusRi, f.canthusRo, false);
    if (lh != null && rh != null) {
      // Cross-eye consistency check: disagreeing eyes = unreliable frame.
      if ((lh - rh).abs() > 0.25) continue;
      posH[i] = (lh + rh) / 2;
    } else {
      posH[i] = lh ?? rh;
    }
    if (lv != null && rv != null) {
      if ((lv - rv).abs() > 0.25) {
        posV[i] = null;
      } else {
        posV[i] = (lv + rv) / 2;
      }
    } else {
      posV[i] = lv ?? rv;
    }
    if (posH[i] == null) posV[i] = null;
  }
  final validCount = posH.where((p) => p != null).length;
  final validFraction = validCount / n;

  // Interpolate gaps <= 150 ms in posH/posV.
  void interp(List<double?> a) {
    int i = 0;
    while (i < n) {
      if (a[i] != null) {
        i++;
        continue;
      }
      int j = i;
      while (j < n && a[j] == null) j++;
      if (i > 0 && j < n) {
        final gapMs = frames[j].tMs - frames[i - 1].tMs;
        if (gapMs <= 150) {
          for (int k = i; k < j; k++) {
            final t = (frames[k].tMs - frames[i - 1].tMs) / gapMs;
            a[k] = a[i - 1]! + (a[j]! - a[i - 1]!) * t;
          }
        }
      }
      i = j;
    }
  }

  interp(posH);
  interp(posV);

  // Velocity (central difference over neighbours that both have position).
  final vel = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final a = i > 0 ? i - 1 : i;
    final b = i < n - 1 ? i + 1 : i;
    if (posH[a] != null && posH[b] != null && frames[b].tMs > frames[a].tMs) {
      vel[i] = (posH[b]! - posH[a]!) /
          ((frames[b].tMs - frames[a].tMs) / 1000.0);
    }
  }
  // Light smoothing (3-tap) to tame single-frame jitter.
  final velS = List<double>.from(vel);
  for (int i = 1; i < n - 1; i++) {
    velS[i] = (vel[i - 1] + 2 * vel[i] + vel[i + 1]) / 4;
  }

  final samples = <WaveformSample>[
    for (int i = 0; i < n; i++)
      WaveformSample(frames[i].tMs, posH[i] ?? 0, posV[i] ?? 0, velS[i],
          posH[i] != null)
  ];

  if (validFraction < 0.6) {
    return WaveformResult(
      samples: samples,
      triState: TriState.insufficientQuality,
      beatCount: 0,
      fastPhaseDirection: null,
      slowPhaseVelocity: null,
      validFraction: validFraction,
      suspectedSegmentsMs: const [],
    );
  }

  // Fast-phase detection on the POSITION signal (v2, after the velocity-
  // threshold v1 undercounted on synthetic ground truth: 15/20 beats at
  // 2 Hz and a miss at 3.5 Hz — frame jitter inflates the velocity noise
  // floor until the threshold eats real beats). A fast phase is a rapid
  // position step: |p[i+1] - p[i-1]| over ~2 frames exceeding a step
  // floor, on a lightly median-filtered position series.
  final pF = List<double?>.from(posH);
  for (int i = 1; i < n - 1; i++) {
    final a = posH[i - 1], b = posH[i], c = posH[i + 1];
    if (a != null && b != null && c != null) {
      final sorted = [a, b, c]..sort();
      pF[i] = sorted[1];
    }
  }
  const stepFloor = 0.10; // eye-width units over 2 frames
  final stepAt = <int, double>{};
  for (int i = 1; i < n - 1; i++) {
    if (pF[i - 1] != null && pF[i + 1] != null) {
      final st = pF[i + 1]! - pF[i - 1]!;
      if (st.abs() > stepFloor) stepAt[i] = st;
    }
  }
  // Group steps closer than 3 frames into one beat (peak |step| wins).
  final beatIdx = <int>[];
  final beatSign = <int, int>{};
  final keys = stepAt.keys.toList()..sort();
  int g = 0;
  while (g < keys.length) {
    int peak = keys[g];
    int h = g;
    while (h + 1 < keys.length && keys[h + 1] - keys[h] <= 3) {
      h++;
      if (stepAt[keys[h]]!.abs() > stepAt[peak]!.abs()) peak = keys[h];
    }
    beatIdx.add(peak);
    beatSign[peak] = stepAt[peak]! > 0 ? 1 : -1;
    g = h + 1;
  }
  int pos = 0, neg = 0;
  for (final idx in beatIdx) {
    if (beatSign[idx]! > 0) {
      pos++;
    } else {
      neg++;
    }
  }
  final beats = math.max(pos, neg);
  final consistent =
      beatIdx.isEmpty ? 0.0 : math.max(pos, neg) / beatIdx.length;
  final fastSign = pos >= neg ? 1 : -1;
  // Slow-phase velocity: median signed velocity outside beat windows;
  // for a true sawtooth it must oppose the fast-phase direction.
  final beatSet = <int>{};
  for (final idx in beatIdx) {
    for (int k = idx - 2; k <= idx + 2; k++) {
      if (k >= 0 && k < n) beatSet.add(k);
    }
  }
  final slowV = <double>[
    for (int k = 0; k < n; k++)
      if (posH[k] != null && !beatSet.contains(k)) velS[k]
  ]..sort();
  final spv = slowV.isEmpty ? null : slowV[slowV.length ~/ 2];
  final slowOpposes =
      spv != null && (spv == 0 || (spv.sign == -fastSign && spv.abs() > 0.05));

  final suspected =
      beats >= 3 && consistent >= 0.7 && slowOpposes;
  final majorityIdx = [
    for (final idx in beatIdx)
      if (beatSign[idx] == fastSign) idx
  ];
  final segments = <(int, int)>[];
  if (suspected && majorityIdx.length >= 2) {
    segments.add((frames[majorityIdx.first].tMs, frames[majorityIdx.last].tMs));
  }
  return WaveformResult(
    samples: samples,
    triState: suspected ? TriState.suspectedNystagmus : TriState.notSeen,
    beatCount: suspected ? beats : beatIdx.length,
    fastPhaseDirection: !suspected ? null : (fastSign > 0 ? 'right' : 'left'),
    slowPhaseVelocity: suspected ? spv : null,
    validFraction: validFraction,
    suspectedSegmentsMs: segments,
  );
}
