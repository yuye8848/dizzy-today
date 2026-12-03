// FM3 v4 stage-by-stage funnel diagnosis (Step 2.5, READ-ONLY).
//
// Diagnostic MIRROR of the v3/v4 detector internals. The v3/v4 sources
// (lib/iris_waveform_v3.dart, lib/iris_waveform_v4.dart) are NEVER edited
// and their privates are never exposed: every per-stage number below is
// produced by re-implementing each stage line-by-line inside this test
// file (fusion, MAD sigma, segment split, +-1.25 s rolling-median
// detrend, v4 one-sided fitSide extrapolation, stepJump/stepShort,
// scanCandidates, v4 local coherence, v4 Channel A FSVR verification,
// v3 Channel A matched filter + global consistency + slow-phase
// verification, shared Channel B tryRange/evalFold).
//
// FIDELITY GATE: the mirror's full-detector verdicts (combined triState
// + beats per axis, plus beatsHigh/dir/slowV/sigma/validFrac) must match
// the real analyzeIrisSeriesV3 / analyzeIrisSeriesV4 on EVERY diagnostic
// item. Mismatches are fixed in the MIRROR, never in the sources.
// The irisV3Debug / irisV4Debug hooks are used as an independent
// cross-check of the per-segment A-stage counts.
//
// Outputs (env V4_DIAG_OUT_DIR, default 'v4_diag_out'):
//   diag_task1_funnel.json, diag_task2_ab.json, diag_task3_beats.json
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
      for (final i in cand) {'idx': i, 't': t[i], 'stepJump': stepJump[i]}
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

void main() {
  test('task1 funnel OKN + Polanco', () {
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    String? polDir;
    for (final c in [
      '$_dataRoot/polanco_out_20261130/frames',
      '$_dataRoot/v4_backtest/inputs/validation/polanco_2026-11-30/replay_out/frames',
      '$_dataRoot/validation/polanco_2026-11-30/replay_out/frames',
    ]) {
      if (File('$c/POL_S1.frames.json').existsSync()) {
        polDir = c;
        break;
      }
    }
    if (polDir == null) fail('Polanco frames not found');
    final items = <Map<String, dynamic>>[];
    var fidPass = 0, fidTotal = 0;
    var dbgV3Pass = 0, dbgV4Pass = 0;
    // Pooled smoothing SNRs: dataset -> axis -> variant -> snr list.
    final pooledSnr = <String, Map<String, Map<String, List<double>>>>{};
    final pooledSigmaS =
        <String, Map<String, Map<String, List<double>>>>{};
    void poolAdd(String ds, String ax, String v, List<double> snrs,
        List<double> sigs) {
      pooledSnr.putIfAbsent(ds, () => {});
      pooledSnr[ds]!.putIfAbsent(ax, () => {});
      pooledSnr[ds]![ax]!.putIfAbsent(v, () => []);
      pooledSnr[ds]![ax]![v]!.addAll(snrs);
      pooledSigmaS.putIfAbsent(ds, () => {});
      pooledSigmaS[ds]!.putIfAbsent(ax, () => {});
      pooledSigmaS[ds]![ax]!.putIfAbsent(v, () => []);
      pooledSigmaS[ds]![ax]![v]!.addAll(sigs);
    }

    void runItem(String id, String dataset, List<FrameLandmarks> frames) {
      final real = _runReal(frames);
      final mirror = _mirrorBoth(frames, real.r3, real.r4);
      final dbg = _debugCheck(real.v3Lines, real.v4Lines, mirror);
      fidTotal++;
      if (mirror['fidelityPass'] == true) fidPass++;
      if (dbg['v3AlineMatch'] == true) dbgV3Pass++;
      if (dbg['v4AlineMatch'] == true) dbgV4Pass++;
      final axes = <String, dynamic>{};
      for (final ax in ['H', 'V']) {
        final horiz = ax == 'H';
        final probe = _smoothProbeAxis(frames, horiz);
        for (final v in ['raw', 'med3', 'avg3']) {
          final snrs = <double>[];
          final sigs = <double>[];
          for (final s in probe['segments'] as List) {
            final vv = (s['variants'] as Map)[v] as Map;
            snrs.addAll((vv['snr'] as List).cast<double>());
            if (vv['sigmaS'] != null) sigs.add(vv['sigmaS'] as double);
          }
          poolAdd(dataset, ax, v, snrs, sigs);
        }
        final mirAx = mirror['v4'][horiz ? 'h' : 'v'] as Map<String, dynamic>;
        axes[ax] = {
          'axisFps': _axisFps(frames, horiz),
          'validFrac': mirAx['validFrac'],
          'sigma': mirAx['sigma'],
          // Full v4 funnel (per judged segment).
          'v4Segments': mirror['v4'][horiz ? 'h' : 'v']['segments'],
          // Compact v3A funnel (same segments, v3 stages).
          'v3Segments': [
            for (final s
                in mirror['v3'][horiz ? 'h' : 'v']['segments'] as List)
              {
                'segIndex': s['segIndex'], 'nFrames': s['nFrames'],
                'durSec': s['durSec'], 'candCount': s['candCount'],
                'candLooseCount': s['candLooseCount'],
                'looseSameSign': s['looseSameSign'],
                'consistency': s['consistency'], 'stepSign': s['stepSign'],
                'beatCount': s['beatCount'], 'verified': s['verified'],
                'nIntervals': s['nIntervals'],
                'verifyRate': s['verifyRate'],
                'suspectedA': s['suspectedA'], 'channel': s['channel'],
                'beats': s['beats'], 'aLine': s['aLine'],
                'channelB': s['channelB'],
              }
          ],
          'smoothingProbe': probe,
        };
      }
      items.add({
        'id': id, 'dataset': dataset, 'nFrames': frames.length,
        'real': _bothMap(real.r3, real.r4),
        'mirrorCombined': {
          'v3': mirror['v3']['combined'], 'v4': mirror['v4']['combined'],
        },
        'mirrorAAaloneCombined': {
          'v3': mirror['v3']['aAloneCombined'],
          'v4': mirror['v4']['aAloneCombined'],
        },
        'fidelityPass': mirror['fidelityPass'],
        'fidelityDiffs': mirror['fidelityDiffs'],
        'debugCheck': dbg,
        'axes': axes,
      });
      // ignore: avoid_print
      print('TASK1 $id fid=${mirror['fidelityPass']} '
          'dbgV3=${dbg['v3AlineMatch']} dbgV4=${dbg['v4AlineMatch']}');
    }

    for (final s in oknStamps) {
      runItem(s, 'okn', _loadWaveSeries('$oknDir/$s.wave.json'));
    }
    for (final id in ['POL_S1', 'POL_S2']) {
      runItem(id, 'polanco', _loadFramesFile('$polDir/$id.frames.json'));
    }
    Map<String, dynamic> poolOut(String ds) {
      final out = <String, dynamic>{};
      for (final ax in ['H', 'V']) {
        final axOut = <String, dynamic>{};
        for (final v in ['raw', 'med3', 'avg3']) {
          final snrs = pooledSnr[ds]?[ax]?[v] ?? <double>[];
          final sigs = pooledSigmaS[ds]?[ax]?[v] ?? <double>[];
          axOut[v] = {
            'nCand': snrs.length,
            'snrP50': snrs.isEmpty ? null : _pct(snrs, 0.50),
            'snrP75': snrs.isEmpty ? null : _pct(snrs, 0.75),
            'snrP90': snrs.isEmpty ? null : _pct(snrs, 0.90),
            'snrMax': snrs.isEmpty ? null : snrs.reduce(math.max),
            'sigmaSmedian': sigs.isEmpty ? null : _med(sigs),
          };
        }
        // Pooled across axes.
        out[ax] = axOut;
      }
      final both = <String, dynamic>{};
      for (final v in ['raw', 'med3', 'avg3']) {
        final snrs = [
          ...(pooledSnr[ds]?['H']?[v] ?? <double>[]),
          ...(pooledSnr[ds]?['V']?[v] ?? <double>[]),
        ];
        both[v] = {
          'nCand': snrs.length,
          'snrP50': snrs.isEmpty ? null : _pct(snrs, 0.50),
          'snrP75': snrs.isEmpty ? null : _pct(snrs, 0.75),
          'snrP90': snrs.isEmpty ? null : _pct(snrs, 0.90),
          'snrMax': snrs.isEmpty ? null : snrs.reduce(math.max),
        };
      }
      out['pooledHV'] = both;
      return out;
    }

    final doc = {
      'task': 'task1_funnel_okn_polanco',
      'method': {
        'mirror': 'line-by-line mirror of v4 _judgeSegmentV4 and v3 '
            '_judgeSegment inside this test file; sources untouched.',
        'validFpsSpan': '(validFrames-1)/spanSec over valid frames',
        'validFpsMedian': '1000/medianGapMs over valid-frame gaps',
        'smoothProbe': 'med3 = 3-point running median, avg3 = 3-point '
            'moving average, endpoints use 2 available values; sigmaS = '
            'MAD sigma from consecutive diffs of the smoothed detrended '
            'series d; SNR pool = |stepJump|/sigmaS over loose-floor '
            'scanCandidates (looseFloorS = max(2*sigmaS, 0.010)); '
            'percentiles are nearest-rank.',
        'medianSlope': 'median |slope| over same-sign intervals with a '
            'computed LS slope; median vFast/FSVR over slope-passing '
            'intervals only (source computes vFast/FSVR after the slope '
            'gate).',
      },
      'fidelity': {
        'items': fidTotal, 'pass': fidPass,
        'debugV3AlinePass': dbgV3Pass, 'debugV4AlinePass': dbgV4Pass,
      },
      'smoothingPooled': {
        'okn': poolOut('okn'),
        'polanco': poolOut('polanco'),
      },
      'items': items,
    };
    _writeJson('diag_task1_funnel.json', doc);
    // ignore: avoid_print
    print('TASK1_SUMMARY fidelity=$fidPass/$fidTotal '
        'dbgV3=$dbgV3Pass/$fidTotal dbgV4=$dbgV4Pass/$fidTotal');
    expect(fidPass, fidTotal, reason: 'v3/v4 mirror fidelity must be 100%');
    expect(dbgV3Pass, fidTotal, reason: 'v3 debug A-lines must match mirror');
    expect(dbgV4Pass, fidTotal, reason: 'v4 debug A-lines must match mirror');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('task2 leg5 AB attribution', () {
    final dir = '$_dataRoot/v4_backtest/inputs/b2';
    final items = <Map<String, dynamic>>[];
    var fidPass = 0, fidTotal = 0;
    var dbgV3Pass = 0, dbgV4Pass = 0;
    var v3A = 0, v3B = 0, v4A = 0, v4B = 0;
    for (final id in step12Truth.keys) {
      final t = step12Truth[id]!;
      if (t.$1 != 'p') continue;
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final real = _runReal(frames);
      final mirror = _mirrorBoth(frames, real.r3, real.r4);
      final dbg = _debugCheck(real.v3Lines, real.v4Lines, mirror);
      fidTotal++;
      if (mirror['fidelityPass'] == true) fidPass++;
      if (dbg['v3AlineMatch'] == true) dbgV3Pass++;
      if (dbg['v4AlineMatch'] == true) dbgV4Pass++;
      String attrib(String ver) {
        final detected =
            (ver == 'v3' ? real.r3.combined : real.r4.combined) ==
                TriState.suspectedNystagmus;
        if (!detected) return 'not detected';
        final aAlone = mirror[ver]['aAloneCombined'] == 'suspectedNystagmus';
        return aAlone ? 'A' : 'B';
      }

      final a3 = attrib('v3'), a4 = attrib('v4');
      if (a3 == 'A') v3A++;
      if (a3 == 'B') v3B++;
      if (a4 == 'A') v4A++;
      if (a4 == 'B') v4B++;
      Map<String, dynamic> chanSummary(String ver, String ax) {
        final segs =
            mirror[ver][ax == 'H' ? 'h' : 'v']['segments'] as List;
        return {
          'aAloneTri': (mirror[ver][ax == 'H' ? 'h' : 'v']['aAlone']
              as Map)['tri'],
          'aAloneBeats': (mirror[ver][ax == 'H' ? 'h' : 'v']['aAlone']
              as Map)['beats'],
          'segments': [
            for (final s in segs)
              {
                'segIndex': s['segIndex'], 'durSec': s['durSec'],
                'channel': s['channel'], 'beats': s['beats'],
                'suspectedA': s['suspectedA'],
                'verifiedBeatCount': s['verifiedBeatCount'],
                'channelB': s['channelB'],
              }
          ],
        };
      }

      items.add({
        'id': id, 'freqHz': t.$2, 'truthDir': t.$3,
        'nFrames': frames.length,
        'real': _bothMap(real.r3, real.r4),
        'mirrorCombined': {
          'v3': mirror['v3']['combined'], 'v4': mirror['v4']['combined'],
        },
        'mirrorAAaloneCombined': {
          'v3': mirror['v3']['aAloneCombined'],
          'v4': mirror['v4']['aAloneCombined'],
        },
        'attribution': {'v3': a3, 'v4': a4},
        'channels': {
          'v3': {'H': chanSummary('v3', 'H'), 'V': chanSummary('v3', 'V')},
          'v4': {'H': chanSummary('v4', 'H'), 'V': chanSummary('v4', 'V')},
        },
        'fidelityPass': mirror['fidelityPass'],
        'fidelityDiffs': mirror['fidelityDiffs'],
        'debugCheck': {
          'v3AlineMatch': dbg['v3AlineMatch'],
          'v4AlineMatch': dbg['v4AlineMatch'],
        },
      });
      // ignore: avoid_print
      print('TASK2 $id v3=$a3 v4=$a4 fid=${mirror['fidelityPass']}');
    }
    // Spotlight: expected cycles at truth frequency over judged duration.
    Map<String, dynamic> spotlight(String id) {
      final it = items.firstWhere((e) => e['id'] == id);
      final out = <String, dynamic>{'id': id};
      for (final ver in ['v3', 'v4']) {
        final verOut = <String, dynamic>{};
        for (final ax in ['H', 'V']) {
          final ch = (it['channels'] as Map)[ver][ax] as Map;
          double judgedDur = 0;
          for (final s in ch['segments'] as List) {
            judgedDur += (s['durSec'] as double);
          }
          verOut[ax] = {
            'aAloneTri': ch['aAloneTri'],
            'aAloneBeats': ch['aAloneBeats'],
            'judgedDurSec': judgedDur,
            'expectedCyclesAtTruthFreq':
                judgedDur * (it['freqHz'] as double),
            'segments': ch['segments'],
          };
        }
        out[ver] = verOut;
      }
      return out;
    }

    final doc = {
      'task': 'task2_leg5_ab_attribution',
      'method': {
        'attribution': 'Mirror Channel A alone on the same input: if '
            'A-alone detects (combined suspected) the detection is '
            'attributed to A; if the full detector detects but A-alone '
            'does not, it is attributed to B. Dart results do not record '
            'the trigger channel, so attribution is by mirror.',
        'limits': 'Attribution inherits mirror fidelity (gated 100% on '
            'these 32 items). A detection attributed to B means no '
            'Channel-A path reaches the axis verdict; a B verdict still '
            'passes through A-stage candidate machinery (cand/loose) '
            'before the fallback.',
      },
      'fidelity': {
        'items': fidTotal, 'pass': fidPass,
        'debugV3AlinePass': dbgV3Pass, 'debugV4AlinePass': dbgV4Pass,
      },
      'summary': {
        'v3Detected': v3A + v3B, 'v3A': v3A, 'v3B': v3B,
        'v4Detected': v4A + v4B, 'v4A': v4A, 'v4B': v4B,
      },
      'spotlight': {
        'pos_f1p0_le_s40_a100': spotlight('pos_f1p0_le_s40_a100'),
        'pos_f2p0_le_s20_a50': spotlight('pos_f2p0_le_s20_a50'),
        'pos_f2p0_ri_s20_a100': spotlight('pos_f2p0_ri_s20_a100'),
        'pos_f3p5_ri_s40_a50': spotlight('pos_f3p5_ri_s40_a50'),
      },
      'items': items,
    };
    _writeJson('diag_task2_ab.json', doc);
    // ignore: avoid_print
    print('TASK2_SUMMARY fidelity=$fidPass/$fidTotal '
        'v3 A=$v3A B=$v3B | v4 A=$v4A B=$v4B');
    expect(fidPass, fidTotal, reason: 'v3/v4 mirror fidelity must be 100%');
    expect(dbgV3Pass, fidTotal, reason: 'v3 debug A-lines must match mirror');
    expect(dbgV4Pass, fidTotal, reason: 'v4 debug A-lines must match mirror');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('task3 regression false positives', () {
    var fidPass = 0, fidTotal = 0;
    // --- 3.1 neg_pursuit06, regenerated exactly as leg 6 --------------
    final pursuitFrames = _synth(
        dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.6 * t),
        sigmaUnits: 0.10,
        seed: 7);
    final realP = _runReal(pursuitFrames);
    final mirP = _mirrorBoth(pursuitFrames, realP.r3, realP.r4);
    final dbgP = _debugCheck(realP.v3Lines, realP.v4Lines, mirP);
    fidTotal++;
    if (mirP['fidelityPass'] == true) fidPass++;
    // Leg-6 row (leg6_grid.json): v3 notSeen/0, v4 suspected/5/right.
    final pursuitMatch = _triName(realP.r3.combined) == 'notSeen' &&
        realP.r3.horizontal.beatCount == 0 &&
        _triName(realP.r4.combined) == 'suspectedNystagmus' &&
        realP.r4.horizontal.beatCount == 5 &&
        realP.r4.horizontal.fastPhaseDirection == 'right';
    // --- 3.2 pos_f3p5_le_s10_a100, step-12 replay frames --------------
    final dir3 = '$_dataRoot/replay/out_step12/frames';
    final f3Frames =
        _loadFramesFile('$dir3/pos_f3p5_le_s10_a100.frames.json');
    final realF = _runReal(f3Frames);
    final mirF = _mirrorBoth(f3Frames, realF.r3, realF.r4);
    final dbgF = _debugCheck(realF.v3Lines, realF.v4Lines, mirF);
    fidTotal++;
    if (mirF['fidelityPass'] == true) fidPass++;
    // Leg-3 row (leg3_step12.json): v3 notSeen 0/0; v4 H notSeen 0,
    // V suspected 3 beats dir up, slowV 0.0295.
    final f3Match = _triName(realF.r3.combined) == 'notSeen' &&
        _triName(realF.r4.combined) == 'suspectedNystagmus' &&
        realF.r4.vertical.beatCount == 3 &&
        realF.r4.vertical.fastPhaseDirection == 'up' &&
        realF.r4.horizontal.beatCount == 0;
    final doc = {
      'task': 'task3_regression_beats',
      'method': {
        'neg_pursuit06': 'Regenerated with the grid generator copied '
            'verbatim from test/audit_grid_test.dart (0.6 Hz sine, '
            'amplitude 0.10 u, sigma 0.10, seed 7, 15 s, 20 fps, 3 '
            'blinks). Expected row from leg6_grid.json: v3 notSeen/0, '
            'v4 suspected/5/right.',
        'pos_f3p5_le_s10_a100': 'Step-12 replay frames '
            '(/root/fm3/replay/out_step12/frames). Expected row from '
            'leg3_step12.json: v3 notSeen; v4 H 0, V suspected 3/up.',
        'perBeat': 'verifiedBeat rows carry the verifying interval slope '
            'and the vFast/FSVR computed around that interval\'s a-beat '
            '(source computes vFast/FSVR for the interval\'s a-beat only); '
            'role a/b and vFastOfT name which beat the vFast belongs to.',
      },
      'fidelity': {'items': fidTotal, 'pass': fidPass},
      'neg_pursuit06': {
        'leg6RowMatch': pursuitMatch,
        'real': _bothMap(realP.r3, realP.r4),
        'mirrorCombined': {
          'v3': mirP['v3']['combined'], 'v4': mirP['v4']['combined'],
        },
        'fidelityPass': mirP['fidelityPass'],
        'fidelityDiffs': mirP['fidelityDiffs'],
        'debugCheck': {
          'v3AlineMatch': dbgP['v3AlineMatch'],
          'v4AlineMatch': dbgP['v4AlineMatch'],
        },
        'v4HSegments': mirP['v4']['h']['segments'],
        'v4VSegments': mirP['v4']['v']['segments'],
        'v3HSegments': [
          for (final s in mirP['v3']['h']['segments'] as List)
            {
              'segIndex': s['segIndex'], 'durSec': s['durSec'],
              'candCount': s['candCount'],
              'candLooseCount': s['candLooseCount'],
              'looseSameSign': s['looseSameSign'],
              'consistency': s['consistency'],
              'beatCount': s['beatCount'], 'verified': s['verified'],
              'verifyRate': s['verifyRate'],
              'suspectedA': s['suspectedA'], 'channel': s['channel'],
              'beats': s['beats'], 'channelB': s['channelB'],
            }
        ],
      },
      'pos_f3p5_le_s10_a100': {
        'leg3RowMatch': f3Match,
        'real': _bothMap(realF.r3, realF.r4),
        'mirrorCombined': {
          'v3': mirF['v3']['combined'], 'v4': mirF['v4']['combined'],
        },
        'fidelityPass': mirF['fidelityPass'],
        'fidelityDiffs': mirF['fidelityDiffs'],
        'debugCheck': {
          'v3AlineMatch': dbgF['v3AlineMatch'],
          'v4AlineMatch': dbgF['v4AlineMatch'],
        },
        'v4HSegments': mirF['v4']['h']['segments'],
        'v4VSegments': mirF['v4']['v']['segments'],
        'v3VSegments': [
          for (final s in mirF['v3']['v']['segments'] as List)
            {
              'segIndex': s['segIndex'], 'durSec': s['durSec'],
              'candCount': s['candCount'],
              'candLooseCount': s['candLooseCount'],
              'looseSameSign': s['looseSameSign'],
              'consistency': s['consistency'],
              'beatCount': s['beatCount'], 'verified': s['verified'],
              'verifyRate': s['verifyRate'],
              'suspectedA': s['suspectedA'], 'channel': s['channel'],
              'beats': s['beats'], 'channelB': s['channelB'],
            }
        ],
      },
    };
    _writeJson('diag_task3_beats.json', doc);
    // ignore: avoid_print
    print('TASK3_SUMMARY fidelity=$fidPass/$fidTotal '
        'pursuitMatch=$pursuitMatch f3Match=$f3Match '
        'dbgV4P=${dbgP['v4AlineMatch']} dbgV4F=${dbgF['v4AlineMatch']}');
    expect(pursuitMatch, isTrue,
        reason: 'regenerated neg_pursuit06 must match the leg6 row');
    expect(f3Match, isTrue,
        reason: 'pos_f3p5_le_s10_a100 must match the leg3 row');
    expect(fidPass, fidTotal, reason: 'v3/v4 mirror fidelity must be 100%');
    expect(dbgP['v4AlineMatch'], isTrue);
    expect(dbgF['v4AlineMatch'], isTrue);
  }, timeout: const Timeout(Duration(minutes: 30)));
}
