// Iris waveform pipeline v3 (roadmap step 7; design frozen by the
// full-chain audit of 2026-11-11, full text in the project archive:
// 虹膜识别全流程核查_2026-11-11.md).
//
// Why v3 exists: the v2 step detector's effective detection boundary is
// ~0.12 eye-width units (u) of per-beat travel, while typical clinical
// attacks travel 0.03-0.06 u per beat - it misses most of them (measured:
// 59/320 clinical-grid cells). v3 changes the primary evidence from the
// fast-phase step to the SLOW phase, which lasts hundreds of ms and so
// accumulates signal:
//
//   1. Per-eye displacement in the canthus reference frame (as v2), but
//      the inter-eye consistency gate is SOFT: disagreeing frames are
//      down-weighted (closer eye wins), not discarded; single-eye frames
//      are kept at lower weight (v2 discarded or left them unchecked).
//   2. The recording's own noise floor sigma is estimated from frame
//      differences (robust MAD), and every threshold is expressed as a
//      multiple of it - no global fixed step floor.
//   3. The series is split into segments at gaps > 300 ms; each segment
//      >= 2 s is judged independently, then merged (attack-period
//      blinking must not sink the whole recording).
//   4. A rolling-median detrend (~1.5 s) removes sway/drift before
//      judging, so slow head motion is not read as a slow phase.
//   5. Slow-phase evidence = least-squares slopes over 250 ms windows:
//      consistent sign, magnitude above the window's own slope noise.
//      Fast phases only CONFIRM: a position step against the slow
//      direction, >= max(4 sigma, 0.02 u), within <= 3 frames.
//   6. Horizontal and vertical axes are judged independently and the
//      verdict is reported per axis ("no horizontal nystagmus seen" is
//      not "no nystagmus"). The vertical axis reuses the horizontal
//      canthus width as its unit - a scale caveat for display, not for
//      detection, and flagged as uncalibrated wherever it is printed.
//
// Note on the audit's "5-point iris fit": that averaging lives in the
// landmark ADAPTER (plugin landmarks -> FrameLandmarks), which is the
// pipeline-integration step; this detector consumes fitted centres, the
// same input contract as v2, so the sweep comparison stays apples-to-
// apples.
//
// Frozen acceptance gate (audit, written before these results existed):
// on the clinical sweep grid, at sigma <= 0.03 u and fps >= 20, cells
// with per-beat travel >= 0.05 u must be detected >= 90% of the time,
// all negative controls must stay "not seen", and fast-phase direction
// must be right >= 95% of detections. The regression harness is
// test/iris_sweep_v3_test.dart; it writes sweep_results_v3.csv.

import 'dart:math' as math;

import 'iris_waveform.dart';

/// Optional QA hook: when set, _judgeSegment reports its internals per
/// segment (used by the sweep/debug harnesses; null in production).
void Function(String line)? irisV3Debug;

class AxisVerdict {
  final TriState triState;
  final int beatCount;
  final int beatCountHigh; // looser step threshold: upper bound of the count
  final String? fastPhaseDirection; // axis-local: 'right'|'left' or 'down'|'up'
  final double? slowPhaseVelocity; // u/s, median slow-window slope
  final double noiseSigmaU; // this recording's estimated noise floor
  final double validFraction;
  const AxisVerdict({
    required this.triState,
    required this.beatCount,
    required this.beatCountHigh,
    required this.fastPhaseDirection,
    required this.slowPhaseVelocity,
    required this.noiseSigmaU,
    required this.validFraction,
  });
}

class WaveformResultV3 {
  final AxisVerdict horizontal;
  final AxisVerdict vertical;
  final TriState combined; // suspected if either axis suspects
  const WaveformResultV3({
    required this.horizontal,
    required this.vertical,
    required this.combined,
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

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Robust sigma of a series from successive differences (MAD based).
/// Returns null when there are too few differences to estimate
/// anything: audit round 2026-11-21 removed the old "provisional
/// fallback" of 0.02, which was a fabricated constant that flowed
/// into the detector's thresholds AND into the sidecar's sigma_u_h
/// as if it had been measured (reproduction R1: a 12 fps fixation
/// with true noise 0.06 u reported sigmaU exactly 0.0200,
/// abstained=false). An unmeasurable noise floor is an abstention,
/// never a number.
double? _sigmaFromDiffs(List<double> diffs) {
  if (diffs.length < 3) return null;
  final med = _median(diffs);
  final mad = _median([for (final d in diffs) (d - med).abs()]);
  return (1.4826 * mad) / math.sqrt(2);
}

WaveformResultV3 analyzeIrisSeriesV3(List<FrameLandmarks> frames) {
  AxisVerdict axis(bool horizontal) => _analyzeAxis(frames, horizontal);
  final h = axis(true);
  final v = axis(false);
  final combined = (h.triState == TriState.suspectedNystagmus ||
          v.triState == TriState.suspectedNystagmus)
      ? TriState.suspectedNystagmus
      : (h.triState == TriState.insufficientQuality &&
              v.triState == TriState.insufficientQuality)
          ? TriState.insufficientQuality
          : TriState.notSeen;
  return WaveformResultV3(horizontal: h, vertical: v, combined: combined);
}

AxisVerdict _analyzeAxis(List<FrameLandmarks> frames, bool horizontal) {
  const insufficient = AxisVerdict(
    triState: TriState.insufficientQuality,
    beatCount: 0,
    beatCountHigh: 0,
    fastPhaseDirection: null,
    slowPhaseVelocity: null,
    noiseSigmaU: 0,
    validFraction: 0,
  );
  final n = frames.length;
  if (n < 10) return insufficient;

  // --- 1. Fuse the two eyes into one position series with weights. ---
  final pos = List<double?>.filled(n, null);
  final weight = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    // Duplicate frames (same bitmap returned for several plan
    // timestamps by OPTION_CLOSEST on a low-fps source) carry no
    // new information; counting them deflates sigma and inflates
    // the frame rate. Drop exact copies of the previous frame.
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = _eyeDisp(f.irisL, f.canthusLi, f.canthusLo, horizontal);
    final r = _eyeDisp(f.irisR, f.canthusRi, f.canthusRo, horizontal);
    if (l != null && r != null) {
      if ((l - r).abs() <= 0.25) {
        pos[i] = (l + r) / 2;
        weight[i] = 1.0;
      } else {
        // Soft gate: keep the eye closer to the local trend (previous
        // fused value), at reduced weight, instead of dropping the frame.
        final prev = i > 0 ? pos[i - 1] : null;
        if (prev == null) {
          pos[i] = (l + r) / 2;
          weight[i] = 0.3;
        } else {
          pos[i] = (l - prev).abs() <= (r - prev).abs() ? l : r;
          weight[i] = 0.4;
        }
      }
    } else if (l != null || r != null) {
      pos[i] = l ?? r;
      weight[i] = 0.6; // single-eye frame: usable, no cross-check
    }
  }
  final validIdx = [for (int i = 0; i < n; i++) if (pos[i] != null) i];
  final validFraction = validIdx.length / n;
  if (validFraction < 0.4 || validIdx.length < 20) {
    return AxisVerdict(
      triState: TriState.insufficientQuality,
      beatCount: 0,
      beatCountHigh: 0,
      fastPhaseDirection: null,
      slowPhaseVelocity: null,
      noiseSigmaU: 0,
      validFraction: validFraction,
    );
  }

  // --- 2. Noise floor from frame differences of the fused series. ---
  // The pairing window is RELATIVE to the series' own median frame
  // gap (audit 2026-11-21): the old absolute 80 ms window silently
  // excluded every pair at frame rates below ~12.5 fps, leaving
  // zero diffs and the fabricated fallback sigma. With too few
  // usable pairs the noise floor is UNMEASURABLE and the axis
  // abstains (noiseSigmaU 0, the established abstention shape).
  final gapsMs = <double>[
    for (int k = 1; k < validIdx.length; k++)
      (frames[validIdx[k]].tMs - frames[validIdx[k - 1]].tMs).toDouble()
  ];
  final medianGapMs = gapsMs.isEmpty ? 0.0 : _median(gapsMs);
  final pairWindowMs = math.max(80.0, 1.6 * medianGapMs);
  final diffs = <double>[];
  for (int k = 1; k < validIdx.length; k++) {
    final a = validIdx[k - 1], b = validIdx[k];
    if (frames[b].tMs - frames[a].tMs <= pairWindowMs) {
      diffs.add(pos[b]! - pos[a]!);
    }
  }
  final sigmaEst = diffs.length >= 8 ? _sigmaFromDiffs(diffs) : null;
  if (sigmaEst == null) {
    return AxisVerdict(
      triState: TriState.insufficientQuality,
      beatCount: 0,
      beatCountHigh: 0,
      fastPhaseDirection: null,
      slowPhaseVelocity: null,
      noiseSigmaU: 0,
      validFraction: validFraction,
    );
  }
  final sigma = math.max(sigmaEst, 0.004);

  // --- 3. Segments: split at time gaps > 300 ms. ---
  final segments = <List<int>>[];
  var cur = <int>[validIdx.first];
  for (int k = 1; k < validIdx.length; k++) {
    if (frames[validIdx[k]].tMs - frames[validIdx[k - 1]].tMs > 300) {
      segments.add(cur);
      cur = <int>[];
    }
    cur.add(validIdx[k]);
  }
  segments.add(cur);

  int totalBeats = 0, totalBeatsHigh = 0;
  double suspectedSec = 0;
  final slowSlopesAll = <double>[];
  int fastPos = 0, fastNeg = 0;
  var judgedAny = false;

  for (final seg in segments) {
    if (seg.length < 10) continue;
    final durSec = (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
    if (durSec < 2.0) continue;
    judgedAny = true;
    final res = _judgeSegment(frames, seg, pos, weight, sigma);
    totalBeats += res.beats;
    totalBeatsHigh += res.beatsHigh;
    if (res.slowSlope != null) slowSlopesAll.add(res.slowSlope!);
    if (res.suspected) {
      suspectedSec += durSec;
      fastPos += res.fastPos;
      fastNeg += res.fastNeg;
    }
  }

  // No segment ever reached the judging length: nothing was
  // actually judged, so "not seen" would overclaim - abstain
  // (audit 2026-11-21; previously a recording chopped into <2 s
  // segments with validFraction >= 0.6 reported notSeen).
  if (!judgedAny) {
    return AxisVerdict(
      triState: TriState.insufficientQuality,
      beatCount: 0,
      beatCountHigh: 0,
      fastPhaseDirection: null,
      slowPhaseVelocity: null,
      noiseSigmaU: sigma,
      validFraction: validFraction,
    );
  }

  final suspected = suspectedSec >= 2.0 && totalBeats >= 3;
  if (!suspected) {
    return AxisVerdict(
      triState: validFraction >= 0.6
          ? TriState.notSeen
          : TriState.insufficientQuality,
      beatCount: totalBeats,
      beatCountHigh: totalBeatsHigh,
      fastPhaseDirection: null,
      slowPhaseVelocity: null,
      noiseSigmaU: sigma,
      validFraction: validFraction,
    );
  }
  final fastSign = fastPos >= fastNeg ? 1 : -1;
  final dir = horizontal
      ? (fastSign > 0 ? 'right' : 'left')
      : (fastSign > 0 ? 'down' : 'up');
  return AxisVerdict(
    triState: TriState.suspectedNystagmus,
    beatCount: totalBeats,
    beatCountHigh: totalBeatsHigh,
    fastPhaseDirection: dir,
    slowPhaseVelocity: slowSlopesAll.isEmpty ? null : _median(slowSlopesAll),
    noiseSigmaU: sigma,
    validFraction: validFraction,
  );
}

class _SegResult {
  final bool suspected;
  final int beats, beatsHigh, fastPos, fastNeg;
  final double? slowSlope;
  const _SegResult(this.suspected, this.beats, this.beatsHigh, this.fastPos,
      this.fastNeg, this.slowSlope);
}

_SegResult _judgeSegment(List<FrameLandmarks> frames, List<int> seg,
    List<double?> pos, List<double> weight, double sigma) {
  // v3.1 judge: detect-then-verify (rounds 1-2 of the slow-runs design
  // detected 8/120 and 16/120: per-window LS slopes at clinical
  // magnitudes are noise-dominated - SNR ~1.5 - and no aggregation of
  // them recovers the beat structure). The physically strong events are
  // the fast phases; the slow phase returns as the VERIFIER between
  // consecutive candidate beats, where an interval-long LS fit has
  // 3-4 sigma of leverage. Steps are measured with a matched filter
  // (mean of the frames just after minus mean just before), which is
  // what v2 lacked: it demanded 0.10 u in a single 2-frame span.
  //
  // Audit round 2026-11-21 changes:
  //  - the matched filter's windows are TIME windows (+-110 ms /
  //    +-55 ms), not +-3 frames: a frame-count window spans a whole
  //    beat cycle at 5 Hz / 20 fps and stretches with the frame
  //    rate, which was one of the two structural causes of the
  //    >=3.5 Hz blind zone;
  //  - the fusion weights now actually enter the judging math
  //    (weighted window means, weighted verification LS, weighted
  //    fold bins): before this round they were computed in the
  //    fusion stage and then silently unused (reproduction R3);
  //  - beatCountHigh is a real looser-threshold count, not a copy
  //    of beatCount (reproduction R2).
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];

  // --- Detrend: rolling median with a ~2.5 s window. ---
  // (Round 7: a 1.5 s window is shorter than a 1 Hz beat period and the
  // median chases the slow ramp, mangling low-frequency sawtooths; 2.5 s
  // spans >= 2.5 cycles at every grid frequency.)
  final halfWinMs = 1250;
  final d = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= halfWinMs) win.add(p[j]);
      if (t[j] - t[i] > 1.25) break;
    }
    d[i] = p[i] - _median(win);
  }

  // --- Candidate fast phases: matched step filter on the detrended
  // series, TIME-windowed and weight-aware (audit 2026-11-21).
  // stepResp[i] = weighted mean of d over (t_i, t_i+110 ms] minus
  // weighted mean over [t_i-110 ms, t_i). At 20 fps each side holds
  // ~2 frames; the window no longer stretches across a whole beat
  // cycle at high frequency or low frame rate. Its noise for white
  // per-frame noise sigma is ~sigma (two ~2-sample means), inflated
  // a little by detrend correlation; stepNoise = sigma.
  double wMean(int from, int to, double t0, double t1) {
    var sw = 0.0, sv = 0.0;
    for (int j = from; j < to; j++) {
      if (t[j] >= t0 && t[j] <= t1) {
        sw += w[j];
        sv += w[j] * d[j];
      }
    }
    return sw > 0 ? sv / sw : double.nan;
  }

  final stepResp = List<double>.filled(m, 0);
  final stepShort = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final before = wMean(0, i, t[i] - 0.110, t[i] - 0.001);
    final after = wMean(i + 1, m, t[i] + 0.001, t[i] + 0.110);
    if (before.isNaN || after.isNaN) continue;
    stepResp[i] = after - before;
    final bS = wMean(0, i, t[i] - 0.055, t[i] - 0.001);
    final aS = wMean(i + 1, m, t[i] + 0.001, t[i] + 0.055);
    stepShort[i] = (bS.isNaN || aS.isNaN) ? 0 : aS - bS;
  }
  final stepNoise = sigma;
  final stepFloor = math.max(2.8 * stepNoise, 0.014);
  final looseFloor = math.max(2.0 * stepNoise, 0.010);
  List<int> scanCandidates(double floor) {
    final out = <int>[];
    for (int i = 0; i < m; i++) {
      if (stepResp[i].abs() < floor) continue;
      // Step-concentration test (round-4 lesson: at SPV 40 the slow
      // ramp alone drives the step response up, flooding the
      // candidate list with ramp pseudo-steps of both signs). A
      // true fast phase concentrates its displacement near the
      // centre; a ramp spreads it evenly (short/long ratio ~1/3).
      final respShort = stepShort[i];
      if (respShort.abs() < 0.55 * stepResp[i].abs() - 0.005) continue;
      if (respShort * stepResp[i] < 0) continue;
      // local peak within +-80 ms
      var peak = true;
      for (int k = 0; k < m; k++) {
        if (k == i || (t[k] - t[i]).abs() > 0.08) continue;
        if (stepResp[k].abs() > stepResp[i].abs()) peak = false;
      }
      if (!peak) continue;
      if (out.isNotEmpty && t[i] - t[out.last] < 0.10) continue;
      out.add(i);
    }
    return out;
  }

  final cand = scanCandidates(stepFloor);
  // Looser-threshold candidate count: the honest upper bound that
  // beatCountHigh documents (same-sign majority at the loose floor,
  // no slow-phase verification).
  final candLoose = scanCandidates(looseFloor);
  int looseSameSign = 0;
  if (candLoose.isNotEmpty) {
    final lp = candLoose.where((i) => stepResp[i] > 0).length;
    looseSameSign = math.max(lp, candLoose.length - lp);
  }
  // NOTE: no early return from here on - channel B (periodicity) must
  // get its chance even when channel A finds nothing (round 4: B was
  // gated behind A's candidate machinery and never ran).
  final posSteps = cand.where((i) => stepResp[i] > 0).length;
  final negSteps = cand.length - posSteps;
  final stepSign = posSteps >= negSteps ? 1 : -1;
  final consistency =
      cand.isEmpty ? 0.0 : math.max(posSteps, negSteps) / cand.length;
  final beats = consistency >= 0.8
      ? cand.where((i) => (stepResp[i] > 0 ? 1 : -1) == stepSign).toList()
      : <int>[];

  // --- Slow-phase verification: LS slope over each inter-beat interval
  // (skipping 60 ms after each beat) must OPPOSE the step direction.
  int verified = 0;
  final slowSlopes = <double>[];
  for (int k = 0; k + 1 < beats.length; k++) {
    final a = beats[k], b = beats[k + 1];
    final idx = [
      for (int i = a; i <= b; i++)
        if (t[i] - t[a] > 0.06 && t[b] - t[i] > 0.02) i
    ];
    if (idx.length < 4) continue;
    // Weighted LS (audit 2026-11-21: fusion weights enter here too).
    var sw = 0.0, st = 0.0, sp = 0.0;
    for (final i in idx) {
      sw += w[i];
      st += w[i] * t[i];
      sp += w[i] * d[i];
    }
    if (sw <= 0) continue;
    final mt = st / sw;
    final mp = sp / sw;
    double num = 0, den = 0;
    for (final i in idx) {
      num += w[i] * (t[i] - mt) * (d[i] - mp);
      den += w[i] * (t[i] - mt) * (t[i] - mt);
    }
    if (den < 1e-9) continue;
    final slope = num / den;
    final slopeNoise = sigma / math.sqrt(den);
    if (slope * stepSign < 0 && slope.abs() >= math.max(1.5 * slopeNoise, 0.02)) {
      verified++;
      slowSlopes.add(slope);
    }
  }
  final intervals = beats.length - 1;
  final verifyRate = intervals == 0 ? 0.0 : verified / intervals;
  final suspectedA = beats.length >= 3 && verifyRate >= 0.6;
  irisV3Debug?.call('A cand=${cand.length} beats=${beats.length} '
      'cons=${consistency.toStringAsFixed(2)} verified=$verified/$intervals '
      'suspectedA=$suspectedA');
  if (suspectedA) {
    final fp = stepSign > 0 ? beats.length : 0;
    final fn = stepSign < 0 ? beats.length : 0;
    return _SegResult(true, beats.length,
        math.max(beats.length, looseSameSign), fp, fn,
        slowSlopes.isEmpty ? null : _median(slowSlopes));
  }

  // --- Channel B: periodicity + cycle folding. ---
  // Where per-beat steps sit below the noise (sigma 0.03, excursion
  // 0.05), individual beats are undetectable by ANY step method, but a
  // coherent rhythm still is: fold ~20-40 cycles at the autocorrelation
  // period and the noise falls by sqrt(cycles). A segment verdict from
  // this channel reports the cycle count as the beat estimate.
  final durSec = t.last - t.first;
  if (durSec < 6) return _SegResult(false, 0, looseSameSign, 0, 0, null);
  // Frame interval as the MEDIAN gap (blink holes stretch the mean).
  final gaps = [for (int i = 1; i < m; i++) t[i] - t[i - 1]]..sort();
  final dt = gaps[gaps.length ~/ 2];
  final mean = d.reduce((a, b) => a + b) / m;
  final dd = [for (final v in d) v - mean];
  final varSum = dd.fold(0.0, (s, v) => s + v * v);
  if (varSum < 1e-12) return _SegResult(false, 0, looseSameSign, 0, 0, null);
  double acf(int lag) {
    double s = 0;
    for (int i = 0; i + lag < m; i++) {
      s += dd[i] * dd[i + lag];
    }
    return s / varSum;
  }

  final lagMin = math.max(2, (0.15 / dt).ceil());
  // Audit 2026-11-21 (second pass): channel B runs in TWO lag
  // ranges - the classic range (periods <= 1 s) first, and the
  // extended range (1-2 s periods, for <1 Hz rhythms) only when
  // the classic range yields no verdict. A single search over
  // the union let long-lag ACF noise (few pairs, spurious peaks
  // at multiples of the true period) hijack the fundamental
  // preference and cost a clean 2 Hz cell its verdict
  // (regression caught by reproduction R2). Returns null when
  // the range yields no verdict.
  _SegResult? tryRange(int lagMin, int lagMax) {
  if (lagMax <= lagMin + 2) return null;
  var bestLag = -1;
  var bestR = 0.0;
  for (int lag = lagMin; lag <= lagMax; lag++) {
    final r = acf(lag);
    if (r > bestR) {
      bestR = r;
      bestLag = lag;
    }
  }
  if (bestLag < 0 || bestR < 0.15) {
    irisV3Debug?.call('B stop: bestR=${bestR.toStringAsFixed(3)}');
    return null;
  }
  // Prefer the fundamental: smallest lag reaching 80% of the best ACF.
  var lagStar = bestLag;
  for (int lag = lagMin; lag <= lagMax; lag++) {
    if (acf(lag) >= 0.8 * bestR) {
      lagStar = lag;
      break;
    }
  }
  // Boundary guard: a smooth aperiodic drift (the sway control) has its
  // ACF maximum AT the smallest lag and declines monotonically - that
  // is not a period. A genuine short period (5 Hz = lag 6 when lagMin
  // is 5) is a strict local peak clearly above the boundary value.
  // Audit 2026-11-21: when lagStar == lagMin the old first clause
  // compared acf(lagStar) against ITSELF (+0.05) and could never
  // pass - every period sitting exactly at lagMin was rejected
  // unconditionally (at 20 fps, lagMin evaluates to 4 frames
  // because 0.15/0.05 = 3.0000000000000004 in floating point, so
  // the whole >=5 Hz band was dead in this channel; reproduction
  // R6). The strict-peak test now compares against the NEXT lag
  // when at the boundary.
  if (lagStar <= lagMin + 1) {
    final strictPeak = lagStar + 1 <= lagMax &&
        acf(lagStar) > acf(lagStar + 1) + 0.05;
    final aboveBoundary =
        lagStar > lagMin && acf(lagStar) > acf(lagMin) + 0.05;
    if (!strictPeak && !aboveBoundary) {
      irisV3Debug?.call('B stop: boundary lagStar=$lagStar lagMin=$lagMin');
      return null;
    }
  }
  if (2 * lagStar <= lagMax && acf(2 * lagStar) < 0.35 * bestR) {
    irisV3Debug?.call('B stop: no 2x persistence acf2=${acf(2 * lagStar).toStringAsFixed(3)} bestR=${bestR.toStringAsFixed(3)}');
    return null;
  }
  irisV3Debug?.call('B period lagStar=$lagStar bestR=${bestR.toStringAsFixed(3)}');
  // Period refinement (round-6 lesson): the integer ACF lag can be off
  // by a fraction of a frame - and by whole frames when blink holes
  // stretch the wall-clock span - and a fractional period error smears
  // the fold over ~40 cycles until the step dissolves. So search a fine
  // period grid around the ACF estimate and keep the fold with the
  // sharpest profile (max total variation). Bin count follows the
  // samples per cycle; empty bins are circularly interpolated, never
  // zero-filled (round-5 lesson).
  List<double> fold(double period, int bins) {
    // Weighted bins (audit 2026-11-21: fusion weights enter the
    // fold too - bin value = weight-normalised mean).
    final binSum = List<double>.filled(bins, 0);
    final binCnt = List<int>.filled(bins, 0);
    final binW = List<double>.filled(bins, 0);
    for (int i = 0; i < m; i++) {
      final ph = ((t[i] - t.first) % period) / period;
      final b = math.min(bins - 1, (ph * bins).floor());
      binSum[b] += w[i] * d[i];
      binW[b] += w[i];
      binCnt[b]++;
    }
    final pr = List<double>.filled(bins, 0);
    for (int b = 0; b < bins; b++) {
      if (binCnt[b] > 0) pr[b] = binW[b] > 0 ? binSum[b] / binW[b] : 0;
    }
    for (int b = 0; b < bins; b++) {
      if (binCnt[b] > 0) continue;
      var back = 1;
      while (binCnt[(b - back) % bins] == 0 && back <= bins) {
        back++;
      }
      var fwd = 1;
      while (binCnt[(b + fwd) % bins] == 0 && fwd <= bins) {
        fwd++;
      }
      final vb = pr[(b - back) % bins];
      final vf = pr[(b + fwd) % bins];
      pr[b] = vb + (vf - vb) * back / (back + fwd);
    }
    return pr;
  }

  // Fold evaluation (round 9): a folded sawtooth is judged by STEP
  // CONCENTRATION, not by an LS slope over the remaining bins - at
  // 3.5-5 Hz with <6 frames/cycle the profile is a coarse staircase
  // whose LS slope washes out, while the signature stays crisp: one
  // dominant step, and the return spread across all other bins with a
  // consistent opposing sign. The period search scores folds by
  // step - 0.3 * (spread of the rest): total variation alone rewards
  // bin-to-bin jitter folds (round 9 debug: an alternating +-0.01
  // profile beat the true fold on total variation).
  ({bool ok, double step, double slowSlope, int cycles, bool secondStep})
      evalFold(double period) {
    // Audit 2026-11-21: bin floor lowered 6 -> 4. At 5 Hz / 20 fps
    // a cycle has 4 samples; forcing >= 6 bins manufactured two
    // permanently-empty bins per fold whose interpolated values
    // smeared the step the concentration test looks for.
    final bn = math.max(4, math.min(24, (period / dt).round()));
    final pr = fold(period, bn);
    final samplesPerBin = m / bn;
    final binNoise = sigma / math.sqrt(samplesPerBin);
    final diffs = [
      for (int b = 0; b < bn; b++) pr[(b + 1) % bn] - pr[b]
    ];
    var stepBin = 0;
    for (int b = 1; b < bn; b++) {
      if (diffs[b].abs() > diffs[stepBin].abs()) stepBin = b;
    }
    final step = diffs[stepBin];
    final stepThresh = math.max(3 * binNoise * 1.414, 0.010);
    if (step.abs() < stepThresh) {
      return (ok: false, step: step, slowSlope: 0.0, cycles: 0, secondStep: false);
    }
    var retOpp = 0.0, retSame = 0.0, maxRet = 0.0;
    for (int b = 0; b < bn; b++) {
      if (b == stepBin) continue;
      final dv = diffs[b];
      if (dv * step < 0) {
        retOpp += dv.abs();
      } else {
        retSame += dv.abs();
      }
      if (dv.abs() > maxRet) maxRet = dv.abs();
    }
    final secondStep = maxRet > 0.6 * step.abs();
    final conc = retOpp / (retOpp + retSame + 1e-12);
    final concOk = !secondStep && conc >= 0.65;
    // Union with the older LS-slope signature (round 10): the two
    // tests fail on different cells - the slope washes out at
    // 3.5-5 Hz, the concentration test is stricter on weak low-
    // frequency folds - and both are sign/shape tests, so the union
    // costs the controls nothing (verified on the gate run).
    var lsOk = false;
    var lsSlope = 0.0;
    {
      final xs = <double>[], ys = <double>[];
      for (int k = 2; k <= bn - 2; k++) {
        xs.add(k * period / bn);
        ys.add(pr[(stepBin + k) % bn]);
      }
      if (xs.length >= 4) {
        final mt = xs.reduce((a, b) => a + b) / xs.length;
        final mp = ys.reduce((a, b) => a + b) / ys.length;
        double num = 0, den = 0;
        for (int i = 0; i < xs.length; i++) {
          num += (xs[i] - mt) * (ys[i] - mp);
          den += (xs[i] - mt) * (xs[i] - mt);
        }
        if (den > 1e-9) {
          lsSlope = num / den;
          final slowNoise = binNoise / math.sqrt(den);
          lsOk = lsSlope * step < 0 &&
              lsSlope.abs() >= math.max(2.5 * slowNoise, 0.02);
        }
      }
    }
    final ok = concOk || lsOk;
    final slow = lsOk ? lsSlope : -step / (period * (bn - 1) / bn);
    return (
      ok: ok,
      step: step,
      slowSlope: slow,
      cycles: (durSec / period).floor(),
      secondStep: secondStep
    );
  }

  double foldScore(double period) {
    final bn = math.max(4, math.min(24, (period / dt).round()));
    final pr = fold(period, bn);
    var maxD = 0.0, tv = 0.0;
    for (int b = 0; b < bn; b++) {
      final dv = (pr[(b + 1) % bn] - pr[b]).abs();
      tv += dv;
      if (dv > maxD) maxD = dv;
    }
    return maxD - 0.3 * (tv - maxD);
  }

  // Two-pass period search in WALL-CLOCK seconds (round 8: the ACF
  // runs in valid-sample index space, blink holes compress the
  // apparent period up to ~10%, and one frame at 3.5-5 Hz is +-12%).
  var periodSec = lagStar * dt;
  {
    var bestScore = double.negativeInfinity;
    void scan(double centre, double lo, double hi, int steps) {
      for (int s = 0; s <= steps; s++) {
        final cand = centre * (lo + (hi - lo) * s / steps);
        final sc = foldScore(cand);
        if (sc > bestScore) {
          bestScore = sc;
          periodSec = cand;
        }
      }
    }

    scan(lagStar * dt, 0.88, 1.12, 24);
    scan(periodSec, 0.99, 1.01, 12);
  }
  var ev = evalFold(periodSec);
  irisV3Debug?.call('B eval period=${periodSec.toStringAsFixed(3)} '
      'step=${ev.step.toStringAsFixed(3)} ok=${ev.ok} second=${ev.secondStep}');
  if (!ev.ok && ev.secondStep) {
    // Harmonic fold: the ACF locked onto twice the true period and the
    // profile carries two steps. Retry at half the period.
    var half = periodSec / 2;
    var bestScore = double.negativeInfinity;
    for (int s = 0; s <= 12; s++) {
      final cand = half * (0.97 + 0.06 * s / 12);
      final sc = foldScore(cand);
      if (sc > bestScore) {
        bestScore = sc;
        half = cand;
      }
    }
    final ev2 = evalFold(half);
    irisV3Debug?.call('B eval-half period=${half.toStringAsFixed(3)} '
        'step=${ev2.step.toStringAsFixed(3)} ok=${ev2.ok}');
    if (ev2.ok) {
      periodSec = half;
      ev = ev2;
    }
  }
  // Off-period null control (audit 2026-11-21). The period search
  // maximises fold sharpness over ~37 candidate periods, so at
  // chain-level noise (sigma ~0.08-0.10) a noise-only series can
  // win a "sharp" fold by multiplicity alone - the pre-fix grid
  // showed 5/42 negative cells folding to suspected at sigma 0.10,
  // all with beat counts identical to the same seed's other
  // controls (the fold was reading the noise, not the signal).
  // A genuine rhythm's step collapses at non-harmonic off-periods;
  // a noise fold's step does not. Require the winning step to
  // dominate the best off-period step by 1.8x.
  if (ev.ok) {
    var maxOff = 0.0;
    for (final f in [0.83, 1.19, 1.47]) {
      final off = evalFold(periodSec * f);
      if (off.step.abs() > maxOff) maxOff = off.step.abs();
    }
    irisV3Debug?.call('B nullctl step=${ev.step.toStringAsFixed(3)} '
        'maxOff=${maxOff.toStringAsFixed(3)}');
    if (ev.step.abs() < 1.8 * maxOff) {
      return null;
    }
  }
  if (!ev.ok || ev.cycles < 6) {
    return null;
  }
  final fpB = ev.step > 0 ? ev.cycles : 0;
  final fnB = ev.step < 0 ? ev.cycles : 0;
  return _SegResult(true, ev.cycles, math.max(ev.cycles, looseSameSign), fpB, fnB, ev.slowSlope);
  }

  final classicHi = math.min(m ~/ 3, (1.0 / dt).floor());
  final extHi = math.min(m ~/ 3, (2.0 / dt).floor());
  final resB = tryRange(lagMin, classicHi) ??
      (extHi > classicHi
          ? tryRange(math.max(lagMin, classicHi + 1), extHi)
          : null);
  if (resB != null) return resB;
  return _SegResult(false, 0, looseSameSign, 0, 0, null);
}
