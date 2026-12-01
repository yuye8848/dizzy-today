// Iris waveform pipeline v4 (decoupled slow-phase extrapolation + local FSVR gating)
// Addresses v3 failure modes:
//   1. One-sided linear slow-phase extrapolation removes continuous ramp bias
//      so high-fidelity eye trackers (0.74x) do not trigger false fast-phase steps
//      on normal slow-phase drift, while smooth pursuit cancels out.
//   2. Local sliding-window sign consistency (+-1.5 s, >= 0.75) replaces the global
//      0.80 sign-consistency veto, allowing bidirectional OKN and direction-changing
//      nystagmus to pass into slow-phase verification.
//   3. Per-beat Fast-to-Slow Velocity Ratio (FSVR >= 2.5) enforces ballistic
//      asymmetry to reject symmetric smooth pursuit and zero-slope saccades.

import 'dart:math' as math;

import 'iris_waveform.dart';
import 'iris_waveform_v3.dart';

void Function(String line)? irisV4Debug;

class WaveformResultV4 {
  final AxisVerdict horizontal;
  final AxisVerdict vertical;
  final TriState combined;
  const WaveformResultV4({
    required this.horizontal,
    required this.vertical,
    required this.combined,
  });
}

double? _eyeDispV4(Pt? iris, Pt? inner, Pt? outer, bool horizontal) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  final cx = (inner.x + outer.x) / 2;
  final cy = (inner.y + outer.y) / 2;
  return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
}

double _medianV4(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double? _sigmaFromDiffsV4(List<double> diffs) {
  if (diffs.length < 3) return null;
  final med = _medianV4(diffs);
  final mad = _medianV4([for (final d in diffs) (d - med).abs()]);
  return (1.4826 * mad) / math.sqrt(2);
}

WaveformResultV4 analyzeIrisSeriesV4(List<FrameLandmarks> frames) {
  final h = _analyzeAxisV4(frames, true);
  final v = _analyzeAxisV4(frames, false);
  final combined = (h.triState == TriState.suspectedNystagmus ||
          v.triState == TriState.suspectedNystagmus)
      ? TriState.suspectedNystagmus
      : (h.triState == TriState.insufficientQuality &&
              v.triState == TriState.insufficientQuality)
          ? TriState.insufficientQuality
          : TriState.notSeen;
  return WaveformResultV4(horizontal: h, vertical: v, combined: combined);
}

AxisVerdict _analyzeAxisV4(List<FrameLandmarks> frames, bool horizontal) {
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

  // 1. Two-eye weighted fusion
  final pos = List<double?>.filled(n, null);
  final weight = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = _eyeDispV4(f.irisL, f.canthusLi, f.canthusLo, horizontal);
    final r = _eyeDispV4(f.irisR, f.canthusRi, f.canthusRo, horizontal);
    if (l != null && r != null) {
      if ((l - r).abs() <= 0.25) {
        pos[i] = (l + r) / 2;
        weight[i] = 1.0;
      } else {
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
      weight[i] = 0.6;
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

  // 2. Adaptive MAD noise floor
  final gapsMs = <double>[
    for (int k = 1; k < validIdx.length; k++)
      (frames[validIdx[k]].tMs - frames[validIdx[k - 1]].tMs).toDouble()
  ];
  final medianGapMs = gapsMs.isEmpty ? 0.0 : _medianV4(gapsMs);
  final pairWindowMs = math.max(80.0, 1.6 * medianGapMs);
  final diffs = <double>[];
  for (int k = 1; k < validIdx.length; k++) {
    final a = validIdx[k - 1], b = validIdx[k];
    if (frames[b].tMs - frames[a].tMs <= pairWindowMs) {
      diffs.add(pos[b]! - pos[a]!);
    }
  }
  final sigmaEst = diffs.length >= 8 ? _sigmaFromDiffsV4(diffs) : null;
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

  // 3. Split at gaps > 300 ms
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
    final res = _judgeSegmentV4(frames, seg, pos, weight, sigma);
    totalBeats += res.beats;
    totalBeatsHigh += res.beatsHigh;
    if (res.slowSlope != null) slowSlopesAll.add(res.slowSlope!);
    if (res.suspected) {
      suspectedSec += durSec;
      fastPos += res.fastPos;
      fastNeg += res.fastNeg;
    }
  }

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
    slowPhaseVelocity: slowSlopesAll.isEmpty ? null : _medianV4(slowSlopesAll),
    noiseSigmaU: sigma,
    validFraction: validFraction,
  );
}

class _SegResultV4 {
  final bool suspected;
  final int beats, beatsHigh, fastPos, fastNeg;
  final double? slowSlope;
  const _SegResultV4(this.suspected, this.beats, this.beatsHigh, this.fastPos,
      this.fastNeg, this.slowSlope);
}

class _OneSideFit {
  final double interceptAtTi;
  final double slope;
  final bool valid;
  const _OneSideFit(this.interceptAtTi, this.slope, this.valid);
}

_SegResultV4 _judgeSegmentV4(List<FrameLandmarks> frames, List<int> seg,
    List<double?> pos, List<double> weight, double sigma) {
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];

  // Detrend slow postural sway with +-1.25 s rolling median
  final halfWinMs = 1250;
  final d = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= halfWinMs) win.add(p[j]);
      if (t[j] - t[i] > 1.25) break;
    }
    d[i] = p[i] - _medianV4(win);
  }

  // Fit one-sided weighted linear slow-phase model and extrapolate to t[i].
  // Continuous ramps (high-fidelity slow-phase drift or smooth pursuit)
  // extrapolate to the same value at t[i] (jump ~ 0), isolating true fast steps.
  _OneSideFit fitSide(int from, int to, double winStart, double winEnd, double ti) {
    var sw = 0.0, sdt = 0.0, sd = 0.0;
    final idxs = <int>[];
    for (int j = from; j < to; j++) {
      if (t[j] >= winStart && t[j] <= winEnd) {
        idxs.add(j);
        final dt = t[j] - ti;
        sw += w[j];
        sdt += w[j] * dt;
        sd += w[j] * d[j];
      }
    }
    if (idxs.isEmpty || sw <= 0) return const _OneSideFit(0, 0, false);
    final span = t[idxs.last] - t[idxs.first];
    if (idxs.length >= 3 && span >= 0.060) {
      final mdt = sdt / sw;
      final md = sd / sw;
      var num = 0.0, den = 0.0;
      for (final j in idxs) {
        final dt = t[j] - ti;
        num += w[j] * (dt - mdt) * (d[j] - md);
        den += w[j] * (dt - mdt) * (dt - mdt);
      }
      if (den > 1e-7) {
        final slope = num / den;
        final intercept = md - slope * mdt; // value at dt = 0 (t = ti)
        return _OneSideFit(intercept, slope, true);
      }
    }
    return _OneSideFit(sd / sw, 0.0, true);
  }

  final stepJump = List<double>.filled(m, 0);
  final stepShort = List<double>.filled(m, 0);
  final preSlope = List<double>.filled(m, 0);
  final postSlope = List<double>.filled(m, 0);

  for (int i = 0; i < m; i++) {
    final leftFit = fitSide(0, i, t[i] - 0.180, t[i] - 0.015, t[i]);
    final rightFit = fitSide(i + 1, m, t[i] + 0.015, t[i] + 0.180, t[i]);
    if (!leftFit.valid || !rightFit.valid) continue;

    // Also compute raw +-110ms mean diff as a guard against extreme noise extrapolation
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

    final bRaw = wMean(0, i, t[i] - 0.110, t[i] - 0.001);
    final aRaw = wMean(i + 1, m, t[i] + 0.001, t[i] + 0.110);
    if (bRaw.isNaN || aRaw.isNaN) continue;
    final rawDiff = aRaw - bRaw;
    final extrapDiff = rightFit.interceptAtTi - leftFit.interceptAtTi;

    // Require extrapolated jump and raw mean difference to agree in sign,
    // and cap extrapolation overshoot to 1.35x rawDiff to avoid noise amplification.
    if (extrapDiff * rawDiff <= 0) {
      stepJump[i] = 0;
    } else {
      final capped = math.min(extrapDiff.abs(), 1.35 * rawDiff.abs());
      stepJump[i] = extrapDiff.sign * capped;
    }
    preSlope[i] = leftFit.slope;
    postSlope[i] = rightFit.slope;

    final bS = wMean(0, i, t[i] - 0.055, t[i] - 0.001);
    final aS = wMean(i + 1, m, t[i] + 0.001, t[i] + 0.055);
    stepShort[i] = (bS.isNaN || aS.isNaN) ? 0 : aS - bS;
  }

  final stepFloor = math.max(2.8 * sigma, 0.014);
  final looseFloor = math.max(2.0 * sigma, 0.010);

  List<int> scanCandidates(double floor) {
    final out = <int>[];
    for (int i = 0; i < m; i++) {
      if (stepJump[i].abs() < floor) continue;
      // Strict concentration check (no negative slack that passed smooth pursuit in v3)
      final respShort = stepShort[i];
      if (respShort.abs() < 0.50 * stepJump[i].abs()) continue;
      if (respShort * stepJump[i] < 0) continue;

      // Local peak within +-80 ms
      var peak = true;
      for (int k = 0; k < m; k++) {
        if (k == i || (t[k] - t[i]).abs() > 0.08) continue;
        if (stepJump[k].abs() > stepJump[i].abs()) peak = false;
      }
      if (!peak) continue;
      if (out.isNotEmpty && t[i] - t[out.last] < 0.10) continue;
      out.add(i);
    }
    return out;
  }

  final cand = scanCandidates(stepFloor);
  final candLoose = scanCandidates(looseFloor);
  int looseSameSign = 0;
  if (candLoose.isNotEmpty) {
    final lp = candLoose.where((i) => stepJump[i] > 0).length;
    looseSameSign = math.max(lp, candLoose.length - lp);
  }

  // Stage 8 (v4): Local sliding-window sign consistency (+-1.5 s window, >= 0.75)
  // Replaces global 0.80 consistency veto so bidirectional OKN epochs survive.
  final localCoherentBeats = <int>[];
  for (int idx = 0; idx < cand.length; idx++) {
    final ci = cand[idx];
    final signCi = stepJump[ci] > 0 ? 1 : -1;
    int winPos = 0, winNeg = 0;
    for (int j = 0; j < cand.length; j++) {
      final cj = cand[j];
      if ((t[cj] - t[ci]).abs() <= 1.50) {
        if (stepJump[cj] > 0) {
          winPos++;
        } else {
          winNeg++;
        }
      }
    }
    final winTotal = winPos + winNeg;
    if (winTotal >= 3) {
      final domSign = winPos >= winNeg ? 1 : -1;
      final localCons = math.max(winPos, winNeg) / winTotal;
      if (localCons >= 0.75 && signCi == domSign) {
        localCoherentBeats.add(ci);
      }
    }
  }

  // Stage 9 Channel A (v4): Inter-beat slow-phase verification + FSVR >= 2.5
  final verifiedBeatSet = <int>{};
  final slowSlopes = <double>[];
  int validIntervals = 0;
  int totalSameSignIntervals = 0;

  for (int k = 0; k + 1 < localCoherentBeats.length; k++) {
    final a = localCoherentBeats[k];
    final b = localCoherentBeats[k + 1];
    final signA = stepJump[a] > 0 ? 1 : -1;
    final signB = stepJump[b] > 0 ? 1 : -1;
    if (signA != signB) continue; // direction reversal boundary in bidirectional OKN
    final gapSec = t[b] - t[a];
    if (gapSec > 2.5) continue;
    totalSameSignIntervals++;

    final idx = [
      for (int i = a; i <= b; i++)
        if (t[i] - t[a] > 0.05 && t[b] - t[i] > 0.02) i
    ];
    if (idx.length < 3) continue;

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

    // Slow phase must oppose fast step and exceed noise floor
    if (slope * signA >= 0 || slope.abs() < math.max(1.5 * slopeNoise, 0.02)) {
      continue;
    }

    // Fast-to-Slow Velocity Ratio (FSVR >= 2.5) rejects symmetric smooth pursuit
    double tBefore = t[a] - 0.05;
    for (int i = a - 1; i >= 0; i--) {
      if (t[a] - t[i] >= 0.01) {
        tBefore = t[i];
        break;
      }
    }
    double tAfter = t[a] + 0.05;
    for (int i = a + 1; i < m; i++) {
      if (t[i] - t[a] >= 0.01) {
        tAfter = t[i];
        break;
      }
    }
    final dtFast = (tAfter - tBefore).clamp(0.035, 0.100);
    final vFast = stepJump[a].abs() / dtFast;
    final fsvr = vFast / slope.abs();

    if (fsvr >= 2.5) {
      validIntervals++;
      verifiedBeatSet.add(a);
      verifiedBeatSet.add(b);
      slowSlopes.add(slope);
    }
  }

  final verifiedBeats = verifiedBeatSet.toList()..sort();
  final verifyRate = totalSameSignIntervals == 0
      ? 0.0
      : validIntervals / totalSameSignIntervals;
  final suspectedA = verifiedBeats.length >= 3 && verifyRate >= 0.60;

  irisV4Debug?.call('A_v4 cand=${cand.length} coh=${localCoherentBeats.length} '
      'verBeats=${verifiedBeats.length} validInt=$validIntervals/$totalSameSignIntervals '
      'suspectedA=$suspectedA');

  if (suspectedA) {
    int fp = 0, fn = 0;
    for (final bi in verifiedBeats) {
      if (stepJump[bi] > 0) {
        fp++;
      } else {
        fn++;
      }
    }
    return _SegResultV4(
      true,
      verifiedBeats.length,
      math.max(verifiedBeats.length, looseSameSign),
      fp,
      fn,
      slowSlopes.isEmpty ? null : _medianV4(slowSlopes),
    );
  }

  // Fallback: Channel B periodicity + cycle folding (inherited from v3)
  final durSec = t.last - t.first;
  if (durSec < 6) return _SegResultV4(false, 0, looseSameSign, 0, 0, null);
  final gaps = [for (int i = 1; i < m; i++) t[i] - t[i - 1]]..sort();
  final dt = gaps[gaps.length ~/ 2];
  final mean = d.reduce((a, b) => a + b) / m;
  final dd = [for (final v in d) v - mean];
  final varSum = dd.fold(0.0, (s, v) => s + v * v);
  if (varSum < 1e-12) return _SegResultV4(false, 0, looseSameSign, 0, 0, null);

  double acf(int lag) {
    double s = 0;
    for (int i = 0; i + lag < m; i++) {
      s += dd[i] * dd[i + lag];
    }
    return s / varSum;
  }

  final lagMin = math.max(2, (0.15 / dt).ceil());

  _SegResultV4? tryRange(int lagMin, int lagMax) {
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
    if (bestLag < 0 || bestR < 0.15) return null;

    var lagStar = bestLag;
    for (int lag = lagMin; lag <= lagMax; lag++) {
      if (acf(lag) >= 0.8 * bestR) {
        lagStar = lag;
        break;
      }
    }
    if (lagStar <= lagMin + 1) {
      final strictPeak =
          lagStar + 1 <= lagMax && acf(lagStar) > acf(lagStar + 1) + 0.05;
      final aboveBoundary =
          lagStar > lagMin && acf(lagStar) > acf(lagMin) + 0.05;
      if (!strictPeak && !aboveBoundary) return null;
    }
    if (2 * lagStar <= lagMax && acf(2 * lagStar) < 0.35 * bestR) return null;

    List<double> fold(double period, int bins) {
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

    ({bool ok, double step, double slowSlope, int cycles, bool secondStep})
        evalFold(double period) {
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
        return (
          ok: false,
          step: step,
          slowSlope: 0.0,
          cycles: 0,
          secondStep: false
        );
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
    if (!ev.ok && ev.secondStep) {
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
      if (ev2.ok) {
        periodSec = half;
        ev = ev2;
      }
    }
    if (ev.ok) {
      var maxOff = 0.0;
      for (final f in [0.83, 1.19, 1.47]) {
        final off = evalFold(periodSec * f);
        if (off.step.abs() > maxOff) maxOff = off.step.abs();
      }
      if (ev.step.abs() < 1.8 * maxOff) return null;
    }
    if (!ev.ok || ev.cycles < 6) return null;
    final fpB = ev.step > 0 ? ev.cycles : 0;
    final fnB = ev.step < 0 ? ev.cycles : 0;
    return _SegResultV4(true, ev.cycles, math.max(ev.cycles, looseSameSign),
        fpB, fnB, ev.slowSlope);
  }

  final classicHi = math.min(m ~/ 3, (1.0 / dt).floor());
  final extHi = math.min(m ~/ 3, (2.0 / dt).floor());
  final resB = tryRange(lagMin, classicHi) ??
      (extHi > classicHi
          ? tryRange(math.max(lagMin, classicHi + 1), extHi)
          : null);
  if (resB != null) return resB;
  return _SegResultV4(false, 0, looseSameSign, 0, 0, null);
}
