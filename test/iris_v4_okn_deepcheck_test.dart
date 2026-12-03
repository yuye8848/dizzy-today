// FM3 v4 OKN deepcheck (Step 2.6b, READ-ONLY).
//
// Mirror helpers copied VERBATIM from the Step 2.6 anatomy test
// (test/iris_v4_waveform_anatomy_test.dart, sha256 abca99a4...);
// only main() is new: 3 deepcheck tests (local ACF peaks,
// per-sign cand amplitudes + dx extremes, 10 s time slices).
// The v3/v4 sources are NEVER edited and their privates are
// never exposed. Outputs okn_deepcheck.json (env V4_DIAG_OUT_DIR).
//
// FM3 v4 waveform anatomy (Step 2.6, READ-ONLY).
//
// Diagnostic MIRROR of the v3/v4 detector internals, copied from the
// Step 2.5 diagnostic (test/iris_v4_diagnostic_dump_test.dart) and
// extended with waveform-anatomy measurements. The v3/v4 sources
// (lib/iris_waveform_v3.dart, lib/iris_waveform_v4.dart) are NEVER edited
// and their privates are never exposed: every per-stage number below is
// produced by re-implementing each stage line-by-line inside this test
// file (fusion, MAD sigma, segment split, +-1.25 s rolling-median
// detrend, v4 one-sided fitSide extrapolation, stepJump/stepShort,
// scanCandidates, v4 local coherence, v4 Channel A FSVR verification,
// v3 Channel A matched filter + global consistency + slow-phase
// verification, shared Channel B tryRange/evalFold).
//
// NEW in Step 2.6 (anatomy helpers, all computed from the mirror's own
// per-segment detrended series d and step arrays):
//   * Channel B classic anatomy: bestLag/bestR/lagStar from the ACF,
//     periodSec = lagStar*dt (best-lag) and the foldScore-refined
//     periodSec, r2x = acf(2*lagStar) (the 2x-persistence quantity),
//     plus the evalFold stepThresh = max(3*binNoise*1.414, 0.010).
//   * 14-bin folded phase curve at the classic periodSec (fixed 14 bins,
//     weighted-mean fold identical to the source's fold()): foldP2P,
//     foldMaxStep, up/down step totals, steepest +/- slope ratio.
//   * Frame-to-frame dx = d[i]-d[i-1] stats per segment: skewness
//     (moment coefficient, population), P95/P05 (nearest-rank), |P95/P05|,
//     positive-frame fraction.
//   * Opposite-sign cand sequences + gap distributions (Anatomy 2).
//
// FIDELITY GATE: the mirror's full-detector verdicts must match the real
// analyzeIrisSeriesV3 / analyzeIrisSeriesV4 on EVERY diagnostic item.
// Mismatches are fixed in the MIRROR, never in the sources.
//
// Outputs (env V4_DIAG_OUT_DIR, default 'v4_diag_out'):
//   anatomy_okn.json, anatomy_polanco.json, anatomy_refs.json,
//   anatomy_opposite_sign.json
// Data root: env FM3_DATA_ROOT (same layout as the Step 2 eval test).

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:dizzy_today/iris_waveform_v4.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dataRoot {
  final env = Platform.environment['FM3_DATA_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  if (Directory('/root/fm3/v4_backtest').existsSync()) return '/root/fm3';
  return Directory.current.parent.path;
}

String get _outDir {
  final env = Platform.environment['V4_DIAG_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'v4_diag_out';
}

void _writeJson(String name, Map<String, dynamic> doc) {
  Directory(_outDir).createSync(recursive: true);
  final f = File('$_outDir/$name');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

String _triName(TriState t) => t == TriState.suspectedNystagmus
    ? 'suspectedNystagmus'
    : t == TriState.notSeen
        ? 'notSeen'
        : 'insufficientQuality';

double _med(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double _pct(List<double> xs, double p) {
  // Nearest-rank percentile on the sorted copy; p in (0,1).
  if (xs.isEmpty) return double.nan;
  final s = List<double>.from(xs)..sort();
  var idx = (p * s.length).ceil() - 1;
  if (idx < 0) idx = 0;
  if (idx >= s.length) idx = s.length - 1;
  return s[idx];
}

double? _sigFromDiffs(List<double> diffs) {
  if (diffs.length < 3) return null;
  final med = _med(diffs);
  final mad = _med([for (final d in diffs) (d - med).abs()]);
  return (1.4826 * mad) / math.sqrt(2);
}

double? _eyeDispM(Pt? iris, Pt? inner, Pt? outer, bool horizontal) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  final cx = (inner.x + outer.x) / 2;
  final cy = (inner.y + outer.y) / 2;
  return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
}

List<FrameLandmarks> _loadFramesFile(String path) =>
    framesFromJson(File(path).readAsStringSync());

List<FrameLandmarks> _loadWaveSeries(String path) {
  final doc = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  return framesFromJson(jsonEncode(doc['series'] as List));
}

Map<String, dynamic> _axisMap(AxisVerdict a) => {
      'tri': _triName(a.triState),
      'beats': a.beatCount,
      'beatsHigh': a.beatCountHigh,
      'dir': a.fastPhaseDirection,
      'slowV': a.slowPhaseVelocity,
      'sigma': a.noiseSigmaU,
      'validFrac': a.validFraction,
    };

Map<String, dynamic> _bothMap(dynamic v3, dynamic v4) => {
      'v3': {
        'combined': _triName(v3.combined as TriState),
        'h': _axisMap(v3.horizontal),
        'v': _axisMap(v3.vertical),
      },
      'v4': {
        'combined': _triName(v4.combined as TriState),
        'h': _axisMap(v4.horizontal),
        'v': _axisMap(v4.vertical),
      },
    };

// ---- shared axis prep: fusion + MAD sigma + segment split ----------
// Verbatim mirror of the identical prefix of _analyzeAxis (v3) and
// _analyzeAxisV4 (v4).
class _Prep {
  final List<double?> pos;
  final List<double> weight;
  final List<int> validIdx;
  final double validFraction;
  final double sigma; // 0 when unmeasurable / insufficient
  final List<List<int>> segments;
  final double medianGapMs;
  final String fail; // '' | 'lowValid' | 'sigmaNull'
  const _Prep(this.pos, this.weight, this.validIdx, this.validFraction,
      this.sigma, this.segments, this.medianGapMs, this.fail);
}

_Prep _prep(List<FrameLandmarks> frames, bool horizontal) {
  final n = frames.length;
  final pos = List<double?>.filled(n, null);
  final weight = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = _eyeDispM(f.irisL, f.canthusLi, f.canthusLo, horizontal);
    final r = _eyeDispM(f.irisR, f.canthusRi, f.canthusRo, horizontal);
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
    return _Prep(pos, weight, validIdx, validFraction, 0, const [], 0,
        'lowValid');
  }
  final gapsMs = <double>[
    for (int k = 1; k < validIdx.length; k++)
      (frames[validIdx[k]].tMs - frames[validIdx[k - 1]].tMs).toDouble()
  ];
  final medianGapMs = gapsMs.isEmpty ? 0.0 : _med(gapsMs);
  final pairWindowMs = math.max(80.0, 1.6 * medianGapMs);
  final diffs = <double>[];
  for (int k = 1; k < validIdx.length; k++) {
    final a = validIdx[k - 1], b = validIdx[k];
    if (frames[b].tMs - frames[a].tMs <= pairWindowMs) {
      diffs.add(pos[b]! - pos[a]!);
    }
  }
  final sigmaEst = diffs.length >= 8 ? _sigFromDiffs(diffs) : null;
  if (sigmaEst == null) {
    return _Prep(pos, weight, validIdx, validFraction, 0, const [],
        medianGapMs, 'sigmaNull');
  }
  final sigma = math.max(sigmaEst, 0.004);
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
  return _Prep(
      pos, weight, validIdx, validFraction, sigma, segments, medianGapMs, '');
}

// Rolling-median detrend, +-1.25 s (identical in v3 and v4).
List<double> _detrend(List<double> t, List<double> p) {
  final m = p.length;
  final d = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= 1250) win.add(p[j]);
      if (t[j] - t[i] > 1.25) break;
    }
    d[i] = p[i] - _med(win);
  }
  return d;
}

double _wMean(List<double> t, List<double> d, List<double> w, int from,
    int to, double t0, double t1) {
  var sw = 0.0, sv = 0.0;
  for (int j = from; j < to; j++) {
    if (t[j] >= t0 && t[j] <= t1) {
      sw += w[j];
      sv += w[j] * d[j];
    }
  }
  return sw > 0 ? sv / sw : double.nan;
}

// ---- v4 step computation (fitSide extrapolation), parameterised by d -
// so the smoothing probe can re-run it on a smoothed detrended series.
({List<double> stepJump, List<double> stepShort}) _v4Steps(
    List<double> t, List<double> d, List<double> w) {
  final m = t.length;
  ({double interceptAtTi, double slope, bool valid}) fitSide(
      int from, int to, double winStart, double winEnd, double ti) {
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
    if (idxs.isEmpty || sw <= 0) return (interceptAtTi: 0, slope: 0, valid: false);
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
        final intercept = md - slope * mdt;
        return (interceptAtTi: intercept, slope: slope, valid: true);
      }
    }
    return (interceptAtTi: sd / sw, slope: 0.0, valid: true);
  }

  final stepJump = List<double>.filled(m, 0);
  final stepShort = List<double>.filled(m, 0);
  final preSlope = List<double>.filled(m, 0);
  final postSlope = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final leftFit = fitSide(0, i, t[i] - 0.180, t[i] - 0.015, t[i]);
    final rightFit = fitSide(i + 1, m, t[i] + 0.015, t[i] + 0.180, t[i]);
    if (!leftFit.valid || !rightFit.valid) continue;
    final bRaw = _wMean(t, d, w, 0, i, t[i] - 0.110, t[i] - 0.001);
    final aRaw = _wMean(t, d, w, i + 1, m, t[i] + 0.001, t[i] + 0.110);
    if (bRaw.isNaN || aRaw.isNaN) continue;
    final rawDiff = aRaw - bRaw;
    final extrapDiff = rightFit.interceptAtTi - leftFit.interceptAtTi;
    if (extrapDiff * rawDiff <= 0) {
      stepJump[i] = 0;
    } else {
      final capped = math.min(extrapDiff.abs(), 1.35 * rawDiff.abs());
      stepJump[i] = extrapDiff.sign * capped;
    }
    preSlope[i] = leftFit.slope;
    postSlope[i] = rightFit.slope;
    final bS = _wMean(t, d, w, 0, i, t[i] - 0.055, t[i] - 0.001);
    final aS = _wMean(t, d, w, i + 1, m, t[i] + 0.001, t[i] + 0.055);
    stepShort[i] = (bS.isNaN || aS.isNaN) ? 0 : aS - bS;
  }
  return (stepJump: stepJump, stepShort: stepShort);
}

// ---- v3 step computation (matched filter +-110 ms / +-55 ms) -------
({List<double> stepResp, List<double> stepShort}) _v3Steps(
    List<double> t, List<double> d, List<double> w) {
  final m = t.length;
  final stepResp = List<double>.filled(m, 0);
  final stepShort = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final before = _wMean(t, d, w, 0, i, t[i] - 0.110, t[i] - 0.001);
    final after = _wMean(t, d, w, i + 1, m, t[i] + 0.001, t[i] + 0.110);
    if (before.isNaN || after.isNaN) continue;
    stepResp[i] = after - before;
    final bS = _wMean(t, d, w, 0, i, t[i] - 0.055, t[i] - 0.001);
    final aS = _wMean(t, d, w, i + 1, m, t[i] + 0.001, t[i] + 0.055);
    stepShort[i] = (bS.isNaN || aS.isNaN) ? 0 : aS - bS;
  }
  return (stepResp: stepResp, stepShort: stepShort);
}

// v4 scanCandidates: concentration 0.50, no slack.
List<int> _scanV4(
    List<double> stepJump, List<double> stepShort, List<double> t, double floor) {
  final out = <int>[];
  final m = t.length;
  for (int i = 0; i < m; i++) {
    if (stepJump[i].abs() < floor) continue;
    final respShort = stepShort[i];
    if (respShort.abs() < 0.50 * stepJump[i].abs()) continue;
    if (respShort * stepJump[i] < 0) continue;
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

// v3 scanCandidates: concentration 0.55 with -0.005 slack.
List<int> _scanV3(
    List<double> stepResp, List<double> stepShort, List<double> t, double floor) {
  final out = <int>[];
  final m = t.length;
  for (int i = 0; i < m; i++) {
    if (stepResp[i].abs() < floor) continue;
    final respShort = stepShort[i];
    if (respShort.abs() < 0.55 * stepResp[i].abs() - 0.005) continue;
    if (respShort * stepResp[i] < 0) continue;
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

int _looseSameSign(List<int> candLoose, List<double> step) {
  if (candLoose.isEmpty) return 0;
  final lp = candLoose.where((i) => step[i] > 0).length;
  return math.max(lp, candLoose.length - lp);
}

// ---- Channel B mirror (identical code in v3 and v4, debug calls aside) --
// tryRange/evalFold/fold/foldScore transcribed from _judgeSegment (v3)
// / _judgeSegmentV4 (v4). Failure reasons follow the source's return
// points; the task's five named reasons are a subset -- the source has
// two more (boundary guard, no 2x persistence) plus 'range too narrow'.
class _BCtx {
  final List<double> t, d, w;
  final double sigma, durSec;
  final int looseSameSign;
  late final double dt;
  late final List<double> dd;
  late final double varSum;
  _BCtx(this.t, this.d, this.w, this.sigma, this.durSec, this.looseSameSign) {
    final gaps = [for (int i = 1; i < t.length; i++) t[i] - t[i - 1]]..sort();
    dt = gaps[gaps.length ~/ 2];
    final mean = d.reduce((a, b) => a + b) / d.length;
    dd = [for (final v in d) v - mean];
    varSum = dd.fold(0.0, (s, v) => s + v * v);
  }

  double acf(int lag) {
    double s = 0;
    for (int i = 0; i + lag < t.length; i++) {
      s += dd[i] * dd[i + lag];
    }
    return s / varSum;
  }

  List<double> fold(double period, int bins) {
    final binSum = List<double>.filled(bins, 0);
    final binCnt = List<int>.filled(bins, 0);
    final binW = List<double>.filled(bins, 0);
    for (int i = 0; i < t.length; i++) {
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

  Map<String, dynamic> evalFold(double period) {
    final bn = math.max(4, math.min(24, (period / dt).round()));
    final pr = fold(period, bn);
    final samplesPerBin = t.length / bn;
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
      return {
        'ok': false, 'step': step, 'stepThresh': stepThresh, 'slowSlope': 0.0,
        'cycles': 0, 'secondStep': false, 'conc': 0.0, 'concOk': false,
        'lsOk': false, 'lsSlope': 0.0, 'bn': bn, 'binNoise': binNoise,
        'stepBin': stepBin, 'failStage': 'step<stepThresh',
      };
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
    return {
      'ok': ok, 'step': step, 'stepThresh': stepThresh, 'slowSlope': slow,
      'cycles': (durSec / period).floor(), 'secondStep': secondStep,
      'conc': conc, 'concOk': concOk, 'lsOk': lsOk, 'lsSlope': lsSlope,
      'bn': bn, 'binNoise': binNoise, 'stepBin': stepBin,
      'failStage': ok ? 'ok' : 'concOk&lsOk both false',
    };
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

  // One tryRange attempt. Always returns a detail map; 'verdict' true
  // iff the source's tryRange would return a _SegResult (non-null).
  Map<String, dynamic> tryRange(int lagMin, int lagMax, String rangeName) {
    final base = <String, dynamic>{
      'range': rangeName, 'lagMin': lagMin, 'lagMax': lagMax,
      'verdict': false, 'failReason': null, 'bestLag': -1, 'bestR': 0.0,
      'lagStar': -1, 'periodSec': null, 'eval': null, 'evalHalf': null,
      'offMax': null, 'cycles': 0,
    };
    if (lagMax <= lagMin + 2) {
      base['failReason'] = 'range too narrow';
      return base;
    }
    var bestLag = -1;
    var bestR = 0.0;
    for (int lag = lagMin; lag <= lagMax; lag++) {
      final r = acf(lag);
      if (r > bestR) {
        bestR = r;
        bestLag = lag;
      }
    }
    base['bestLag'] = bestLag;
    base['bestR'] = bestR;
    if (bestLag < 0 || bestR < 0.15) {
      base['failReason'] = 'bestR<0.15';
      return base;
    }
    var lagStar = bestLag;
    for (int lag = lagMin; lag <= lagMax; lag++) {
      if (acf(lag) >= 0.8 * bestR) {
        lagStar = lag;
        break;
      }
    }
    base['lagStar'] = lagStar;
    if (lagStar <= lagMin + 1) {
      final strictPeak =
          lagStar + 1 <= lagMax && acf(lagStar) > acf(lagStar + 1) + 0.05;
      final aboveBoundary =
          lagStar > lagMin && acf(lagStar) > acf(lagMin) + 0.05;
      if (!strictPeak && !aboveBoundary) {
        base['failReason'] = 'boundary guard';
        return base;
      }
    }
    if (2 * lagStar <= lagMax && acf(2 * lagStar) < 0.35 * bestR) {
      base['failReason'] = 'no 2x persistence';
      return base;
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
    base['eval'] = ev;
    if (!ev['ok'] && ev['secondStep']) {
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
      base['evalHalf'] = {'periodSec': half, ...ev2};
      if (ev2['ok']) {
        periodSec = half;
        ev = ev2;
        base['eval'] = ev2;
      }
    }
    base['periodSec'] = periodSec;
    if (ev['ok']) {
      var maxOff = 0.0;
      for (final f in [0.83, 1.19, 1.47]) {
        final off = evalFold(periodSec * f);
        if (off['step'].abs() > maxOff) maxOff = off['step'].abs();
      }
      base['offMax'] = maxOff;
      if (ev['step'].abs() < 1.8 * maxOff) {
        base['failReason'] = 'off-period 1.8x rejection';
        return base;
      }
    }
    if (!ev['ok'] || ev['cycles'] < 6) {
      base['failReason'] =
          !ev['ok'] ? (ev['failStage'] as String) : 'cycles<6';
      base['cycles'] = ev['cycles'];
      return base;
    }
    base['verdict'] = true;
    base['failReason'] = 'ok';
    base['cycles'] = ev['cycles'];
    base['step'] = ev['step'];
    base['slowSlope'] = ev['slowSlope'];
    base['fastPos'] = ev['step'] > 0 ? ev['cycles'] : 0;
    base['fastNeg'] = ev['step'] < 0 ? ev['cycles'] : 0;
    return base;
  }
}

// Runs Channel B exactly as the sources do (classic range, then the
// extended range only when classic yields no verdict). Returns a map
// with 'ran', 'attempts', 'verdict' and, on success, beats/slowSlope.
Map<String, dynamic> _mirrorChannelB(List<double> t, List<double> d,
    List<double> w, double sigma, double durSec, int looseSameSign) {
  if (durSec < 6) {
    return {
      'ran': false, 'earlyFail': 'durSec<6', 'attempts': [], 'verdict': false,
      'beats': 0, 'beatsHigh': looseSameSign, 'slowSlope': null,
      'fastPos': 0, 'fastNeg': 0,
    };
  }
  final m = t.length;
  final ctx = _BCtx(t, d, w, sigma, durSec, looseSameSign);
  if (ctx.varSum < 1e-12) {
    return {
      'ran': false, 'earlyFail': 'varSum<1e-12', 'attempts': [],
      'verdict': false, 'beats': 0, 'beatsHigh': looseSameSign,
      'slowSlope': null, 'fastPos': 0, 'fastNeg': 0,
    };
  }
  final lagMin = math.max(2, (0.15 / ctx.dt).ceil());
  final classicHi = math.min(m ~/ 3, (1.0 / ctx.dt).floor());
  final extHi = math.min(m ~/ 3, (2.0 / ctx.dt).floor());
  final attempts = <Map<String, dynamic>>[];
  final classic = ctx.tryRange(lagMin, classicHi, 'classic');
  attempts.add(classic);
  Map<String, dynamic>? winner;
  if (classic['verdict']) {
    winner = classic;
  } else if (extHi > classicHi) {
    final ext =
        ctx.tryRange(math.max(lagMin, classicHi + 1), extHi, 'extended');
    attempts.add(ext);
    if (ext['verdict']) winner = ext;
  }
  if (winner == null) {
    return {
      'ran': true, 'earlyFail': null, 'attempts': attempts, 'verdict': false,
      'beats': 0, 'beatsHigh': looseSameSign, 'slowSlope': null,
      'fastPos': 0, 'fastNeg': 0,
    };
  }
  final cycles = winner['cycles'] as int;
  return {
    'ran': true, 'earlyFail': null, 'attempts': attempts, 'verdict': true,
    'beats': cycles, 'beatsHigh': math.max(cycles, looseSameSign),
    'slowSlope': winner['slowSlope'], 'fastPos': winner['fastPos'],
    'fastNeg': winner['fastNeg'], 'range': winner['range'],
    'periodSec': winner['periodSec'], 'step': winner['step'],
  };
}

// ---- v4 segment mirror (Stage 7-9A + Channel B fallback) ------------
Map<String, dynamic> _mirrorSegV4(List<FrameLandmarks> frames,
    List<int> seg, List<double?> pos, List<double> weight, double sigma,
    int segIndex) {
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];
  final d = _detrend(t, p);
  final durSec = t.last - t.first;
  final gapsSeg = [for (int i = 1; i < m; i++) (t[i] - t[i - 1]) * 1000.0];
  final medGapSeg = gapsSeg.isEmpty ? 0.0 : _med(gapsSeg);
  final stepFloor = math.max(2.8 * sigma, 0.014);
  final looseFloor = math.max(2.0 * sigma, 0.010);
  final steps = _v4Steps(t, d, w);
  final stepJump = steps.stepJump;
  final stepShort = steps.stepShort;

  final nRawPeaks =
      stepJump.where((v) => v.abs() >= stepFloor).length;
  final nRawLoose =
      stepJump.where((v) => v.abs() >= looseFloor).length;
  final cand = _scanV4(stepJump, stepShort, t, stepFloor);
  final candLoose = _scanV4(stepJump, stepShort, t, looseFloor);
  final looseSameSign = _looseSameSign(candLoose, stepJump);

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

  final verifiedBeatSet = <int>{};
  final slowSlopes = <double>[];
  int validIntervals = 0;
  int totalSameSignIntervals = 0;
  int slopePassIntervals = 0;
  final intervals = <Map<String, dynamic>>[];
  final slopeAbsList = <double>[];
  final vFastList = <double>[];
  final fsvrList = <double>[];
  for (int k = 0; k + 1 < localCoherentBeats.length; k++) {
    final a = localCoherentBeats[k];
    final b = localCoherentBeats[k + 1];
    final signA = stepJump[a] > 0 ? 1 : -1;
    final signB = stepJump[b] > 0 ? 1 : -1;
    if (signA != signB) continue;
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
    final slopePass =
        slope * signA < 0 && slope.abs() >= math.max(1.5 * slopeNoise, 0.02);
    slopeAbsList.add(slope.abs());
    double? vFast, fsvr;
    var fsvrPass = false;
    if (slopePass) {
      slopePassIntervals++;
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
      vFast = stepJump[a].abs() / dtFast;
      fsvr = vFast / slope.abs();
      vFastList.add(vFast);
      fsvrList.add(fsvr);
      if (fsvr >= 2.5) {
        fsvrPass = true;
        validIntervals++;
        verifiedBeatSet.add(a);
        verifiedBeatSet.add(b);
        slowSlopes.add(slope);
      }
    }
    intervals.add({
      'aIdx': a, 'bIdx': b, 'aT': t[a], 'bT': t[b], 'gapSec': gapSec,
      'slope': slope, 'slopeNoise': slopeNoise, 'slopePass': slopePass,
      'vFast': vFast, 'fsvr': fsvr, 'fsvrPass': fsvrPass,
    });
  }
  final verifiedBeats = verifiedBeatSet.toList()..sort();
  final verifyRate = totalSameSignIntervals == 0
      ? 0.0
      : validIntervals / totalSameSignIntervals;
  final suspectedA = verifiedBeats.length >= 3 && verifyRate >= 0.60;
  final aLine = 'A_v4 cand=${cand.length} coh=${localCoherentBeats.length} '
      'verBeats=${verifiedBeats.length} validInt=$validIntervals/$totalSameSignIntervals '
      'suspectedA=$suspectedA';

  // Per-verified-beat table: interval slope / vFast / FSVR belong to the
  // verifying interval; vFast/fsvr are computed around that interval's
  // 'a' beat in the source, so record whose beat they belong to.
  final verifiedBeatRows = <Map<String, dynamic>>[];
  for (final bi in verifiedBeats) {
    Map<String, dynamic>? iv;
    String role = 'b';
    for (final it in intervals) {
      if (it['fsvrPass'] == true && it['aIdx'] == bi) {
        iv = it;
        role = 'a';
        break;
      }
    }
    iv ??= intervals.firstWhere(
        (it) => it['fsvrPass'] == true && it['bIdx'] == bi);
    verifiedBeatRows.add({
      'idx': bi, 't': t[bi], 'stepJump': stepJump[bi], 'role': role,
      'intervalAT': iv['aT'], 'intervalBT': iv['bT'],
      'intervalSlope': iv['slope'], 'vFast': iv['vFast'],
      'fsvr': iv['fsvr'], 'vFastOfT': iv['aT'],
    });
  }

  String channel;
  int beats, beatsHigh, fastPos = 0, fastNeg = 0;
  double? slowSlope;
  Map<String, dynamic> channelB;
  if (suspectedA) {
    channel = 'A';
    beats = verifiedBeats.length;
    beatsHigh = math.max(verifiedBeats.length, looseSameSign);
    slowSlope = slowSlopes.isEmpty ? null : _med(slowSlopes);
    for (final bi in verifiedBeats) {
      if (stepJump[bi] > 0) {
        fastPos++;
      } else {
        fastNeg++;
      }
    }
    channelB = {'ran': false, 'reason': 'A suspected'};
  } else {
    final bRes = _mirrorChannelB(t, d, w, sigma, durSec, looseSameSign);
    channelB = bRes;
    if (bRes['verdict'] == true) {
      channel = 'B';
      beats = bRes['beats'] as int;
      beatsHigh = bRes['beatsHigh'] as int;
      slowSlope = bRes['slowSlope'] as double?;
      fastPos = bRes['fastPos'] as int;
      fastNeg = bRes['fastNeg'] as int;
    } else {
      channel = 'none';
      beats = 0;
      beatsHigh = looseSameSign;
      slowSlope = null;
    }
  }
  final suspected = channel != 'none';
  return {
    'segIndex': segIndex, 'nFrames': m, 'durSec': durSec,
    'tStart': t.first, 'tEnd': t.last,
    'validFpsSpan': (m - 1) / durSec,
    'validFpsMedian': medGapSeg > 0 ? 1000.0 / medGapSeg : 0.0,
    'medianGapMs': medGapSeg, 'sigma': sigma,
    'dIqr': _pct(d, 0.75) - _pct(d, 0.25),
    'dP5': _pct(d, 0.05), 'dP95': _pct(d, 0.95),
    'dPtpP5P95': _pct(d, 0.95) - _pct(d, 0.05),
    'stepFloor': stepFloor, 'looseFloor': looseFloor,
    'nRawPeaks': nRawPeaks, 'nRawLoose': nRawLoose,
    'candCount': cand.length,
    'cand': [
      for (final i in cand)
        {
          'idx': i,
          't': t[i],
          'stepJump': stepJump[i],
          'stepShort': stepShort[i]
        }
    ],
    'candLooseCount': candLoose.length, 'looseSameSign': looseSameSign,
    'cohCount': localCoherentBeats.length,
    'cohBeats': [
      for (final i in localCoherentBeats)
        {'idx': i, 't': t[i], 'stepJump': stepJump[i]}
    ],
    'totalSameSignIntervals': totalSameSignIntervals,
    'slopePassIntervals': slopePassIntervals,
    'validIntervals': validIntervals, 'verifyRate': verifyRate,
    'medianAbsSlope': slopeAbsList.isEmpty ? null : _med(slopeAbsList),
    'medianVFast': vFastList.isEmpty ? null : _med(vFastList),
    'medianFsvr': fsvrList.isEmpty ? null : _med(fsvrList),
    'intervals': intervals,
    'verifiedBeats': verifiedBeatRows,
    'verifiedBeatCount': verifiedBeats.length,
    'suspectedA': suspectedA, 'aLine': aLine,
    'channel': channel, 'beats': beats, 'beatsHigh': beatsHigh,
    'slowSlope': slowSlope, 'fastPos': fastPos, 'fastNeg': fastNeg,
    'suspected': suspected, 'channelB': channelB,
  };
}

// ---- v3 Channel A segment mirror --------------------------------------
Map<String, dynamic> _mirrorSegV3A(List<FrameLandmarks> frames,
    List<int> seg, List<double?> pos, List<double> weight, double sigma,
    int segIndex) {
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];
  final d = _detrend(t, p);
  final durSec = t.last - t.first;
  final steps = _v3Steps(t, d, w);
  final stepResp = steps.stepResp;
  final stepShort = steps.stepShort;
  final stepFloor = math.max(2.8 * sigma, 0.014);
  final looseFloor = math.max(2.0 * sigma, 0.010);
  final nRawPeaks =
      stepResp.where((v) => v.abs() >= stepFloor).length;
  final cand = _scanV3(stepResp, stepShort, t, stepFloor);
  final candLoose = _scanV3(stepResp, stepShort, t, looseFloor);
  final looseSameSign = _looseSameSign(candLoose, stepResp);
  final posSteps = cand.where((i) => stepResp[i] > 0).length;
  final negSteps = cand.length - posSteps;
  final stepSign = posSteps >= negSteps ? 1 : -1;
  final consistency =
      cand.isEmpty ? 0.0 : math.max(posSteps, negSteps) / cand.length;
  final beats = consistency >= 0.8
      ? cand.where((i) => (stepResp[i] > 0 ? 1 : -1) == stepSign).toList()
      : <int>[];
  int verified = 0;
  final slowSlopes = <double>[];
  final intervals = <Map<String, dynamic>>[];
  for (int k = 0; k + 1 < beats.length; k++) {
    final a = beats[k], b = beats[k + 1];
    final idx = [
      for (int i = a; i <= b; i++)
        if (t[i] - t[a] > 0.06 && t[b] - t[i] > 0.02) i
    ];
    if (idx.length < 4) continue;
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
    final pass = slope * stepSign < 0 &&
        slope.abs() >= math.max(1.5 * slopeNoise, 0.02);
    if (pass) {
      verified++;
      slowSlopes.add(slope);
    }
    intervals.add({
      'aIdx': a, 'bIdx': b, 'aT': t[a], 'bT': t[b], 'slope': slope,
      'slopeNoise': slopeNoise, 'pass': pass,
    });
  }
  final nIntervals = beats.length - 1;
  final verifyRate = nIntervals == 0 ? 0.0 : verified / nIntervals;
  final suspectedA = beats.length >= 3 && verifyRate >= 0.6;
  final aLine = 'A cand=${cand.length} beats=${beats.length} '
      'cons=${consistency.toStringAsFixed(2)} verified=$verified/$nIntervals '
      'suspectedA=$suspectedA';
  return {
    'segIndex': segIndex, 'nFrames': m, 'durSec': durSec,
    'tStart': t.first, 'tEnd': t.last, 'sigma': sigma,
    'stepFloor': stepFloor, 'looseFloor': looseFloor,
    'nRawPeaks': nRawPeaks, 'candCount': cand.length,
    'cand': [
      for (final i in cand) {'idx': i, 't': t[i], 'stepResp': stepResp[i]}
    ],
    'candLooseCount': candLoose.length, 'looseSameSign': looseSameSign,
    'consistency': consistency, 'stepSign': stepSign,
    'beats': [
      for (final i in beats) {'idx': i, 't': t[i], 'stepResp': stepResp[i]}
    ],
    'beatCount': beats.length, 'intervals': intervals,
    'verified': verified, 'nIntervals': nIntervals,
    'verifyRate': verifyRate, 'suspectedA': suspectedA, 'aLine': aLine,
    'slowSlopes': slowSlopes,
  };
}

// ---- axis mirrors (full detector + Channel-A-alone) --------------------
Map<String, dynamic> _mirrorAxisV4(
    List<FrameLandmarks> frames, bool horizontal) {
  final prep = _prep(frames, horizontal);
  Map<String, dynamic> axis(String tri, int beats, int beatsHigh,
      String? dir, double? slowV, double sigma, bool judgedAny,
      List<Map<String, dynamic>> segs, Map<String, dynamic> aAlone) {
    return {
      'tri': tri, 'beats': beats, 'beatsHigh': beatsHigh, 'dir': dir,
      'slowV': slowV, 'sigma': sigma, 'validFrac': prep.validFraction,
      'judgedAny': judgedAny, 'segments': segs, 'aAlone': aAlone,
    };
  }

  if (prep.fail.isNotEmpty) {
    return axis('insufficientQuality', 0, 0, null, null, 0, false, const [],
        {'tri': 'insufficientQuality', 'beats': 0, 'dir': null,
         'slowV': null, 'suspectedSec': 0.0});
  }
  final sigma = prep.sigma;
  int totalBeats = 0, totalBeatsHigh = 0;
  double suspectedSec = 0;
  final slowSlopesAll = <double>[];
  int fastPos = 0, fastNeg = 0;
  var judgedAny = false;
  int totalBeatsA = 0;
  double suspectedSecA = 0;
  int fastPosA = 0, fastNegA = 0;
  final slowSlopesA = <double>[];
  final segs = <Map<String, dynamic>>[];
  var segIndex = 0;
  for (final seg in prep.segments) {
    if (seg.length < 10) continue;
    final durSec =
        (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
    if (durSec < 2.0) continue;
    judgedAny = true;
    final res =
        _mirrorSegV4(frames, seg, prep.pos, prep.weight, sigma, segIndex++);
    segs.add(res);
    totalBeats += res['beats'] as int;
    totalBeatsHigh += res['beatsHigh'] as int;
    if (res['slowSlope'] != null) {
      slowSlopesAll.add(res['slowSlope'] as double);
    }
    if (res['suspected'] == true) {
      suspectedSec += durSec;
      fastPos += res['fastPos'] as int;
      fastNeg += res['fastNeg'] as int;
    }
    if (res['suspectedA'] == true) {
      totalBeatsA += res['verifiedBeatCount'] as int;
      suspectedSecA += durSec;
      for (final vb
          in res['verifiedBeats'] as List<Map<String, dynamic>>) {
        if ((vb['stepJump'] as double) > 0) {
          fastPosA++;
        } else {
          fastNegA++;
        }
      }
      if (res['slowSlope'] != null) {
        slowSlopesA.add(res['slowSlope'] as double);
      }
    }
  }
  if (!judgedAny) {
    return axis('insufficientQuality', 0, 0, null, null, sigma, false, segs,
        {'tri': 'insufficientQuality', 'beats': 0, 'dir': null,
         'slowV': null, 'suspectedSec': 0.0});
  }
  final suspected = suspectedSec >= 2.0 && totalBeats >= 3;
  String? dir;
  double? slowV;
  String tri;
  if (!suspected) {
    tri = prep.validFraction >= 0.6 ? 'notSeen' : 'insufficientQuality';
  } else {
    tri = 'suspectedNystagmus';
    final fastSign = fastPos >= fastNeg ? 1 : -1;
    dir = horizontal
        ? (fastSign > 0 ? 'right' : 'left')
        : (fastSign > 0 ? 'down' : 'up');
    slowV = slowSlopesAll.isEmpty ? null : _med(slowSlopesAll);
  }
  final suspectedAAxis = suspectedSecA >= 2.0 && totalBeatsA >= 3;
  String triA;
  String? dirA;
  double? slowVA;
  if (!suspectedAAxis) {
    triA = prep.validFraction >= 0.6 ? 'notSeen' : 'insufficientQuality';
    dirA = null;
    slowVA = null;
  } else {
    triA = 'suspectedNystagmus';
    final fastSignA = fastPosA >= fastNegA ? 1 : -1;
    dirA = horizontal
        ? (fastSignA > 0 ? 'right' : 'left')
        : (fastSignA > 0 ? 'down' : 'up');
    slowVA = slowSlopesA.isEmpty ? null : _med(slowSlopesA);
  }
  return axis(tri, totalBeats, totalBeatsHigh, dir, slowV, sigma, judgedAny,
      segs, {
        'tri': triA, 'beats': totalBeatsA, 'dir': dirA, 'slowV': slowVA,
        'suspectedSec': suspectedSecA,
      });
}

Map<String, dynamic> _mirrorAxisV3(
    List<FrameLandmarks> frames, bool horizontal) {
  final prep = _prep(frames, horizontal);
  Map<String, dynamic> axis(String tri, int beats, int beatsHigh,
      String? dir, double? slowV, double sigma, bool judgedAny,
      List<Map<String, dynamic>> segs, Map<String, dynamic> aAlone) {
    return {
      'tri': tri, 'beats': beats, 'beatsHigh': beatsHigh, 'dir': dir,
      'slowV': slowV, 'sigma': sigma, 'validFrac': prep.validFraction,
      'judgedAny': judgedAny, 'segments': segs, 'aAlone': aAlone,
    };
  }

  if (prep.fail.isNotEmpty) {
    return axis('insufficientQuality', 0, 0, null, null, 0, false, const [],
        {'tri': 'insufficientQuality', 'beats': 0, 'dir': null,
         'slowV': null, 'suspectedSec': 0.0});
  }
  final sigma = prep.sigma;
  int totalBeats = 0, totalBeatsHigh = 0;
  double suspectedSec = 0;
  final slowSlopesAll = <double>[];
  int fastPos = 0, fastNeg = 0;
  var judgedAny = false;
  int totalBeatsA = 0;
  double suspectedSecA = 0;
  int fastPosA = 0, fastNegA = 0;
  final slowSlopesA = <double>[];
  final segs = <Map<String, dynamic>>[];
  var segIndex = 0;
  for (final seg in prep.segments) {
    if (seg.length < 10) continue;
    final durSec =
        (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
    if (durSec < 2.0) continue;
    judgedAny = true;
    final resA =
        _mirrorSegV3A(frames, seg, prep.pos, prep.weight, sigma, segIndex);
    // Full v3 segment verdict: A first, else Channel B on the same d.
    final t = [for (final i in seg) frames[i].tMs / 1000.0];
    final p = [for (final i in seg) prep.pos[i]!];
    final w = [for (final i in seg) prep.weight[i]];
    final d = _detrend(t, p);
    final looseSameSign = resA['looseSameSign'] as int;
    String channel;
    int beats, beatsHigh;
    double? slowSlope;
    int fp = 0, fn = 0;
    Map<String, dynamic> channelB;
    final segSlowSlopes =
        (resA['slowSlopes'] as List<double>);
    if (resA['suspectedA'] == true) {
      channel = 'A';
      beats = resA['beatCount'] as int;
      beatsHigh = math.max(beats, looseSameSign);
      slowSlope =
          segSlowSlopes.isEmpty ? null : _med(segSlowSlopes);
      fp = (resA['stepSign'] as int) > 0 ? beats : 0;
      fn = (resA['stepSign'] as int) < 0 ? beats : 0;
      channelB = {'ran': false, 'reason': 'A suspected'};
    } else {
      final bRes = _mirrorChannelB(t, d, w, sigma, durSec, looseSameSign);
      channelB = bRes;
      if (bRes['verdict'] == true) {
        channel = 'B';
        beats = bRes['beats'] as int;
        beatsHigh = bRes['beatsHigh'] as int;
        slowSlope = bRes['slowSlope'] as double?;
        fp = bRes['fastPos'] as int;
        fn = bRes['fastNeg'] as int;
      } else {
        channel = 'none';
        beats = 0;
        beatsHigh = looseSameSign;
        slowSlope = null;
      }
    }
    final suspected = channel != 'none';
    final segMap = <String, dynamic>{
      ...resA,
      'channel': channel, 'beats': beats, 'beatsHigh': beatsHigh,
      'slowSlope': slowSlope, 'fastPos': fp, 'fastNeg': fn,
      'suspected': suspected, 'channelB': channelB,
    };
    segs.add(segMap);
    segIndex++;
    totalBeats += beats;
    totalBeatsHigh += beatsHigh;
    if (slowSlope != null) slowSlopesAll.add(slowSlope);
    if (suspected) {
      suspectedSec += durSec;
      fastPos += fp;
      fastNeg += fn;
    }
    if (resA['suspectedA'] == true) {
      totalBeatsA += resA['beatCount'] as int;
      suspectedSecA += durSec;
      if ((resA['stepSign'] as int) > 0) {
        fastPosA += resA['beatCount'] as int;
      } else {
        fastNegA += resA['beatCount'] as int;
      }
      if (slowSlope != null) slowSlopesA.add(slowSlope);
    }
  }
  if (!judgedAny) {
    return axis('insufficientQuality', 0, 0, null, null, sigma, false, segs,
        {'tri': 'insufficientQuality', 'beats': 0, 'dir': null,
         'slowV': null, 'suspectedSec': 0.0});
  }
  final suspected = suspectedSec >= 2.0 && totalBeats >= 3;
  String? dir;
  double? slowV;
  String tri;
  if (!suspected) {
    tri = prep.validFraction >= 0.6 ? 'notSeen' : 'insufficientQuality';
  } else {
    tri = 'suspectedNystagmus';
    final fastSign = fastPos >= fastNeg ? 1 : -1;
    dir = horizontal
        ? (fastSign > 0 ? 'right' : 'left')
        : (fastSign > 0 ? 'down' : 'up');
    slowV = slowSlopesAll.isEmpty ? null : _med(slowSlopesAll);
  }
  final suspectedAAxis = suspectedSecA >= 2.0 && totalBeatsA >= 3;
  String triA;
  String? dirA;
  double? slowVA;
  if (!suspectedAAxis) {
    triA = prep.validFraction >= 0.6 ? 'notSeen' : 'insufficientQuality';
    dirA = null;
    slowVA = null;
  } else {
    triA = 'suspectedNystagmus';
    final fastSignA = fastPosA >= fastNegA ? 1 : -1;
    dirA = horizontal
        ? (fastSignA > 0 ? 'right' : 'left')
        : (fastSignA > 0 ? 'down' : 'up');
    slowVA = slowSlopesA.isEmpty ? null : _med(slowSlopesA);
  }
  return axis(tri, totalBeats, totalBeatsHigh, dir, slowV, sigma, judgedAny,
      segs, {
        'tri': triA, 'beats': totalBeatsA, 'dir': dirA, 'slowV': slowVA,
        'suspectedSec': suspectedSecA,
      });
}

String _combinedTri(String hTri, String vTri) {
  if (hTri == 'suspectedNystagmus' || vTri == 'suspectedNystagmus') {
    return 'suspectedNystagmus';
  }
  if (hTri == 'insufficientQuality' && vTri == 'insufficientQuality') {
    return 'insufficientQuality';
  }
  return 'notSeen';
}

// Full-detector mirror (both versions) + fidelity diff vs the real
// analyzeIrisSeriesV3 / analyzeIrisSeriesV4 results.
Map<String, dynamic> _mirrorBoth(List<FrameLandmarks> frames,
    WaveformResultV3 real3, WaveformResultV4 real4) {
  final m3h = _mirrorAxisV3(frames, true);
  final m3v = _mirrorAxisV3(frames, false);
  final m4h = _mirrorAxisV4(frames, true);
  final m4v = _mirrorAxisV4(frames, false);
  final diffs = <String>[];
  void cmpAxis(String ver, String ax, AxisVerdict real,
      Map<String, dynamic> mir) {
    if (_triName(real.triState) != mir['tri']) {
      diffs.add('$ver/$ax tri real=${_triName(real.triState)} mir=${mir['tri']}');
    }
    if (real.beatCount != mir['beats']) {
      diffs.add('$ver/$ax beats real=${real.beatCount} mir=${mir['beats']}');
    }
    if (real.beatCountHigh != mir['beatsHigh']) {
      diffs.add(
          '$ver/$ax beatsHigh real=${real.beatCountHigh} mir=${mir['beatsHigh']}');
    }
    if (real.fastPhaseDirection != mir['dir']) {
      diffs.add('$ver/$ax dir real=${real.fastPhaseDirection} mir=${mir['dir']}');
    }
    final rs = real.slowPhaseVelocity, ms = mir['slowV'] as double?;
    if ((rs == null) != (ms == null) ||
        (rs != null && ms != null && (rs - ms).abs() > 1e-9)) {
      diffs.add('$ver/$ax slowV real=$rs mir=$ms');
    }
    if ((real.noiseSigmaU - (mir['sigma'] as double)).abs() > 1e-9) {
      diffs.add(
          '$ver/$ax sigma real=${real.noiseSigmaU} mir=${mir['sigma']}');
    }
    if ((real.validFraction - (mir['validFrac'] as double)).abs() > 1e-12) {
      diffs.add(
          '$ver/$ax validFrac real=${real.validFraction} mir=${mir['validFrac']}');
    }
  }

  cmpAxis('v3', 'H', real3.horizontal, m3h);
  cmpAxis('v3', 'V', real3.vertical, m3v);
  cmpAxis('v4', 'H', real4.horizontal, m4h);
  cmpAxis('v4', 'V', real4.vertical, m4v);
  final mirComb3 = _combinedTri(m3h['tri'], m3v['tri']);
  final mirComb4 = _combinedTri(m4h['tri'], m4v['tri']);
  if (_triName(real3.combined) != mirComb3) {
    diffs.add('v3/combined real=${_triName(real3.combined)} mir=$mirComb3');
  }
  if (_triName(real4.combined) != mirComb4) {
    diffs.add('v4/combined real=${_triName(real4.combined)} mir=$mirComb4');
  }
  return {
    'v3': {
      'h': m3h, 'v': m3v, 'combined': mirComb3,
      'aAloneCombined': _combinedTri(
          (m3h['aAlone'] as Map)['tri'], (m3v['aAlone'] as Map)['tri']),
    },
    'v4': {
      'h': m4h, 'v': m4v, 'combined': mirComb4,
      'aAloneCombined': _combinedTri(
          (m4h['aAlone'] as Map)['tri'], (m4v['aAlone'] as Map)['tri']),
    },
    'fidelityDiffs': diffs,
    'fidelityPass': diffs.isEmpty,
  };
}

// ---- statistics-only smoothing probe (Task 1 item 4) ------------------
// Counterfactual ONLY: smooth the detrended series d, re-estimate sigma
// from consecutive diffs of the smoothed d (same MAD estimator), and
// re-run the v4 step computation + loose-floor scan on the smoothed d.
// Definitions (recorded in the JSON):
//   med3: 3-point running median; endpoints use the 2 available values.
//   avg3: 3-point moving average; endpoints use the 2 available values.
//   sigmaS: _sigFromDiffs over consecutive diffs of the smoothed d.
//   SNR pool: |stepJump|/sigmaS over all loose-floor candidates
//     (scanCandidates at looseFloorS = max(2*sigmaS, 0.010)).
//   'raw' variant: same pipeline on the unsmoothed d, for comparison.
// Returns per-axis pooled percentiles + per-segment detail.
Map<String, dynamic> _smoothProbeAxis(
    List<FrameLandmarks> frames, bool horizontal) {
  final prep = _prep(frames, horizontal);
  final variants = ['raw', 'med3', 'avg3'];
  final pooledSnr = <String, List<double>>{
    for (final v in variants) v: <double>[],
  };
  final pooledSigma = <String, List<double>>{
    for (final v in variants) v: <double>[],
  };
  final pooledCand = <String, int>{for (final v in variants) v: 0};
  final segRows = <Map<String, dynamic>>[];
  if (prep.fail.isEmpty) {
    for (final seg in prep.segments) {
      if (seg.length < 10) continue;
      final durSec =
          (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
      if (durSec < 2.0) continue;
      final t = [for (final i in seg) frames[i].tMs / 1000.0];
      final p = [for (final i in seg) prep.pos[i]!];
      final w = [for (final i in seg) prep.weight[i]];
      final d = _detrend(t, p);
      final m = d.length;
      final dMed3 = List<double>.generate(m, (i) {
        final lo = i > 0 ? d[i - 1] : d[i];
        final hi = i < m - 1 ? d[i + 1] : d[i];
        final vals = [lo, d[i], hi]..sort();
        return vals[1];
      });
      final dAvg3 = List<double>.generate(m, (i) {
        var s = d[i];
        var c = 1;
        if (i > 0) {
          s += d[i - 1];
          c++;
        }
        if (i < m - 1) {
          s += d[i + 1];
          c++;
        }
        return s / c;
      });
      final dByVariant = {'raw': d, 'med3': dMed3, 'avg3': dAvg3};
      final row = <String, dynamic>{
        'durSec': durSec, 'nFrames': m, 'variants': <String, dynamic>{},
      };
      for (final v in variants) {
        final dS = dByVariant[v]!;
        final diffsS = [
          for (int i = 1; i < m; i++) dS[i] - dS[i - 1]
        ];
        final sigmaS = _sigFromDiffs(diffsS);
        if (sigmaS == null) {
          (row['variants'] as Map<String, dynamic>)[v] = {
            'sigmaS': null, 'nCand': 0, 'snr': [],
          };
          continue;
        }
        final steps = _v4Steps(t, dS, w);
        final looseFloorS = math.max(2.0 * sigmaS, 0.010);
        final cand =
            _scanV4(steps.stepJump, steps.stepShort, t, looseFloorS);
        final snrs = [
          for (final i in cand) steps.stepJump[i].abs() / sigmaS
        ];
        pooledSnr[v]!.addAll(snrs);
        pooledSigma[v]!.add(sigmaS);
        pooledCand[v] = pooledCand[v]! + cand.length;
        (row['variants'] as Map<String, dynamic>)[v] = {
          'sigmaS': sigmaS, 'looseFloorS': looseFloorS,
          'nCand': cand.length, 'snr': snrs,
        };
      }
      segRows.add(row);
    }
  }
  Map<String, dynamic> pool(String v) {
    final snrs = pooledSnr[v]!;
    final sigs = pooledSigma[v]!;
    return {
      'nCand': pooledCand[v],
      'snrP50': snrs.isEmpty ? null : _pct(snrs, 0.50),
      'snrP75': snrs.isEmpty ? null : _pct(snrs, 0.75),
      'snrP90': snrs.isEmpty ? null : _pct(snrs, 0.90),
      'snrMax': snrs.isEmpty ? null : snrs.reduce(math.max),
      'sigmaSmedian': sigs.isEmpty ? null : _med(sigs),
      'sigmaSmin': sigs.isEmpty ? null : sigs.reduce(math.min),
      'sigmaSmax': sigs.isEmpty ? null : sigs.reduce(math.max),
    };
  }

  return {
    'segments': segRows,
    'pooled': {for (final v in variants) v: pool(v)},
  };
}

// ---- frozen truth: step-12 clips (from validation/scores/metrics.json) --
const Map<String, (String, double, String)> step12Truth = {
  'bad_codec_fixation': ('d', 0.0, ''),
  'bad_codec_nys': ('d', 3.5, 'right'),
  'bad_dark_fixation': ('d', 0.0, ''),
  'bad_dark_nys': ('d', 2.0, 'right'),
  'bad_headstrong_fixation': ('d', 0.0, ''),
  'bad_headstrong_nys': ('d', 2.0, 'left'),
  'bad_lowfps_nys': ('d', 2.0, 'left'),
  'neg_blink_only': ('n', 0.0, ''),
  'neg_fixation_bright': ('n', 0.0, ''),
  'neg_fixation_dim': ('n', 0.0, ''),
  'neg_gaze_shift': ('n', 0.0, ''),
  'neg_gaze_shift_vertical': ('n', 0.0, ''),
  'neg_head_drift': ('n', 0.0, ''),
  'neg_head_sway': ('n', 0.0, ''),
  'neg_pursuit_fast': ('n', 0.0, ''),
  'neg_pursuit_slow': ('n', 0.0, ''),
  'pos_f1p0_le_s10_a100': ('p', 1.0, 'left'),
  'pos_f1p0_le_s20_a100': ('p', 1.0, 'left'),
  'pos_f1p0_le_s40_a100': ('p', 1.0, 'left'),
  'pos_f1p0_ri_s10_a100': ('p', 1.0, 'right'),
  'pos_f1p0_ri_s20_a100': ('p', 1.0, 'right'),
  'pos_f1p0_ri_s40_a100': ('p', 1.0, 'right'),
  'pos_f2p0_le_s10_a100': ('p', 2.0, 'left'),
  'pos_f2p0_le_s20_a100': ('p', 2.0, 'left'),
  'pos_f2p0_le_s20_a50': ('p', 2.0, 'left'),
  'pos_f2p0_le_s40_a100': ('p', 2.0, 'left'),
  'pos_f2p0_le_s40_a50': ('p', 2.0, 'left'),
  'pos_f2p0_ri_s10_a100': ('p', 2.0, 'right'),
  'pos_f2p0_ri_s20_a100': ('p', 2.0, 'right'),
  'pos_f2p0_ri_s20_a50': ('p', 2.0, 'right'),
  'pos_f2p0_ri_s40_a100': ('p', 2.0, 'right'),
  'pos_f2p0_ri_s40_a50': ('p', 2.0, 'right'),
  'pos_f3p5_le_s10_a100': ('p', 3.5, 'left'),
  'pos_f3p5_le_s20_a100': ('p', 3.5, 'left'),
  'pos_f3p5_le_s20_a50': ('p', 3.5, 'left'),
  'pos_f3p5_le_s40_a100': ('p', 3.5, 'left'),
  'pos_f3p5_le_s40_a50': ('p', 3.5, 'left'),
  'pos_f3p5_ri_s10_a100': ('p', 3.5, 'right'),
  'pos_f3p5_ri_s20_a100': ('p', 3.5, 'right'),
  'pos_f3p5_ri_s20_a50': ('p', 3.5, 'right'),
  'pos_f3p5_ri_s40_a100': ('p', 3.5, 'right'),
  'pos_f3p5_ri_s40_a50': ('p', 3.5, 'right'),
  'pos_f5p0_le_s10_a100': ('p', 5.0, 'left'),
  'pos_f5p0_le_s20_a100': ('p', 5.0, 'left'),
  'pos_f5p0_le_s40_a100': ('p', 5.0, 'left'),
  'pos_f5p0_ri_s10_a100': ('p', 5.0, 'right'),
  'pos_f5p0_ri_s20_a100': ('p', 5.0, 'right'),
  'pos_f5p0_ri_s40_a100': ('p', 5.0, 'right'),
};

const List<String> oknStamps = [
  '1795597736118',
  '1795598036775',
  '1795693446892',
  '1795693637469',
  '1795694105582',
  '1795694465986',
  '1795695071496',
  '1795695339969',
  '1795695550088',
  '1795696131240',
];

// ---- synthetic grid generator, verbatim from test/audit_grid_test.dart --
class _Gauss {
  final math.Random _r;
  _Gauss(this._r);
  double next() {
    final u1 = math.max(_r.nextDouble(), 1e-9);
    final u2 = _r.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}

double Function(double) _saw(double freqHz, double excursion, int fastSign) {
  final period = 1.0 / freqHz;
  const fastDur = 0.04;
  return (t) {
    final ph = t % period;
    if (ph < period - fastDur) {
      return fastSign * (-excursion / 2 + excursion * ph / (period - fastDur));
    }
    final k = (ph - (period - fastDur)) / fastDur;
    return fastSign * (excursion / 2 - excursion * k);
  };
}

const double _lw = 0.12;

List<FrameLandmarks> _synth({
  required double Function(double tSec) dispH,
  double Function(double tSec)? dispV,
  double durationSec = 15,
  double fps = 20,
  double sigmaUnits = 0.01,
  int seed = 7,
  int blinkCount = 3,
  double blinkRatePerSec = 0,
}) {
  final rnd = math.Random(seed);
  final g = _Gauss(rnd);
  final blinks = <(double, double)>[];
  final nb = blinkRatePerSec > 0
      ? (durationSec * blinkRatePerSec).round()
      : blinkCount;
  for (int b = 0; b < nb; b++) {
    final st = 1.0 + rnd.nextDouble() * (durationSec - 2);
    blinks.add((st, st + 0.15));
  }
  final frames = <FrameLandmarks>[];
  final n = (durationSec * fps).round();
  for (int i = 0; i < n; i++) {
    final t = i / fps;
    final inBlink = blinks.any((b) => t >= b.$1 && t <= b.$2);
    final dH = dispH(t);
    final dV = dispV == null ? 0.0 : dispV(t);
    double nI() => g.next() * sigmaUnits * _lw;
    double nC() => g.next() * sigmaUnits * _lw * 0.5;
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: inBlink ? null : Pt(0.36 + dH * _lw + nI(), 0.50 + dV * _lw + nI()),
      irisR: inBlink ? null : Pt(0.66 + dH * _lw + nI(), 0.50 + dV * _lw + nI()),
      canthusLi: Pt(0.30 + nC(), 0.50 + nC()),
      canthusLo: Pt(0.42 + nC(), 0.50 + nC()),
      canthusRi: Pt(0.60 + nC(), 0.50 + nC()),
      canthusRo: Pt(0.72 + nC(), 0.50 + nC()),
      confidence: inBlink ? 0.0 : 1.0,
    ));
  }
  return frames;
}

// ---- debug-hook cross-check helper ------------------------------------
({WaveformResultV3 r3, WaveformResultV4 r4, List<String> v3Lines,
    List<String> v4Lines}) _runReal(List<FrameLandmarks> frames) {
  final v3Lines = <String>[];
  final v4Lines = <String>[];
  irisV3Debug = (line) => v3Lines.add(line);
  final r3 = analyzeIrisSeriesV3(frames);
  irisV3Debug = null;
  irisV4Debug = (line) => v4Lines.add(line);
  final r4 = analyzeIrisSeriesV4(frames);
  irisV4Debug = null;
  return (r3: r3, r4: r4, v3Lines: v3Lines, v4Lines: v4Lines);
}

Map<String, dynamic> _debugCheck(
    List<String> realV3Lines, List<String> realV4Lines,
    Map<String, dynamic> mirror) {
  final v3RealA = realV3Lines.where((l) => l.startsWith('A cand=')).toList();
  final v3MirA = <String>[
    for (final s in (mirror['v3']['h']['segments'] as List)) s['aLine'],
    for (final s in (mirror['v3']['v']['segments'] as List)) s['aLine'],
  ];
  final v4MirA = <String>[
    for (final s in (mirror['v4']['h']['segments'] as List)) s['aLine'],
    for (final s in (mirror['v4']['v']['segments'] as List)) s['aLine'],
  ];
  bool eq(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (int i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  return {
    'v3AlineMatch': eq(v3RealA, v3MirA),
    'v3RealALines': v3RealA,
    'v3MirrorALines': v3MirA,
    'v3BlineCount':
        realV3Lines.where((l) => !l.startsWith('A cand=')).length,
    'v4AlineMatch': eq(realV4Lines, v4MirA),
    'v4RealALines': realV4Lines,
    'v4MirrorALines': v4MirA,
  };
}

Map<String, dynamic> _axisFps(List<FrameLandmarks> frames, bool horizontal) {
  final prep = _prep(frames, horizontal);
  if (prep.validIdx.length < 2) {
    return {'spanFps': 0.0, 'medianFps': 0.0, 'validFrames': prep.validIdx.length};
  }
  final spanSec = (frames[prep.validIdx.last].tMs -
          frames[prep.validIdx.first].tMs) /
      1000.0;
  return {
    'spanFps': (prep.validIdx.length - 1) / spanSec,
    'medianFps':
        prep.medianGapMs > 0 ? 1000.0 / prep.medianGapMs : 0.0,
    'validFrames': prep.validIdx.length,
    'spanSec': spanSec,
    'medianGapMs': prep.medianGapMs,
  };
}

// ---- Step 2.6 anatomy helpers -----------------------------------------
// All anatomy numbers are computed from the mirror's own per-segment
// detrended series d and step arrays; nothing is copied from the
// Step 2 / Step 2.5 reports (those are used only for post-hoc
// cross-checks in the written report, never as inputs here).

// 14-bin folded phase curve metrics at a given period (weighted-mean
// fold identical to the source's fold(); circular diffs).
Map<String, dynamic> _fold14(
    _BCtx ctx, double period, String periodKind, double sigma, int m) {
  const bins = 14;
  final pr = ctx.fold(period, bins);
  // Bins actually populated by samples: at 20 fps a 0.5 s period only
  // visits 7 distinct phases, so half the bins are interpolated.
  final populated = <int>{};
  for (int i = 0; i < ctx.t.length; i++) {
    final ph = ((ctx.t[i] - ctx.t.first) % period) / period;
    populated.add(math.min(bins - 1, (ph * bins).floor()));
  }
  final diffs = [
    for (int b = 0; b < bins; b++) pr[(b + 1) % bins] - pr[b]
  ];
  final maxD = diffs.map((v) => v.abs()).reduce(math.max);
  final minD = diffs.reduce(math.min);
  final maxPos = diffs.reduce(math.max);
  var upTotal = 0.0, downTotal = 0.0;
  for (final v in diffs) {
    if (v > 0) {
      upTotal += v;
    } else {
      downTotal += -v;
    }
  }
  final binWidthSec = period / bins;
  final steepPos = maxPos / binWidthSec;
  final steepNeg = minD / binWidthSec; // <= 0
  final binNoise14 = sigma / math.sqrt(m / bins);
  final stepThresh14 = math.max(3 * binNoise14 * 1.414, 0.010);
  return {
    'bins': bins,
    'periodSec': period,
    'periodKind': periodKind,
    'profile': pr,
    'foldP2P': pr.reduce(math.max) - pr.reduce(math.min),
    'foldMaxStep': maxD,
    'foldMaxStepSign':
        diffs.firstWhere((v) => v.abs() == maxD).sign,
    'stepThresh14': stepThresh14,
    'binNoise14': binNoise14,
    'upTotal': upTotal,
    'downTotal': downTotal,
    'upDownTotalRatio': downTotal > 0 ? upTotal / downTotal : null,
    'steepestPosSlope': steepPos,
    'steepestNegSlope': steepNeg,
    'steepSlopeRatio':
        steepNeg.abs() > 0 ? steepPos / steepNeg.abs() : null,
    'foldMin': pr.reduce(math.min),
    'foldMax': pr.reduce(math.max),
    'populatedBins': populated.length,
  };
}

double? _skewness(List<double> xs) {
  if (xs.length < 3) return null;
  final mean = xs.reduce((a, b) => a + b) / xs.length;
  var m2 = 0.0, m3 = 0.0;
  for (final x in xs) {
    final dv = x - mean;
    m2 += dv * dv;
    m3 += dv * dv * dv;
  }
  m2 /= xs.length;
  m3 /= xs.length;
  final sd = math.sqrt(m2);
  if (sd < 1e-12) return null;
  return m3 / (sd * sd * sd);
}

// Per-segment waveform anatomy. `mirV4Seg` / `mirV3Seg` are the mirror
// segment maps from _mirrorBoth (same segment, same axis); the ACF /
// fold / dx numbers are recomputed here from t/d/w so the anatomy does
// not depend on which channel the source verdict took.
Map<String, dynamic> _anatomySeg(
    List<FrameLandmarks> frames,
    List<int> seg,
    List<double?> pos,
    List<double> weight,
    double sigma,
    Map<String, dynamic> mirV4Seg,
    Map<String, dynamic>? mirV3Seg) {
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];
  final d = _detrend(t, p);
  final durSec = t.last - t.first;
  final looseSameSign = mirV4Seg['looseSameSign'] as int;

  // --- Channel B ACF anatomy (classic then extended), run descriptively
  // even when the source did not run B (durSec<6 or A suspected):
  // the attempt maps are the same tryRange the source would run.
  final ctx = _BCtx(t, d, w, sigma, durSec, looseSameSign);
  final lagMin = math.max(2, (0.15 / ctx.dt).ceil());
  final classicHi = math.min(m ~/ 3, (1.0 / ctx.dt).floor());
  final extHi = math.min(m ~/ 3, (2.0 / ctx.dt).floor());
  final classic = ctx.tryRange(lagMin, classicHi, 'classic');
  Map<String, dynamic>? extended;
  if (extHi > classicHi) {
    extended =
        ctx.tryRange(math.max(lagMin, classicHi + 1), extHi, 'extended');
  }
  double? r2xClassic, r2xRefinedClassic;
  final lagStarC = classic['lagStar'] as int;
  if (lagStarC > 0 && 2 * lagStarC < m) {
    r2xClassic = ctx.acf(2 * lagStarC);
  }
  final periodRefC = classic['periodSec'] as double?;
  if (periodRefC != null) {
    final lag2 = (2 * periodRefC / ctx.dt).round();
    if (lag2 >= 1 && lag2 < m) r2xRefinedClassic = ctx.acf(lag2);
  }
  // The source's persistence gate compares acf(2*lagStar) with
  // 0.35*bestR; record the ratio too.
  final bestRC = classic['bestR'] as double;
  final persistRatioC = (r2xClassic == null || bestRC <= 0)
      ? null
      : r2xClassic / bestRC;

  // --- 14-bin folded phase curve at the classic period.
  // periodForFold: refined periodSec when tryRange reached evalFold,
  // else the best-lag period lagStar*dt; null when no ACF peak >= 0.15.
  double? periodForFold;
  String? foldPeriodKind;
  if (periodRefC != null) {
    periodForFold = periodRefC;
    foldPeriodKind = 'refined';
  } else if (lagStarC > 0) {
    periodForFold = lagStarC * ctx.dt;
    foldPeriodKind = 'bestLag';
  }
  Map<String, dynamic>? fold14;
  if (periodForFold != null) {
    fold14 = _fold14(ctx, periodForFold, foldPeriodKind!, sigma, m);
  }
  // Second fold at the raw argmax lag (bestLag*dt), when an ACF peak
  // >= 0.15 exists: lagStar is the first lag >= 0.8*bestR and can sit
  // below bestLag, so the two folds can differ (e.g. POL_S2 H seg0:
  // lagStar 3 vs bestLag 8; f2p0_ri_s20_a100: 9 vs 10).
  Map<String, dynamic>? fold14bestLag;
  final bestLagC = classic['bestLag'] as int;
  if (bestLagC > 0 && bestRC >= 0.15) {
    fold14bestLag = _fold14(ctx, bestLagC * ctx.dt, 'bestLag', sigma, m);
  }

  // --- Frame-to-frame differences of the detrended series d.
  final dx = [for (int i = 1; i < m; i++) d[i] - d[i - 1]];
  final dxP95 = _pct(dx, 0.95);
  final dxP05 = _pct(dx, 0.05);
  final posFrac =
      dx.where((v) => v > 0).length / dx.length;
  final dxStats = {
    'n': dx.length,
    'skewness': _skewness(dx),
    'mean': dx.reduce((a, b) => a + b) / dx.length,
    'p95': dxP95,
    'p05': dxP05,
    'absP95OverP05': dxP05.abs() > 1e-12 ? dxP95.abs() / dxP05.abs() : null,
    'p95OverP05signed': dxP05.abs() > 1e-12 ? dxP95 / dxP05 : null,
    'posFrac': posFrac,
    'median': _med(dx),
    'p25': _pct(dx, 0.25),
    'p75': _pct(dx, 0.75),
  };

  return {
    'segIndex': mirV4Seg['segIndex'],
    'nFrames': m,
    'durSec': durSec,
    'tStart': t.first,
    'tEnd': t.last,
    'sigma': sigma,
    'dP5': _pct(d, 0.05),
    'dP95': _pct(d, 0.95),
    'dIqr': _pct(d, 0.75) - _pct(d, 0.25),
    'stepFloor': mirV4Seg['stepFloor'],
    'looseFloor': mirV4Seg['looseFloor'],
    'dtMedianSec': ctx.dt,
    'medianGapMs': ctx.dt * 1000,
    'channelB': {
      'ranInSource': (mirV4Seg['channelB'] as Map)['ran'] == true ||
          (mirV4Seg['channelB'] as Map)['verdict'] == true,
      'sourceChannel': mirV4Seg['channel'],
      'sourceChannelB': mirV4Seg['channelB'],
      'classic': {
        'lagMin': lagMin,
        'lagMax': classicHi,
        'bestLag': classic['bestLag'],
        'bestR': classic['bestR'],
        'lagStar': classic['lagStar'],
        'lagStarPeriodSec':
            lagStarC > 0 ? lagStarC * ctx.dt : null,
        'lagStarFreqHz':
            lagStarC > 0 ? 1.0 / (lagStarC * ctx.dt) : null,
        'periodSecRefined': periodRefC,
        'freqHzRefined':
            periodRefC != null ? 1.0 / periodRefC : null,
        'r2xAt2xLagStar': r2xClassic,
        'r2xAt2xRefinedPeriod': r2xRefinedClassic,
        'persistRatioR2xOverBestR': persistRatioC,
        'failReason': classic['failReason'],
        'verdict': classic['verdict'],
        'eval': classic['eval'],
        'evalHalf': classic['evalHalf'],
        'offMax': classic['offMax'],
        'cycles': classic['cycles'],
      },
      'extended': extended == null
          ? null
          : {
              'lagMin': extended['lagMin'],
              'lagMax': extended['lagMax'],
              'bestLag': extended['bestLag'],
              'bestR': extended['bestR'],
              'lagStar': extended['lagStar'],
              'periodSecRefined': extended['periodSec'],
              'freqHzRefined': extended['periodSec'] != null
                  ? 1.0 / (extended['periodSec'] as double)
                  : null,
              'failReason': extended['failReason'],
              'verdict': extended['verdict'],
              'eval': extended['eval'],
              'evalHalf': extended['evalHalf'],
              'offMax': extended['offMax'],
              'cycles': extended['cycles'],
            },
    },
    'fold14': fold14,
    'fold14bestLag': fold14bestLag,
    'dx': dxStats,
    'v4': {
      'candCount': mirV4Seg['candCount'],
      'candLooseCount': mirV4Seg['candLooseCount'],
      'cohCount': mirV4Seg['cohCount'],
      'verifiedBeatCount': mirV4Seg['verifiedBeatCount'],
      'verifyRate': mirV4Seg['verifyRate'],
      'channel': mirV4Seg['channel'],
      'beats': mirV4Seg['beats'],
    },
    'v3': mirV3Seg == null
        ? null
        : {
            'candCount': mirV3Seg['candCount'],
            'consistency': mirV3Seg['consistency'],
            'beatCount': mirV3Seg['beatCount'],
            'channel': mirV3Seg['channel'],
            'beats': mirV3Seg['beats'],
          },
  };
}

// Runs the full mirror (fidelity) + per-segment anatomy for one clip /
// axis. Returns the anatomy rows plus fidelity bookkeeping.
Map<String, dynamic> _anatomyAxis(List<FrameLandmarks> frames, bool horizontal,
    Map<String, dynamic> mirror, List<String> dbgV3, List<String> dbgV4) {
  final prep = _prep(frames, horizontal);
  final rows = <Map<String, dynamic>>[];
  if (prep.fail.isEmpty) {
    final v4segs =
        mirror['v4'][horizontal ? 'h' : 'v']['segments'] as List;
    final v3segs =
        mirror['v3'][horizontal ? 'h' : 'v']['segments'] as List;
    var segIndex = 0;
    for (final seg in prep.segments) {
      if (seg.length < 10) continue;
      final durSec =
          (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
      if (durSec < 2.0) continue;
      final mirV4 = v4segs[segIndex] as Map<String, dynamic>;
      final mirV3 = v3segs[segIndex] as Map<String, dynamic>;
      rows.add(_anatomySeg(
          frames, seg, prep.pos, prep.weight, prep.sigma, mirV4, mirV3));
      segIndex++;
    }
  }
  return {
    'sigma': prep.sigma,
    'validFrac': prep.validFraction,
    'segments': rows,
  };
}

// Densest-cand 8 s window over a cand time list (earliest on ties).
({double start, double end, int n}) _densestWindow(List<double> times) {
  var bestStart = times.isEmpty ? 0.0 : times.first;
  var bestN = 0;
  for (final w in times) {
    var n = 0;
    for (final t in times) {
      if (t >= w && t <= w + 8.0) n++;
    }
    if (n > bestN) {
      bestN = n;
      bestStart = w;
    }
  }
  return (start: bestStart, end: bestStart + 8.0, n: bestN);
}

void main() {
  // Per-segment detrended series + mirror v4 segment + anatomy row.
  List<Map<String, dynamic>> _deepSegs(List<FrameLandmarks> frames,
      Map<String, dynamic> mirror, List<String> v3Lines, List<String> v4Lines) {
    final prep = _prep(frames, true);
    final out = <Map<String, dynamic>>[];
    if (prep.fail.isNotEmpty) return out;
    final v4segs = mirror['v4']['h']['segments'] as List;
    final anat = _anatomyAxis(frames, true, mirror, v3Lines, v4Lines);
    final anatSegs = anat['segments'] as List;
    var segIndex = 0;
    for (final seg in prep.segments) {
      if (seg.length < 10) continue;
      final durSec =
          (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
      if (durSec < 2.0) continue;
      final t = [for (final i in seg) frames[i].tMs / 1000.0];
      final p = [for (final i in seg) prep.pos[i]!];
      final w = [for (final i in seg) prep.weight[i]];
      final d = _detrend(t, p);
      final mirV4 = v4segs[segIndex] as Map<String, dynamic>;
      final ctx = _BCtx(
          t, d, w, prep.sigma, durSec, mirV4['looseSameSign'] as int);
      out.add({
        'segIndex': segIndex,
        't': t,
        'd': d,
        'w': w,
        'sigma': prep.sigma,
        'durSec': durSec,
        'ctx': ctx,
        'mirV4': mirV4,
        'anat': anatSegs[segIndex] as Map<String, dynamic>,
      });
      segIndex++;
    }
    return out;
  }

  // Item 1 row: highest strict local ACF maximum after the first valley.
  Map<String, dynamic> _localPeakRow(
      String id, Map<String, dynamic> sg, bool withAcf1821) {
    final ctx = sg['ctx'] as _BCtx;
    final t = sg['t'] as List<double>;
    final m = t.length;
    final dt = ctx.dt;
    // ACF lags 0..81 (81 covers 2*40+1 for the 2x check).
    final acf = <double>[
      for (int k = 0; k <= 81; k++) k < m ? ctx.acf(k) : double.nan
    ];
    // Valley definition (exact): first k in 3..40 with acf[k] < 0.25;
    // if none, first k in 3..39 that is a strict local minimum
    // (acf[k] < acf[k-1] and acf[k] <= acf[k+1]); else no valley.
    int? valley;
    var valleyKind = 'below0.25';
    for (int k = 3; k <= 40; k++) {
      if (acf[k] < 0.25) {
        valley = k;
        break;
      }
    }
    if (valley == null) {
      for (int k = 3; k <= 39; k++) {
        if (acf[k] < acf[k - 1] && acf[k] <= acf[k + 1]) {
          valley = k;
          break;
        }
      }
      valleyKind = 'localMin';
    }
    // Strict local maxima after the valley: acf[k] > acf[k-1] and
    // acf[k] >= acf[k+1]; at k=40 only the left comparison applies.
    int? peakLag;
    double? peakR;
    if (valley != null) {
      for (int k = valley + 1; k <= 40; k++) {
        final isPeak = k < 40
            ? (acf[k] > acf[k - 1] && acf[k] >= acf[k + 1])
            : (acf[k] > acf[k - 1]);
        if (isPeak && (peakR == null || acf[k] > peakR!)) {
          peakLag = k;
          peakR = acf[k];
        }
      }
    }
    double? maxAcf2x;
    int? maxAcf2xLag;
    if (peakLag != null) {
      for (int k = 2 * peakLag - 1; k <= 2 * peakLag + 1; k++) {
        if (k >= 1 && k < m && k <= 81) {
          if (maxAcf2x == null || acf[k] > maxAcf2x) {
            maxAcf2x = acf[k];
            maxAcf2xLag = k;
          }
        }
      }
    }
    final anat = sg['anat'] as Map<String, dynamic>;
    final classic =
        (anat['channelB'] as Map)['classic'] as Map<String, dynamic>;
    final row = <String, dynamic>{
      'id': id,
      'durSec': sg['durSec'],
      'sigma': sg['sigma'],
      'dtSec': dt,
      'acf3to40': [for (int k = 3; k <= 40; k++) acf[k]],
      'valleyLag': valley,
      'valleyKind': valley == null ? null : valleyKind,
      'valleyAcf': valley == null ? null : acf[valley],
      'peakLag': peakLag,
      'peakPeriodSec': peakLag == null ? null : peakLag * dt,
      'peakFreqHz':
          peakLag == null ? null : 1.0 / (peakLag * dt),
      'peakR': peakR,
      'maxAcf2x': maxAcf2x,
      'maxAcf2xLag': maxAcf2xLag,
      'maxAcf2xOverPeakR': (maxAcf2x == null || peakR == null || peakR == 0)
          ? null
          : maxAcf2x / peakR,
      // Cross-check columns from the Step 2.6 anatomy row.
      'classicBestR': classic['bestR'],
      'classicBestLag': classic['bestLag'],
      'classicLagStar': classic['lagStar'],
      'classicPeriodSecRefined': classic['periodSecRefined'],
      'classicR2xAt2xLagStar': classic['r2xAt2xLagStar'],
      'classicFailReason': classic['failReason'],
    };
    if (withAcf1821) {
      row['acf18'] = acf[18];
      row['acf19'] = acf[19];
      row['acf20'] = acf[20];
      row['acf21'] = acf[21];
    }
    return row;
  }

  test('deepcheck1 local ACF peaks', () {
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    const stamps = [
      '1795693446892',
      '1795693637469',
      '1795694105582',
      '1795694465986',
      '1795695071496',
      '1795695339969',
      '1795695550088',
      '1795696131240',
      '1795597736118',
      '1795598036775',
    ];
    final rows = <Map<String, dynamic>>[];
    var fidPass = 0, fidTotal = 0;
    for (final s in stamps) {
      final frames = _loadWaveSeries('$oknDir/$s.wave.json');
      final real = _runReal(frames);
      final mirror = _mirrorBoth(frames, real.r3, real.r4);
      final dbg = _debugCheck(real.v3Lines, real.v4Lines, mirror);
      fidTotal++;
      if (mirror['fidelityPass'] == true) fidPass++;
      final segs = _deepSegs(frames, mirror, real.v3Lines, real.v4Lines);
      final sg = segs.single as Map<String, dynamic>;
      final row = _localPeakRow(s.substring(s.length - 4), sg, false);
      row['stamp'] = s;
      row['fidelityPass'] = mirror['fidelityPass'];
      row['v3AlineMatch'] = dbg['v3AlineMatch'];
      row['v4AlineMatch'] = dbg['v4AlineMatch'];
      rows.add(row);
      // ignore: avoid_print
      print('DC1 ${row['id']} fid=${mirror['fidelityPass']} '
          'valley=${row['valleyLag']} peakLag=${row['peakLag']} '
          'peakR=${row['peakR']}');
    }
    // f2p0 positive reference (Channel A detection, 16 beats).
    final f2frames = _loadFramesFile(
        '$_dataRoot/v4_backtest/inputs/b2/pos_f2p0_ri_s20_a100.frames.json');
    final real2 = _runReal(f2frames);
    final mirror2 = _mirrorBoth(f2frames, real2.r3, real2.r4);
    final dbg2 = _debugCheck(real2.v3Lines, real2.v4Lines, mirror2);
    fidTotal++;
    if (mirror2['fidelityPass'] == true) fidPass++;
    final segs2 = _deepSegs(f2frames, mirror2, real2.v3Lines, real2.v4Lines);
    final row2 = _localPeakRow(
        'pos_f2p0_ri_s20_a100', segs2.single as Map<String, dynamic>, true);
    row2['fidelityPass'] = mirror2['fidelityPass'];
    row2['v3AlineMatch'] = dbg2['v3AlineMatch'];
    row2['v4AlineMatch'] = dbg2['v4AlineMatch'];
    rows.add(row2);
    // ignore: avoid_print
    print('DC1 f2p0 fid=${mirror2['fidelityPass']} '
        'acf18=${row2['acf18']} acf19=${row2['acf19']} '
        'acf20=${row2['acf20']} acf21=${row2['acf21']}');
    _writeJson('okn_deepcheck.json', {
      'task': 'deepcheck1_local_acf_peaks',
      'method': {
        'acf': 'Same _BCtx.acf as the Step 2.6 mirror: mean-removed '
            'detrended series d, acf(lag) = sum(dd[i]*dd[i+lag])/varSum, '
            'dt = median frame gap (0.05 s at 20 fps).',
        'valley': 'First k in lag 3..40 with acf[k] < 0.25; if none, '
            'first k in 3..39 with acf[k] < acf[k-1] and '
            'acf[k] <= acf[k+1] (strict local minimum); else no valley.',
        'peak': 'Highest strict local maximum after the valley: '
            'acf[k] > acf[k-1] and acf[k] >= acf[k+1], k in '
            'valley+1..40 (at k=40 only the left comparison); ties '
            'take the smallest k.',
        'maxAcf2x': 'max(acf[2*peakLag-1 .. 2*peakLag+1]) over lags '
            'present in the segment.',
        'crossCheck': 'classicBestR/BestLag/LagStar/periodSecRefined/'
            'r2xAt2xLagStar are the Step 2.6 anatomy-row values, '
            'recomputed by the same helpers in this run.',
      },
      'fidelity': {'items': fidTotal, 'pass': fidPass},
      'deepcheck1': rows,
    });
    expect(fidPass, fidTotal, reason: 'v3/v4 mirror fidelity must be 100%');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('deepcheck2 per-sign cand amplitudes', () {
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    const stamps = [
      '1795693446892',
      '1795693637469',
      '1795694105582',
      '1795694465986',
      '1795695071496',
      '1795695339969',
      '1795695550088',
      '1795696131240',
      '1795597736118',
      '1795598036775',
    ];
    final doc = jsonDecode(File('$_outDir/okn_deepcheck.json')
            .readAsStringSync()) as Map<String, dynamic>;
    final rows = <Map<String, dynamic>>[];
    var fidPass = 0, fidTotal = 0;
    for (final s in stamps) {
      final frames = _loadWaveSeries('$oknDir/$s.wave.json');
      final real = _runReal(frames);
      final mirror = _mirrorBoth(frames, real.r3, real.r4);
      fidTotal++;
      if (mirror['fidelityPass'] == true) fidPass++;
      final segs = _deepSegs(frames, mirror, real.v3Lines, real.v4Lines);
      final sg = segs.single as Map<String, dynamic>;
      final d = sg['d'] as List<double>;
      final dx = [for (int i = 1; i < d.length; i++) d[i] - d[i - 1]];
      final p99 = _pct(dx, 0.99);
      final p01 = _pct(dx, 0.01);
      final p95 = _pct(dx, 0.95);
      final p05 = _pct(dx, 0.05);
      final mirV4 = sg['mirV4'] as Map<String, dynamic>;
      final cand = (mirV4['cand'] as List).cast<Map<String, dynamic>>();
      final posJumps = <double>[];
      final negJumps = <double>[];
      for (final c in cand) {
        final sj = c['stepJump'] as double;
        if (sj > 0) {
          posJumps.add(sj.abs());
        } else {
          negJumps.add(sj.abs());
        }
      }
      Map<String, dynamic> sideStats(List<double> xs) => {
            'n': xs.length,
            'medianAbsStepJump': xs.isEmpty ? null : _med(xs),
            'p90AbsStepJump': xs.isEmpty ? null : _pct(xs, 0.90),
          };
      rows.add({
        'id': s.substring(s.length - 4),
        'stamp': s,
        'nFrames': frames.length,
        'sigma': sg['sigma'],
        'dxP99': p99,
        'dxP01': p01,
        'absP99OverP01':
            p01.abs() > 1e-12 ? p99.abs() / p01.abs() : null,
        'dxP95': p95,
        'dxP05': p05,
        'absP95OverP05':
            p05.abs() > 1e-12 ? p95.abs() / p05.abs() : null,
        'dxSkewness': _skewness(dx),
        'dxPosFrac': dx.where((v) => v > 0).length / dx.length,
        'candTotal': cand.length,
        'candPos': sideStats(posJumps),
        'candNeg': sideStats(negJumps),
        'fidelityPass': mirror['fidelityPass'],
      });
      // ignore: avoid_print
      print('DC2 ${s.substring(s.length - 4)} fid=${mirror['fidelityPass']} '
          'cand=${cand.length} pos=${posJumps.length} '
          'neg=${negJumps.length}');
    }
    doc['deepcheck2'] = rows;
    doc['fidelity']['items'] =
        (doc['fidelity']['items'] as int) + fidTotal;
    doc['fidelity']['pass'] = (doc['fidelity']['pass'] as int) + fidPass;
    _writeJson('okn_deepcheck.json', doc);
    expect(fidPass, fidTotal, reason: 'v3/v4 mirror fidelity must be 100%');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('deepcheck3 time slices', () {
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    const stamps = {
      '6118': '1795597736118',
      '5986': '1795694465986',
      '6775': '1795598036775',
    };
    final doc = jsonDecode(File('$_outDir/okn_deepcheck.json')
            .readAsStringSync()) as Map<String, dynamic>;
    final rows = <Map<String, dynamic>>[];
    var fidPass = 0, fidTotal = 0;
    for (final entry in stamps.entries) {
      final last4 = entry.key;
      final s = entry.value;
      final frames = _loadWaveSeries('$oknDir/$s.wave.json');
      final real = _runReal(frames);
      final mirror = _mirrorBoth(frames, real.r3, real.r4);
      fidTotal++;
      if (mirror['fidelityPass'] == true) fidPass++;
      final segs = _deepSegs(frames, mirror, real.v3Lines, real.v4Lines);
      final sg = segs.single as Map<String, dynamic>;
      final t = sg['t'] as List<double>;
      final d = sg['d'] as List<double>;
      final mirV4 = sg['mirV4'] as Map<String, dynamic>;
      final cand = (mirV4['cand'] as List).cast<Map<String, dynamic>>();
      // 10 s bins from t.first (0.0).
      final bins = <Map<String, dynamic>>[];
      var binStart = 0.0;
      while (binStart < t.last) {
        final binEnd = binStart + 10.0;
        final dxBin = <double>[];
        for (int i = 1; i < d.length; i++) {
          if (t[i] >= binStart && t[i] < binEnd) dxBin.add(d[i] - d[i - 1]);
        }
        var nPos = 0, nNeg = 0;
        for (final c in cand) {
          final ct = c['t'] as double;
          if (ct >= binStart && ct < binEnd) {
            if ((c['stepJump'] as double) > 0) {
              nPos++;
            } else {
              nNeg++;
            }
          }
        }
        bins.add({
          'startSec': binStart,
          'endSec': binEnd,
          'dxN': dxBin.length,
          'dxSkewness': _skewness(dxBin),
          'candPos': nPos,
          'candNeg': nNeg,
        });
        binStart = binEnd;
      }
      // Densest 8 s window (same definition as Step 2.6 Anatomy 2).
      final v4times = [for (final c in cand) c['t'] as double];
      final win = _densestWindow(v4times);
      final winCands = [
        for (final c in cand)
          if ((c['t'] as double) >= win.start &&
              (c['t'] as double) <= win.end)
            {
              't': c['t'],
              'sign': (c['stepJump'] as double) > 0 ? '+' : '-',
              'stepJump': c['stepJump'],
              'stepShort': c['stepShort'],
            }
      ];
      rows.add({
        'id': last4,
        'stamp': s,
        'nFrames': frames.length,
        'durSec': sg['durSec'],
        'sigma': sg['sigma'],
        'candTotal': cand.length,
        'bins10s': bins,
        'densestWindow': {
          'startSec': win.start,
          'endSec': win.end,
          'nCand': win.n,
          'cands': winCands,
        },
        'fidelityPass': mirror['fidelityPass'],
      });
      // ignore: avoid_print
      print('DC3 $last4 fid=${mirror['fidelityPass']} '
          'win=[${win.start.toStringAsFixed(2)}, '
          '${win.end.toStringAsFixed(2)}] n=${win.n}');
    }
    doc['deepcheck3'] = rows;
    doc['fidelity']['items'] =
        (doc['fidelity']['items'] as int) + fidTotal;
    doc['fidelity']['pass'] = (doc['fidelity']['pass'] as int) + fidPass;
    _writeJson('okn_deepcheck.json', doc);
    expect(fidPass, fidTotal, reason: 'v3/v4 mirror fidelity must be 100%');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
