// Diagnostic ONLY for the v4.1d backtest (Step 3d follow-up).
//
// Explains, per target item, WHY v4.1d behaves the way the leg JSONs show:
//   * neg_pursuit06 seed-21 (the v4.1 Channel B false positive): the
//     conc hard gate (conc >= 0.65 prerequisite) must now close it —
//     fold condition, step / conc;
//   * neg_pursuit06 seed-7 (the v4 A1 false positive): the v4.1d
//     high-noise single-beat gate must now close it — at fused
//     sigma > 0.05 on the b1b2 path A1/A2 verdicts are never produced
//     and Channel B (foldFail, conc 0.0) makes the verdict. This
//     REPLACES the v4.1c Fix 3 extrapolation guard, which Step 3c
//     showed to be a two-way candidate reshuffle (it closed seed 7
//     but opened the headDrift FP and flipped 5 Hz 0.12/+1);
//   * neg_headDrift seed-21 (the v4.1c Fix 3 false positive): the
//     high-noise gate must now close it — A1's 3-beat would-be verdict
//     is suppressed and Channel B (noPeak on both segments) makes the
//     verdict;
//   * the 5 Hz 0.12/+1 direction flip (v4.1c A1 3 beats right
//     overriding B 74 beats left): the high-noise gate must restore
//     B 74 beats left, since A1 no longer pre-empts B at sigma > 0.05;
//   * the 2 lost 0.5 Hz detections (L05, X05): the Fix 2a rollback
//     (right-dip check deleted) must restore the lag-37 fold path;
//   * the 3 restored detections (nysV 1 Hz shoulder peak, 6 Hz x2 harmonic
//     fold, nys30 3.5 Hz sine-gate kill): the main-peak fallback and
//     the conc hard gate must keep them restored (unchanged from v4.1c);
//   * the envelope / leg-5 gains: window-max r2x vs v4 single-point r2x.
//
// Read-only: no change to lib/iris_waveform_v3.dart, v4 or v4.1d.
// Mirror fidelity gate: the mirror's B peak (peakLag / periodLag / r2x)
// must match the v4.1d debug line on every target segment; the mirror's
// v4-style (argmax + shoulder slide + single-point r2x) verdict must match
// the v4 verdict recorded in leg6_grid.json / leg5_eye_frontend.json.
// Step 3 (v4.1) diag outputs are frozen in diag_v41_fp.json; Step 3b
// (v4.1b) diag outputs are frozen in diag_v41b_fp.json; Step 3c (v4.1c)
// diag outputs are frozen in diag_v41c_fp.json; this run
// writes diag_v41d_fp.json.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:dizzy_today/iris_waveform_v4.dart';
import 'package:dizzy_today/iris_waveform_v4_1.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dataRoot =>
    Platform.environment['FM3_DATA_ROOT'] ?? '/root/fm3';
String get _outDir =>
    Platform.environment['V4_1_DIAG_OUT_DIR'] ??
    '/root/fm3/v4_backtest/v4_1_eval_out';

List<FrameLandmarks> _loadFrames(String path) {
  final content = File(path).readAsStringSync();
  return framesFromJson(content);
}

void _writeDoc(String name, Map<String, dynamic> doc) {
  final dir = Directory(_outDir);
  if (!dir.existsSync()) dir.createSync(recursive: true);
  File('${dir.path}/$name').writeAsStringSync(
      const JsonEncoder.withIndent(' ').convert(doc));
  // ignore: avoid_print
  print('WROTE $name');
}

// ---- synthetic grid generator, verbatim from test/audit_grid_test.dart ----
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

// ---- mirror helpers (copied from iris_v4_waveform_anatomy_test.dart) ----
double _med(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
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

class _Prep {
  final List<double?> pos;
  final List<double> weight;
  final List<int> validIdx;
  final double validFraction;
  final double sigma;
  final List<List<int>> segments;
  final double medianGapMs;
  final String fail;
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

// Rolling-median detrend, +-1.25 s (identical in v3 and v4/v4.1).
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

// ---- Mirror of Channel B (v4-style and v4.1d-style peak pick + evalFold) ----
// Operates on one >= 6 s segment's detrended series. Mirrors
// iris_waveform_v4.dart tryRange (v4-style branch) and
// iris_waveform_v4_1.dart tryRange (v4.1d-style branch) expression by
// expression, including the foldScore refinement scan, the half-period
// retry and the off-period null control.
class _MirrorB {
  final List<double> t; // seconds
  final List<double> d; // detrended
  final List<double> w;
  final double sigma;
  final double dt;
  final double durSec;
  _MirrorB(this.t, this.d, this.w, this.sigma, this.dt, this.durSec);

  int get m => t.length;

  double acf(List<double> dd, double varSum, int lag) {
    double s = 0;
    for (int i = 0; i + lag < m; i++) s += dd[i] * dd[i + lag];
    return s / varSum;
  }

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
      while (binCnt[(b - back) % bins] == 0 && back <= bins) back++;
      var fwd = 1;
      while (binCnt[(b + fwd) % bins] == 0 && fwd <= bins) fwd++;
      final vb = pr[(b - back) % bins];
      final vf = pr[(b + fwd) % bins];
      pr[b] = vb + (vf - vb) * back / (back + fwd);
    }
    return pr;
  }

  Map<String, dynamic> evalFold(double period, {bool concHardGate = false}) {
    final bn = math.max(4, math.min(24, (period / dt).round()));
    final pr = fold(period, bn);
    final samplesPerBin = m / bn;
    final binNoise = sigma / math.sqrt(samplesPerBin);
    final diffs = [for (int b = 0; b < bn; b++) pr[(b + 1) % bn] - pr[b]];
    var stepBin = 0;
    for (int b = 1; b < bn; b++) {
      if (diffs[b].abs() > diffs[stepBin].abs()) stepBin = b;
    }
    final step = diffs[stepBin];
    final stepThresh = math.max(3 * binNoise * 1.414, 0.010);
    if (step.abs() < stepThresh) {
      return {
        'ok': false, 'step': step, 'stepThresh': stepThresh,
        'secondStep': false, 'conc': 0.0, 'concOk': false,
        'lsSlope': 0.0, 'lsOk': false, 'cycles': 0, 'bn': bn,
      };
    }
    var retOpp = 0.0, retSame = 0.0, maxRet = 0.0;
    for (int b = 0; b < bn; b++) {
      if (b == stepBin) continue;
      final dv = diffs[b];
      if (dv * step < 0) retOpp += dv.abs(); else retSame += dv.abs();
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
    // Conc hard gate (v4.1d mirror, unchanged from v4.1c): conc >= 0.65 is a hard prerequisite
    // on the b1b2 path; lsOk may only excuse a single-bin secondStep
    // spike when conc >= 0.65. The v4.1b stepAsym sine block is deleted:
    // Step 3b mirror-verified it measures bin noise, not sine symmetry
    // (FP 2.16 vs true 1.57, inverted). maxOppBin / stepAsym are still
    // computed and reported for the record, but no longer gate anything.
    var maxOppBin = 0.0;
    for (int b = 0; b < bn; b++) {
      if (b == stepBin) continue;
      final dv = diffs[b];
      if (dv * step < 0 && dv.abs() > maxOppBin) maxOppBin = dv.abs();
    }
    final stepAsym = step.abs() / math.max(maxOppBin, 1e-9);
    // Gated on concHardGate (== v41Style): the lib gates the conc hard
    // gate on config.b1b2, so the v4-style branch must not apply it.
    final ok = !concHardGate
        ? (concOk || lsOk)
        : (conc >= 0.65) && (!secondStep || lsOk);
    return {
      'ok': ok, 'step': step, 'stepThresh': stepThresh,
      'secondStep': secondStep, 'conc': conc, 'concOk': concOk,
      'lsSlope': lsSlope, 'lsOk': lsOk, 'lsOkGated': concHardGate ? ok : lsOk,
      'maxOppBin': maxOppBin, 'stepAsym': stepAsym,
      'cycles': (durSec / period).floor(), 'bn': bn,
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

  // Full tryRange mirror for one range. Returns null when no peak passes
  // the gates; otherwise the B verdict for this range.
  Map<String, dynamic>? tryRange(int lagMin, int lagMax,
      {required bool v41Style, int? trueLag}) {
    if (lagMax <= lagMin + 2) return null;
    final mean = d.reduce((a, b) => a + b) / m;
    final dd = [for (final v in d) v - mean];
    final varSum = dd.fold(0.0, (s, v) => s + v * v);
    if (varSum < 1e-12) return null;
    double a(int lag) => acf(dd, varSum, lag);

    // v4.1c: r2x window-maximum helper (mirror of the lib's r2xWindow).
    double r2xWindow(int lag) {
      final tol = math.max(1, (0.10 * lag).round());
      var r = -1.0;
      for (int l = math.max(1, 2 * lag - tol);
          l <= math.min(m - 1, 2 * lag + tol);
          l++) {
        if (a(l) > r) r = a(l);
      }
      return r;
    }

    final out = <String, dynamic>{'lagMin': lagMin, 'lagMax': lagMax};
    // True-lag probe (for loss/gain explanation).
    if (trueLag != null && trueLag >= lagMin && trueLag <= lagMax) {
      var minLeft = double.infinity;
      for (int j = 1; j < trueLag; j++) {
        if (a(j) < minLeft) minLeft = a(j);
      }
      out['trueLag'] = trueLag;
      out['trueAcf'] = a(trueLag);
      out['trueStrictMax'] =
          a(trueLag) > a(trueLag - 1) && a(trueLag) >= a(trueLag + 1);
      out['trueProm'] = a(trueLag) - minLeft;
      out['trueAcfPrev'] = a(trueLag - 1);
      out['trueAcfNext'] = a(trueLag + 1);
    }

    int periodLag;
    double bestR;
    // Main (largest-R) peak lag; v41 branch only. Hoisted so the v4.1c
    // main-peak fallback dispatch below the branch can see it.
    var mainLag = -1;
    // Main peak R; v41 branch only, hoisted for the same dispatch.
    var peakR = 0.0;
    if (!v41Style) {
      // v4: argmax, slide to first lag with acf >= 0.8*bestR, boundary guard,
      // single-point r2x.
      var bestLag = -1;
      bestR = 0.0;
      for (int lag = lagMin; lag <= lagMax; lag++) {
        final r = a(lag);
        if (r > bestR) { bestR = r; bestLag = lag; }
      }
      if (bestLag < 0 || bestR < 0.15) return {...out, 'peak': 'none'};
      var lagStar = bestLag;
      for (int lag = lagMin; lag <= lagMax; lag++) {
        if (a(lag) >= 0.8 * bestR) { lagStar = lag; break; }
      }
      if (lagStar <= lagMin + 1) {
        final strictPeak = lagStar + 1 <= lagMax &&
            a(lagStar) > a(lagStar + 1) + 0.05;
        final aboveBoundary =
            lagStar > lagMin && a(lagStar) > a(lagMin) + 0.05;
        if (!strictPeak && !aboveBoundary) {
          return {...out, 'peak': 'boundaryFail', 'bestLag': bestLag,
            'bestR': bestR, 'lagStar': lagStar};
        }
      }
      if (2 * lagStar <= lagMax && a(2 * lagStar) < 0.35 * bestR) {
        return {...out, 'peak': 'r2xFail', 'bestLag': bestLag,
          'bestR': bestR, 'lagStar': lagStar,
          'r2xSingle': a(2 * lagStar)};
      }
      periodLag = lagStar;
      out['bestLag'] = bestLag;
      out['bestR'] = bestR;
      out['lagStar'] = lagStar;
      out['r2xSingle'] =
          2 * lagStar <= lagMax ? a(2 * lagStar) : null;
      out['peak'] = 'found';
    } else {
      // v4.1d B1/B2fix: collect ALL strict local maxima with prom >= 0.10;
      // main (largest) peak still needs prom >= 0.15; period = the
      // SMALLEST-lag strict local peak with acf >= 0.75*bestR and
      // prom >= 0.12 (fundamental recovery; no peakLag/2 halving, no
      // shoulder slide). The v4.1c right-dip check is DELETED in v4.1d
      // (Step 3c: net negative) — the earliest qualified peak is taken
      // dip-free again. r2x = window maximum around 2*periodLag.
      final peaks = <({int lag, double r, double prom})>[];
      for (int k = lagMin; k <= lagMax; k++) {
        final r = a(k);
        if (r < 0.15) continue;
        final strict = a(k) > a(k - 1) && a(k) >= a(k + 1);
        if (!strict) continue;
        var minLeft = double.infinity;
        for (int j = 1; j < k; j++) {
          if (a(j) < minLeft) minLeft = a(j);
        }
        final prom = a(k) - minLeft;
        if (prom < 0.10) continue;
        peaks.add((lag: k, r: r, prom: prom));
      }
      int? peakLag;
      peakR = 0.0;
      var peakProm = 0.0;
      for (final pk in peaks) {
        if (pk.r > peakR) { peakR = pk.r; peakLag = pk.lag; peakProm = pk.prom; }
      }
      if (peakLag == null || peakR < 0.15 || peakProm < 0.15) {
        return {...out, 'peak': 'none'};
      }
      mainLag = peakLag;
      periodLag = peakLag;
      for (final pk in peaks) {
        if (pk.r >= 0.75 * peakR && pk.prom >= 0.12) {
          periodLag = pk.lag;
          break;
        }
      }
      final r2x = r2xWindow(periodLag);
      if (r2x < 0.35 * peakR) {
        return {...out, 'peak': 'r2xFail', 'peakLag': peakLag,
          'peakR': peakR, 'prom': peakProm, 'periodLag': periodLag,
          'r2x': r2x};
      }
      out['peakLag'] = peakLag;
      out['peakR'] = peakR;
      out['prom'] = peakProm;
      out['periodLag'] = periodLag;
      out['r2x'] = r2x;
      out['peak'] = 'found';
    }

    // FoldScore refinement scan (+-12%, then +-1%) + evalFold + half retry
    // + off-period null control (identical in v4 and v4.1d for std ranges),
    // extracted into foldAt so the v4.1d branch can fall back to the main
    // peak when the earliest qualified peak's fold fails (mirror of the
    // lib's foldAt dispatch).
    Map<String, dynamic> foldAt(int lag) {
      var periodSec = lag * dt;
      {
        var bestScore = double.negativeInfinity;
        void scan(double centre, double lo, double hi, int steps) {
          for (int s = 0; s <= steps; s++) {
            final cand = centre * (lo + (hi - lo) * s / steps);
            final sc = foldScore(cand);
            if (sc > bestScore) { bestScore = sc; periodSec = cand; }
          }
        }
        scan(lag * dt, 0.88, 1.12, 24);
        scan(periodSec, 0.99, 1.01, 12);
      }
      var ev = evalFold(periodSec, concHardGate: v41Style);
      if (!ev['ok'] && ev['secondStep']) {
        var half = periodSec / 2;
        var bestScore = double.negativeInfinity;
        for (int s = 0; s <= 12; s++) {
          final cand = half * (0.97 + 0.06 * s / 12);
          final sc = foldScore(cand);
          if (sc > bestScore) { bestScore = sc; half = cand; }
        }
        final ev2 = evalFold(half, concHardGate: v41Style);
        if (ev2['ok']) { periodSec = half; ev = ev2; }
      }
      if (ev['ok']) {
        var maxOff = 0.0;
        for (final f in [0.83, 1.19, 1.47]) {
          final off = evalFold(periodSec * f, concHardGate: v41Style);
          if ((off['step'] as double).abs() > maxOff) {
            maxOff = (off['step'] as double).abs();
          }
        }
        if ((ev['step'] as double).abs() < 1.8 * maxOff) {
          return {...out, 'fold': ev, 'periodSec': periodSec,
            'verdict': 'nullControlFail', 'maxOffStep': maxOff};
        }
      }
      if (!ev['ok'] || (ev['cycles'] as int) < 6) {
        return {...out, 'fold': ev, 'periodSec': periodSec,
          'verdict': 'foldFail'};
      }
      return {...out, 'fold': ev, 'periodSec': periodSec,
        'verdict': 'pass', 'cycles': ev['cycles']};
    }

    if (v41Style) {
      final first = foldAt(periodLag);
      if (first['verdict'] == 'pass') return first;
      if (periodLag != mainLag) {
        final r2xF = r2xWindow(mainLag);
        if (r2xF >= 0.35 * peakR) {
          final fb = foldAt(mainLag);
          if (fb['verdict'] == 'pass') return fb;
        }
      }
      return first;
    }
    return foldAt(periodLag);
  }
}

List<String> _captureDebug(
    List<FrameLandmarks> frames, V41Config cfg) {
  final lines = <String>[];
  final prev = irisV41Debug;
  irisV41Debug = (s) => lines.add(s);
  try {
    analyzeIrisSeriesV41(frames, cfg);
  } finally {
    irisV41Debug = prev;
  }
  return lines;
}

Map<String, dynamic>? _parseBLine(String line) {
  // B_v41 std range=4..20 peakLag=5 peakR=0.492 prom=0.668 periodLag=5 r2x=0.258
  // B_v41 std range=3..19 noPeak
  final m = RegExp(r'B_v41 (std|slow) range=(\d+)\.\.(\d+) (.*)').firstMatch(line);
  if (m == null) return null;
  final rest = m.group(4)!;
  if (rest.startsWith('noPeak')) {
    return {'kind': m.group(1), 'lagMin': int.parse(m.group(2)!),
      'lagMax': int.parse(m.group(3)!), 'peak': 'none'};
  }
  final kv = <String, String>{};
  for (final part in rest.split(' ')) {
    final i = part.indexOf('=');
    if (i > 0) kv[part.substring(0, i)] = part.substring(i + 1);
  }
  return {'kind': m.group(1), 'lagMin': int.parse(m.group(2)!),
    'lagMax': int.parse(m.group(3)!), 'peak': 'found',
    'peakLag': int.parse(kv['peakLag']!), 'peakR': double.parse(kv['peakR']!),
    'prom': double.parse(kv['prom']!),
    'periodLag': int.parse(kv['periodLag']!),
    'r2x': double.parse(kv['r2x']!)};
}

void main() {
  test('v4.1d flip / FP diagnostic mirror', () {
    final targets = <Map<String, dynamic>>[
      {
        'id': 'P21_neg_pursuit06_s0.10_seed21', 'kind': 'pursuit',
        'frames': _synth(
            dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.6 * t),
            sigmaUnits: 0.10, seed: 21),
        'trueLag': 33,
        // v4.1d EXPECTED: CLOSED by the conc hard gate. Mirror fold:
        // step=0.1731, conc=0.62 (< 0.65), lsOk true -> ok=false on the
        // b1b2 path (lsOk can no longer bypass conc < 0.65). The v4.1b
        // sine block failed here (stepAsym=2.16 >= 1.6, gate let it
        // through); see v4_1b report §7/§10 for the falsified premise.
        'expV4': 'notSeen', 'expFull': 'notSeen',
        'expFullBeats': 0, 'expFullCh': 'none',
      },
      {
        'id': 'P7_neg_pursuit06_s0.10_seed7', 'kind': 'pursuit',
        'frames': _synth(
            dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.6 * t),
            sigmaUnits: 0.10, seed: 7),
        'trueLag': 33,
        // v4.1d EXPECTED: CLOSED by the high-noise single-beat gate
        // (replaces the v4.1c Fix 3 extrapolation guard): fused
        // sigma ~0.10 > 0.05 on the b1b2 path, so A1/A2 verdicts are
        // never produced and Channel B makes the verdict — B foldFails
        // here (conc 0.0). v4 (un-gated) still detects it: this is the
        // v4-vs-v4.1d difference the gate is for. The A1 debug line
        // still records what A1 would have said (suspectedA1=true,
        // highNoiseGate=true); only the verdict is suppressed.
        'expV4': 'suspectedNystagmus', 'expFull': 'notSeen',
        'expFullBeats': 0, 'expFullCh': 'none',
      },
      {
        'id': 'F5_nys_5Hz_exc0.08_s0.01_sign-1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(5.0, 0.08, -1), sigmaUnits: 0.01),
        'trueLag': 4,
        // v4.1b prediction: strict routing restores B 74 beats right.
        'expV4': 'suspectedNystagmus', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 74, 'expFullCh': 'B',
      },
      {
        'id': 'L5a_nys_5Hz_exc0.03_s0.03_sign-1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(5.0, 0.03, -1), sigmaUnits: 0.03),
        'trueLag': 4,
        // v4.1b prediction: earliest-peak recovery (lag 16 -> lag 4).
        'expV4': 'suspectedNystagmus', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 75, 'expFullCh': 'B',
      },
      {
        'id': 'L05_nys_0.5Hz_exc0.2_s0.10_sign+1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(0.5, 0.20, 1), sigmaUnits: 0.10),
        'trueLag': 40,
        // v4.1d EXPECTED: RESTORED (suspected, 7 beats, B) — the Fix 2a
        // rollback deletes the right-dip check, so the earliest
        // qualified peak lag 37 is taken again (fold step -0.2089,
        // conc 0.73, passes the null control) instead of being pushed
        // to the true-period lag 40, whose fold failed downstream in
        // v4.1c (null control missed by 2%). v4.1b value, recovered.
        'expV4': 'suspectedNystagmus', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 7, 'expFullCh': 'B',
      },
      {
        'id': 'X05_nys_0.5Hz_exc0.12_s0.10_sign-1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(0.5, 0.12, -1), sigmaUnits: 0.10),
        'trueLag': 40,
        // v4.1d MEASURED (diag run 2, fidelity 0 fails): STILL LOST
        // (notSeen) — the Fix 2a rollback DOES restore the earliest-peak
        // pick (periodLag=38; the v4-style slide picked 37, but B1's
        // strict-local-max rule picks 38 — lag 37 is not a qualified
        // strict local peak in this cell's ACF), but the lag-38 fold
        // itself fails the conc hard gate by 0.0043: step=-0.1250,
        // conc=0.6457 (< 0.65), secondStep=false, lsOk=true. Under v4's
        // (concOk || lsOk) it passed via lsOk; under Fix 1's hard gate
        // (conc >= 0.65) && (!secondStep || lsOk) it fails. The Fix 2b
        // fallback to peakLag=40 then fails at the step threshold (as
        // in v4.1c: step -0.0772 < ~0.09). So X05's non-restoration is
        // a Fix 1 interaction, not a Fix 2a failure — and a second
        // threshold-fragility case next to G05 (conc 0.656, passes by
        // 0.006). This target pins the mechanism for future steps.
        'expV4': 'notSeen', 'expFull': 'notSeen',
        'expFullBeats': 0, 'expFullCh': 'none',
      },
      {
        'id': 'L5c_nysComp_5Hz_drawn0.08_s0.03_sign-1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(5.0, 0.08 * 0.35, -1), sigmaUnits: 0.03),
        'trueLag': 4,
        // v4.1b prediction: earliest-peak recovery (lag 16 -> lag 4).
        'expV4': 'suspectedNystagmus', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 75, 'expFullCh': 'B',
      },
      {
        'id': 'G3_nys_3Hz_exc0.05_s0.03_sign+1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(3.0, 0.05, 1), sigmaUnits: 0.03),
        'trueLag': 7,
        'expV4': 'notSeen', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 44, 'expFullCh': 'B',
      },
      {
        'id': 'G05_nys_0.5Hz_exc0.05_s0.03_sign-1', 'kind': 'nys',
        'frames': _synth(
            dispH: _saw(0.5, 0.05, -1), sigmaUnits: 0.03),
        'trueLag': 40,
        'expV4': 'notSeen', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 7, 'expFullCh': 'B',
      },
      {
        'id': 'L5f_leg5_f1p0_ri_s10_a100', 'kind': 'frontend',
        'frames': _loadFrames(
            '$_dataRoot/v4_backtest/inputs/b2/pos_f1p0_ri_s10_a100.frames.json'),
        'trueLag': 20,
        'expV4': 'suspectedNystagmus', 'expFull': 'notSeen',
        'expFullBeats': 0, 'expFullCh': 'none',
      },
      {
        'id': 'G35_leg5_f3p5_ri_s20_a100', 'kind': 'frontend',
        'frames': _loadFrames(
            '$_dataRoot/v4_backtest/inputs/b2/pos_f3p5_ri_s20_a100.frames.json'),
        'trueLag': 6,
        'expV4': 'notSeen', 'expFull': 'suspectedNystagmus',
        'expFullBeats': 52, 'expFullCh': 'B',
      },
    ];

    var fidelityFails = 0;
    final rows = <Map<String, dynamic>>[];
    for (final tgt in targets) {
      final frames = tgt['frames'] as List<FrameLandmarks>;
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final rFull = analyzeIrisSeriesV41(frames);
      final rB1B2 =
          analyzeIrisSeriesV41(frames, V41Config.b1b2Only);
      final dbgFull = _captureDebug(frames, V41Config.full);
      final dbgB1B2 = _captureDebug(frames, V41Config.b1b2Only);

      // Real-detector guard: the regenerated / loaded series must
      // reproduce the leg JSON numbers.
      expect(r4.horizontal.triState.name, tgt['expV4'],
          reason: '${tgt['id']} v4 must reproduce the leg JSON');
      expect(rFull.combined.name, tgt['expFull'],
          reason: '${tgt['id']} v41full must reproduce the leg JSON');
      expect(rFull.horizontal.beatCount + rFull.vertical.beatCount,
          tgt['expFullBeats'],
          reason: '${tgt['id']} v41full beats must reproduce the leg JSON');

      // Mirror B on every >= 6 s H segment.
      final prep = _prep(frames, true);
      final segRows = <Map<String, dynamic>>[];
      for (final seg in prep.segments) {
        final t = [
          for (final i in seg) frames[i].tMs / 1000.0
        ];
        final durSec = t.last - t.first;
        if (durSec < 6) continue;
        final p = [for (final i in seg) prep.pos[i]!];
        final w = [for (final i in seg) prep.weight[i]];
        final d = _detrend(t, p);
        final gaps = [for (int i = 1; i < t.length; i++) t[i] - t[i - 1]]
          ..sort();
        final dt = gaps[gaps.length ~/ 2];
        final mb = _MirrorB(t, d, w, prep.sigma, dt, durSec);
        final lagMin = math.max(2, (0.15 / dt).ceil());
        final classicHi = math.min(mb.m ~/ 3, (1.0 / dt).floor());
        final extHi = math.min(mb.m ~/ 3, (2.0 / dt).floor());
        final trueLag = tgt['trueLag'] as int;
        segRows.add({
          'durSec': durSec, 'dt': dt, 'sigma': prep.sigma,
          'v4classic': mb.tryRange(lagMin, classicHi,
              v41Style: false, trueLag: trueLag),
          'v4ext': mb.tryRange(math.max(lagMin, classicHi + 1), extHi,
              v41Style: false, trueLag: trueLag),
          'v41classic': mb.tryRange(lagMin, classicHi,
              v41Style: true, trueLag: trueLag),
          'v41ext': mb.tryRange(math.max(lagMin, classicHi + 1), extHi,
              v41Style: true, trueLag: trueLag),
        });
      }

      // Fidelity gate: mirror v4.1d peaks vs the real debug lines. The B
      // lines are paired from a skipA run (Channel A skipped, so B runs on
      // every >= 6 s segment of both axes in order). The pairing is
      // reconstructed, not positional: a segment emits a classic line
      // always, and an extended line ONLY when the classic tryRange
      // returned null (fold fail / no peak); the V-axis lines follow all
      // H lines, so consuming exactly the H-expected count in order is
      // the correct alignment.
      final dbgSkipA = _captureDebug(
          frames, const V41Config(skipA: true));
      final bLinesSkipA = dbgSkipA
          .where((l) => l.startsWith('B_v41 std'))
          .map(_parseBLine)
          .whereType<Map<String, dynamic>>()
          .toList();
      final mirrorStd = <Map<String, dynamic>?>[];
      for (final s in segRows) {
        final classic = s['v41classic'] as Map<String, dynamic>?;
        mirrorStd.add(classic);
        if (classic == null || classic['verdict'] != 'pass') {
          mirrorStd.add(s['v41ext'] as Map<String, dynamic>?);
        }
      }
      final nCmp = math.min(bLinesSkipA.length, mirrorStd.length);
      if (nCmp < mirrorStd.length) {
        fidelityFails += mirrorStd.length - nCmp;
        // ignore: avoid_print
        print('FIDELITY FAIL ${tgt['id']} unpaired mirror rows: '
            'mirrorStd=${mirrorStd.length} dbgLines=${bLinesSkipA.length}');
      }
      for (int i = 0; i < nCmp; i++) {
        final dbg = bLinesSkipA[i];
        final mir = mirrorStd[i]!;
        // The lib prints the found line BEFORE the r2x check, so a debug
        // 'found' matches a mirror 'found' OR 'r2xFail' with the same
        // peakLag / periodLag / r2x / prom; debug 'none' matches mirror
        // 'none' only.
        final ok = (dbg['peak'] == 'none' && mir['peak'] == 'none') ||
            (dbg['peak'] == 'found' &&
                (mir['peak'] == 'found' || mir['peak'] == 'r2xFail') &&
                mir['peakLag'] == dbg['peakLag'] &&
                mir['periodLag'] == dbg['periodLag'] &&
                ((mir['r2x'] as double) - (dbg['r2x'] as double)).abs() <
                    0.0015 &&
                ((mir['prom'] as double) - (dbg['prom'] as double)).abs() <
                    0.0015);
        if (!ok) {
          fidelityFails++;
          // ignore: avoid_print
          print('FIDELITY FAIL ${tgt['id']} range# $i '
              'dbg=$dbg mirPeak=${mir['peak']} mirPeakLag=${mir['peakLag']} '
              'mirPeriodLag=${mir['periodLag']} mirR2x=${mir['r2x']} '
              'mirProm=${mir['prom']}');
        }
      }

      rows.add({
        'id': tgt['id'],
        'v3': r3.horizontal.triState.name,
        'v4': r4.horizontal.triState.name,
        'v4beatsH': r4.horizontal.beatCount,
        'v41full': rFull.combined.name,
        'v41fullBeatsH': rFull.horizontal.beatCount,
        'v41fullDirH': rFull.horizontal.fastPhaseDirection,
        'v41fullChH': rFull.channelH,
        'v41b1b2': rB1B2.combined.name,
        'v41b1b2BeatsH': rB1B2.horizontal.beatCount,
        'v41b1b2ChH': rB1B2.channelH,
        'aLinesFull': dbgFull
            .where((l) => l.startsWith('A1_v41') || l.startsWith('A2_v41'))
            .toList(),
        'bLinesFull': dbgFull.where((l) => l.startsWith('B_v41')).toList(),
        'bLinesB1B2': dbgB1B2.where((l) => l.startsWith('B_v41')).toList(),
        'segments': segRows,
      });
    }
    _writeDoc('diag_v41d_fp.json', {
      'test': 'v4.1d flip / FP diagnostic mirror',
      'fidelityFails': fidelityFails,
      'rows': rows,
    });
    expect(fidelityFails, 0, reason: 'mirror must match v4.1d debug lines');
  });
}
