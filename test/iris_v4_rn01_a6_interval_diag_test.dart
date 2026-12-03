// RN01 A6 per-beat interval diagnosis (2026-12-03 addendum to the closing
// supplementary). Diagnostic-only, parameters ABSOLUTELY FROZEN:
// the A6 frames file is reused as-is (no re-extraction), the frozen v4.1d
// detector is called as analyzeIrisSeriesV41(frames, V41Config.full), and
// NO判定 logic or threshold is changed — only detailed diagnostic logging
// is added. This file only READS frames and CALLS the live detector, plus
// a verbatim transcription of the A1/A2 segment pipeline.
//
// Purpose: per-interval audit of the A1/A2 verify-rate denominators on
// RN01 under A6 (full clip + longest valid segment 9854-54970 ms), for the
// paper Discussion error analysis. Four items: (1) exact valid rate,
// (2) per-beat timestamps + IBI table, (3) exact interval pass rate X/Y
// and gap to the 0.60 gate, (4) the specific reason each failed interval
// failed (first failing code check, with numeric support: invalid frames
// inside the interval, max internal valid gap, slope/FSVR/netDisp values).
//
// Method: (1) real-code runs (verbatim irisV41Debug lines) reproduce
// sprint2_detector_runs_b16.json; (2) a verbatim transcription of the
// A1/A2 pipeline (_judgeSegmentV41 stages: fusion, MAD sigma, >300 ms
// split, detrend, fitSide/stepJump, scanCandidates, localCoherent /
// localCoherentA2, Stage-9 interval verification) recomputes every A1/A2
// debug line; the test FAILS unless the transcribed lines match the
// real-code lines EXACTLY (fidelity gate). Because the transcription is
// computed per axis independently, the match also settles the axis
// attribution of each debug line.
//
// Axis attribution (emission order; analyzeIrisSeriesV41 calls the H axis
// first, all its segments in time order, then the V axis):
//   full run (2 judged segments): A1/A2 lines = [H-s1, H-s2, V-s1, V-s2].
//   longest-segment run (1 segment): A1/A2 lines = [H, V].
// NOTE: this corrects the Step 2 report's RN01 A6 row, which attributed
// the H-s2 lines (cand=93 full run; cand=96 longest segment) to the V
// axis. The A2-A5 RN01 rows are NOT affected (verified by line position:
// their quoted V lines are the 4th A1 lines = V-s2).
//
// Inputs: $FM3_DATA_ROOT/sprint_step2_out/frames/
//   RN01_DownbeatNys_MORAN.A6_pad2_c_c05.frames.json
// Outputs: rn01_a6_interval_diag.json under env V4_RN01_DIAG_OUT
// (default closing_supp_out). Data root: env FM3_DATA_ROOT
// (default /root/fm3 if present).

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:dizzy_today/iris_waveform_v4_1.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dataRoot {
  final env = Platform.environment['FM3_DATA_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  if (Directory('/root/fm3/sprint_step2_out').existsSync()) return '/root/fm3';
  return Directory.current.parent.path;
}

String get _outDir {
  final env = Platform.environment['V4_RN01_DIAG_OUT'];
  return (env != null && env.isNotEmpty) ? env : 'closing_supp_out';
}

void _writeJson(String name, Map<String, dynamic> doc) {
  Directory(_outDir).createSync(recursive: true);
  final f = File('$_outDir/$name.json');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

String _sha256(File f) {
  // Small helper: sha256 via the system tool is not available in-process;
  // the file hash is recorded by the caller from the shell instead.
  return '';
}

// ---- Transcribed helpers (verbatim from iris_waveform_v4_1.dart) ----

double _dMedian(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double? _dSigmaFromDiffs(List<double> diffs) {
  if (diffs.length < 3) return null;
  final med = _dMedian(diffs);
  final mad = _dMedian([for (final d in diffs) (d - med).abs()]);
  return (1.4826 * mad) / math.sqrt(2);
}

double _dPercentile(List<double> xs, double q) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final idx = ((q * s.length).ceil() - 1).clamp(0, s.length - 1);
  return s[idx];
}

double? _dEyeDisp(Pt? iris, Pt? inner, Pt? outer, bool horizontal) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  final cx = (inner.x + outer.x) / 2;
  final cy = (inner.y + outer.y) / 2;
  return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
}

/// Fusion transcribed from _analyzeAxisV41 step 1 (weights kept).
({List<double?> pos, List<double> weight}) _dFuseW(
    List<FrameLandmarks> frames, bool horizontal) {
  final n = frames.length;
  final pos = List<double?>.filled(n, null);
  final weight = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = _dEyeDisp(f.irisL, f.canthusLi, f.canthusLo, horizontal);
    final r = _dEyeDisp(f.irisR, f.canthusRi, f.canthusRo, horizontal);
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
  return (pos: pos, weight: weight);
}

/// MAD sigma transcribed from _analyzeAxisV41 step 2.
double? _dSigma(List<FrameLandmarks> frames, List<double?> pos) {
  final validIdx = [for (int i = 0; i < frames.length; i++) if (pos[i] != null) i];
  final gapsMs = <double>[
    for (int k = 1; k < validIdx.length; k++)
      (frames[validIdx[k]].tMs - frames[validIdx[k - 1]].tMs).toDouble()
  ];
  final medianGapMs = gapsMs.isEmpty ? 0.0 : _dMedian(gapsMs);
  final pairWindowMs = math.max(80.0, 1.6 * medianGapMs);
  final diffs = <double>[];
  for (int k = 1; k < validIdx.length; k++) {
    final a = validIdx[k - 1], b = validIdx[k];
    if (frames[b].tMs - frames[a].tMs <= pairWindowMs) {
      diffs.add(pos[b]! - pos[a]!);
    }
  }
  final sigmaEst = diffs.length >= 8 ? _dSigmaFromDiffs(diffs) : null;
  if (sigmaEst == null) return null;
  return math.max(sigmaEst, 0.004);
}

/// Judged segments transcribed from _analyzeAxisV41 step 3 + the
/// per-segment loop filters (>= 10 frames, >= 2.0 s).
List<List<int>> _dSegments(List<FrameLandmarks> frames, List<double?> pos) {
  final validIdx = [for (int i = 0; i < frames.length; i++) if (pos[i] != null) i];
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
  return [
    for (final seg in segments)
      if (seg.length >= 10 &&
          (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0 >= 2.0)
        seg
  ];
}

double _r4(double x) => double.parse(x.toStringAsFixed(4));
double _r2(double x) => double.parse(x.toStringAsFixed(2));

// ---- Per-segment A1/A2 audit (verbatim transcription of
// _judgeSegmentV41, with per-pair reason recording) ----

/// Audits one judged segment on one axis. Returns the segment record
/// including the transcribed A1/A2 debug lines (for the fidelity gate)
/// and the per-pair interval tables.
Map<String, dynamic> _auditSegment(List<FrameLandmarks> frames, List<int> seg,
    List<double?> pos, List<double> weight, double sigma) {
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];
  final highNoiseGate = sigma > 0.05; // config.b1b2 == true (V41Config.full)

  // Detrend slow postural sway with +-1.25 s rolling median.
  final halfWinMs = 1250;
  final d = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= halfWinMs) win.add(p[j]);
      if (t[j] - t[i] > 1.25) break;
    }
    d[i] = p[i] - _dMedian(win);
  }
  // Wider detrend (+-2.5 s rolling median) for A2 slow-phase verification.
  final dWide = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= 2500) win.add(p[j]);
      if (t[j] - t[i] > 2.5) break;
    }
    dWide[i] = p[i] - _dMedian(win);
  }

  double? _medianInWindow(List<double> series, double t0, double t1) {
    final vals = <double>[];
    for (int i = 0; i < m; i++) {
      if (t[i] >= t0 && t[i] <= t1) vals.add(series[i]);
    }
    return vals.isEmpty ? null : _dMedian(vals);
  }

  // Fit one-sided weighted linear slow-phase model and extrapolate to t[i].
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

  final cand = scanCandidates(stepFloor);
  final candLoose = scanCandidates(looseFloor);
  int looseSameSign = 0;
  if (candLoose.isNotEmpty) {
    final lp = candLoose.where((i) => stepJump[i] > 0).length;
    looseSameSign = math.max(lp, candLoose.length - lp);
  }

  // Stage 8 (v4): local sliding-window sign consistency (+-1.5 s, >= 0.75).
  List<int> localCoherent(List<int> cands) {
    final out = <int>[];
    for (final ci in cands) {
      final signCi = stepJump[ci] > 0 ? 1 : -1;
      int winPos = 0, winNeg = 0;
      for (final cj in cands) {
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
          out.add(ci);
        }
      }
    }
    return out;
  }

  // A2 (v4.1b): wider local-consistency window (+-6.0 s).
  List<int> localCoherentA2(List<int> cands) {
    final out = <int>[];
    for (final ci in cands) {
      final signCi = stepJump[ci] > 0 ? 1 : -1;
      int winPos = 0, winNeg = 0;
      for (final cj in cands) {
        if ((t[cj] - t[ci]).abs() <= 6.0) {
          if (stepJump[cj] > 0) {
            winPos++;
          } else {
            winNeg++;
          }
        }
      }
      final winTotal = winPos + winNeg;
      final same = signCi > 0 ? winPos : winNeg;
      if (same >= 3 && winTotal > 0 && same / winTotal >= 0.75) {
        out.add(ci);
      }
    }
    return out;
  }

  final localCoherentBeats = localCoherent(cand);

  /// Supporting data for one interval [a, b] (segment-local indices):
  /// invalid frames inside the interval and the largest internal gap
  /// between consecutive valid samples (blink / lock-loss evidence).
  Map<String, dynamic> intervalSupport(int a, int b) {
    var nConfLow = 0, nDup = 0;
    for (int j = seg[a] + 1; j < seg[b]; j++) {
      if (frames[j].confidence < 0.5) {
        nConfLow++;
      } else if (pos[j] == null) {
        nDup++;
      }
    }
    var maxGap = 0.0, maxGapAt = 0.0;
    for (int k = a; k < b; k++) {
      final g = t[k + 1] - t[k];
      if (g > maxGap) {
        maxGap = g;
        maxGapAt = t[k];
      }
    }
    return {
      'nGapFrames': nConfLow + nDup,
      'nConfLow': nConfLow,
      'nDupIdentical': nDup,
      'maxGapInsideSec': _r4(maxGap),
      'maxGapAtSec': _r2(maxGapAt),
    };
  }

  // ---- Stage 9 Channel A1 (verbatim, with per-pair audit) ----
  final verifiedBeatSet = <int>{};
  final slowSlopes = <double>[];
  int validIntervals = 0;
  int totalSameSignIntervals = 0;
  final a1Pairs = <Map<String, dynamic>>[];

  for (int k = 0; k + 1 < localCoherentBeats.length; k++) {
    final a = localCoherentBeats[k];
    final b = localCoherentBeats[k + 1];
    final signA = stepJump[a] > 0 ? 1 : -1;
    final signB = stepJump[b] > 0 ? 1 : -1;
    final gapSec = t[b] - t[a];
    final rec = <String, dynamic>{
      'pair': k,
      'tA': _r2(t[a]),
      'tB': _r2(t[b]),
      'ibiSec': _r4(gapSec),
      'signA': signA,
      'signB': signB,
      'stepJumpA': _r4(stepJump[a]),
      'stepJumpB': _r4(stepJump[b]),
    };
    if (signA != signB) {
      rec['denominator'] = 'excluded:sign-reversal';
      rec['verdict'] = 'not-counted';
      rec.addAll(intervalSupport(a, b));
      a1Pairs.add(rec);
      continue;
    }
    if (gapSec > 2.5) {
      rec['denominator'] = 'excluded:gap>2.5s';
      rec['verdict'] = 'not-counted';
      rec.addAll(intervalSupport(a, b));
      a1Pairs.add(rec);
      continue;
    }
    totalSameSignIntervals++;
    rec['denominator'] = 'counted';

    final idx = [
      for (int i = a; i <= b; i++)
        if (t[i] - t[a] > 0.05 && t[b] - t[i] > 0.02) i
    ];
    rec['nInterior'] = idx.length;
    rec.addAll(intervalSupport(a, b));
    if (idx.length < 3) {
      rec['verdict'] = 'fail:too-few-interior-points';
      a1Pairs.add(rec);
      continue;
    }

    var sw = 0.0, st = 0.0, sp = 0.0;
    for (final i in idx) {
      sw += w[i];
      st += w[i] * t[i];
      sp += w[i] * d[i];
    }
    if (sw <= 0) {
      rec['verdict'] = 'fail:zero-weight';
      a1Pairs.add(rec);
      continue;
    }
    final mt = st / sw;
    final mp = sp / sw;
    double num = 0, den = 0;
    for (final i in idx) {
      num += w[i] * (t[i] - mt) * (d[i] - mp);
      den += w[i] * (t[i] - mt) * (t[i] - mt);
    }
    if (den < 1e-9) {
      rec['verdict'] = 'fail:degenerate-time-spread';
      a1Pairs.add(rec);
      continue;
    }
    final slope = num / den;
    final slopeNoise = sigma / math.sqrt(den);
    final slopeFloor = math.max(1.5 * slopeNoise, 0.02);
    rec['slope'] = _r4(slope);
    rec['slopeNoise'] = _r4(slopeNoise);
    rec['slopeFloor'] = _r4(slopeFloor);

    if (slope * signA >= 0) {
      rec['verdict'] = 'fail:slope-same-direction-as-fast-step';
      a1Pairs.add(rec);
      continue;
    }
    if (slope.abs() < slopeFloor) {
      rec['verdict'] = 'fail:slope-below-noise-floor';
      a1Pairs.add(rec);
      continue;
    }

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
    rec['vFast'] = _r4(vFast);
    rec['fsvr'] = _r4(fsvr);
    rec['fsvrFloor'] = 2.5;

    if (fsvr >= 2.5) {
      validIntervals++;
      verifiedBeatSet.add(a);
      verifiedBeatSet.add(b);
      slowSlopes.add(slope);
      rec['verdict'] = 'valid';
    } else {
      rec['verdict'] = 'fail:fsvr-below-2.5';
    }
    a1Pairs.add(rec);
  }

  final verifiedBeats = verifiedBeatSet.toList()..sort();
  final verifyRate = totalSameSignIntervals == 0
      ? 0.0
      : validIntervals / totalSameSignIntervals;
  final suspectedA = verifiedBeats.length >= 3 && verifyRate >= 0.60;

  final a1Line = 'A1_v41 cand=${cand.length} coh=${localCoherentBeats.length} '
      'verBeats=${verifiedBeats.length} validInt=$validIntervals/$totalSameSignIntervals '
      'suspectedA1=$suspectedA highNoiseGate=$highNoiseGate '
      'beatsT=[${[for (final bi in verifiedBeats) t[bi].toStringAsFixed(2)].join(',')}]';

  final coherentRec = [
    for (final ci in localCoherentBeats)
      {
        't': _r2(t[ci]),
        'stepJump': _r4(stepJump[ci]),
        'sign': stepJump[ci] > 0 ? 1 : -1,
        'verified': verifiedBeatSet.contains(ci),
      }
  ];
  final candRec = [
    for (final i in cand) {'t': _r2(t[i]), 'stepJump': _r4(stepJump[i])}
  ];

  // ---- Channel A2 (verbatim, with per-pair audit) ----
  final aDom = _dPercentile(
      [for (final i in cand) stepJump[i].abs()], 0.90);
  var domN = 0, crispN = 0, keptN = 0, coh2N = 0, validInt2 = 0;
  var totalInt2 = 0, verN2 = 0;
  var verBeats2 = <int>[];
  var suspectedA2 = false;
  var a2Gate = 'not-run';
  final a2Pairs = <Map<String, dynamic>>[];
  var domRec = <Map<String, dynamic>>[];
  var coh2Rec = <Map<String, dynamic>>[];
  if (cand.isNotEmpty && !highNoiseGate) {
    if (aDom >= 0.045 && aDom >= 1.8 * stepFloor) {
      a2Gate = 'pass';
      var dom = <int>[];
      for (final i in cand) {
        if (stepJump[i].abs() < 0.45 * aDom) {
          continue;
        }
        domN++;
        if (stepShort[i] * stepJump[i] < 0 ||
            stepShort[i].abs() < 0.50 * stepJump[i].abs()) {
          continue;
        }
        crispN++;
        dom.add(i);
      }
      final kept = <int>[];
      for (final ci in dom) {
        var rebound = false;
        for (final cj in cand) {
          final dtj = t[cj] - t[ci];
          if (dtj >= 0.05 &&
              dtj <= 0.35 &&
              stepJump[cj] * stepJump[ci] < 0 &&
              stepJump[cj].abs() >= 0.5 * stepJump[ci].abs()) {
            rebound = true;
            break;
          }
        }
        if (!rebound) kept.add(ci);
      }
      dom = kept;
      keptN = dom.length;
      domRec = [
        for (final i in dom) {'t': _r2(t[i]), 'stepJump': _r4(stepJump[i])}
      ];
      if (dom.length >= 4) {
        final coh2 = localCoherentA2(dom);
        coh2N = coh2.length;
        final verSet2 = <int>{};
        final slopes2 = <double>[];
        for (int k = 0; k + 1 < coh2.length; k++) {
          final a = coh2[k];
          final b = coh2[k + 1];
          final signA = stepJump[a] > 0 ? 1 : -1;
          final signB = stepJump[b] > 0 ? 1 : -1;
          final gapSec = t[b] - t[a];
          final rec = <String, dynamic>{
            'pair': k,
            'tA': _r2(t[a]),
            'tB': _r2(t[b]),
            'ibiSec': _r4(gapSec),
            'signA': signA,
            'signB': signB,
            'stepJumpA': _r4(stepJump[a]),
            'stepJumpB': _r4(stepJump[b]),
          };
          if (signA != signB) {
            rec['denominator'] = 'excluded:sign-reversal';
            rec['verdict'] = 'not-counted';
            rec.addAll(intervalSupport(a, b));
            a2Pairs.add(rec);
            continue;
          }
          if (gapSec < 0.70 || gapSec > 4.50) {
            rec['denominator'] = gapSec < 0.70
                ? 'excluded:gap<0.70s'
                : 'excluded:gap>4.50s';
            rec['verdict'] = 'not-counted';
            rec.addAll(intervalSupport(a, b));
            a2Pairs.add(rec);
            continue;
          }
          totalInt2++;
          rec['denominator'] = 'counted';

          final idx = [
            for (int i = a; i <= b; i++)
              if (t[i] - t[a] > 0.05 && t[b] - t[i] > 0.02) i
          ];
          rec['nInterior'] = idx.length;
          rec.addAll(intervalSupport(a, b));
          if (idx.length < 3) {
            rec['verdict'] = 'fail:too-few-interior-points';
            a2Pairs.add(rec);
            continue;
          }

          var sw = 0.0, st = 0.0, sp = 0.0;
          for (final i in idx) {
            sw += w[i];
            st += w[i] * t[i];
            sp += w[i] * dWide[i];
          }
          if (sw <= 0) {
            rec['verdict'] = 'fail:zero-weight';
            a2Pairs.add(rec);
            continue;
          }
          final mt = st / sw;
          final mp = sp / sw;
          double num = 0, den = 0;
          for (final i in idx) {
            num += w[i] * (t[i] - mt) * (dWide[i] - mp);
            den += w[i] * (t[i] - mt) * (t[i] - mt);
          }
          if (den < 1e-9) {
            rec['verdict'] = 'fail:degenerate-time-spread';
            a2Pairs.add(rec);
            continue;
          }
          final slope = num / den;
          final slopeNoise = sigma / math.sqrt(den);
          final slopeFloor = math.max(1.5 * slopeNoise, 0.02);
          rec['slopeWide'] = _r4(slope);
          rec['slopeNoise'] = _r4(slopeNoise);
          rec['slopeFloor'] = _r4(slopeFloor);
          if (slope * signA >= 0) {
            rec['verdict'] = 'fail:slope-same-direction-as-fast-step';
            a2Pairs.add(rec);
            continue;
          }
          if (slope.abs() < slopeFloor) {
            rec['verdict'] = 'fail:slope-below-noise-floor';
            a2Pairs.add(rec);
            continue;
          }

          final postA =
              _medianInWindow(dWide, t[a] + 0.02, t[a] + 0.5) ?? dWide[a];
          final preB =
              _medianInWindow(dWide, t[b] - 0.5, t[b] - 0.02) ?? dWide[b];
          final netDisp = preB - postA;
          final netDispReq = 0.30 * stepJump[a].abs();
          rec['postA'] = _r4(postA);
          rec['preB'] = _r4(preB);
          rec['netDisp'] = _r4(netDisp);
          rec['netDispReq'] = _r4(netDispReq);
          if (netDisp * signA >= 0) {
            rec['verdict'] = 'fail:netDisp-same-direction-as-fast-step';
            a2Pairs.add(rec);
            continue;
          }
          if (netDisp.abs() < netDispReq) {
            rec['verdict'] = 'fail:netDisp-below-30pct-of-step';
            a2Pairs.add(rec);
            continue;
          }

          validInt2++;
          verSet2.add(a);
          verSet2.add(b);
          slopes2.add(slope);
          rec['verdict'] = 'valid';
          a2Pairs.add(rec);
        }
        final verBeats2List = verSet2.toList()..sort();
        verBeats2 = verBeats2List;
        verN2 = verBeats2.length;
        final rate2 = totalInt2 == 0 ? 0.0 : validInt2 / totalInt2;
        suspectedA2 = verBeats2.length >= 4 && rate2 >= 0.60;
        coh2Rec = [
          for (final ci in coh2)
            {
              't': _r2(t[ci]),
              'stepJump': _r4(stepJump[ci]),
              'sign': stepJump[ci] > 0 ? 1 : -1,
              'verified': verSet2.contains(ci),
            }
        ];
      } else {
        a2Gate = 'dom<4';
      }
    } else {
      a2Gate = 'aDom-gate-fail';
    }
  } else {
    a2Gate = cand.isEmpty ? 'cand-empty' : 'high-noise-gate';
  }

  final a2Line = 'A2_v41 aDom=${aDom.toStringAsFixed(4)} domN=$domN '
      'crispN=$crispN keptN=$keptN coh=$coh2N verBeats=$verN2 '
      'validInt=$validInt2/$totalInt2 suspectedA2=$suspectedA2 '
      'beatsT=[${[for (final bi in verBeats2) t[bi].toStringAsFixed(2)].join(',')}]';

  return {
    'tStartMs': frames[seg.first].tMs,
    'tEndMs': frames[seg.last].tMs,
    'nFrames': m,
    'durSec': _r2((frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0),
    'sigma': _r4(sigma),
    'stepFloor': _r4(stepFloor),
    'highNoiseGate': highNoiseGate,
    'candN': cand.length,
    'candLooseN': candLoose.length,
    'looseSameSign': looseSameSign,
    'candidates': candRec,
    'cohN': localCoherentBeats.length,
    'coherent': coherentRec,
    'a1LineTranscribed': a1Line,
    'a1VerBeatsT': [for (final bi in verifiedBeats) _r2(t[bi])],
    'a1ValidInt': '$validIntervals/$totalSameSignIntervals',
    'a1Rate': totalSameSignIntervals == 0
        ? 0.0
        : _r4(validIntervals / totalSameSignIntervals),
    'a1Suspected': suspectedA,
    'a1Pairs': a1Pairs,
    'a2Gate': a2Gate,
    'a2DomN': domN,
    'a2KeptN': keptN,
    'a2CohN': coh2N,
    'a2Dominant': domRec,
    'a2Coherent': coh2Rec,
    'a2LineTranscribed': a2Line,
    'a2VerBeatsT': [for (final bi in verBeats2) _r2(t[bi])],
    'a2ValidInt': '$validInt2/$totalInt2',
    'a2Rate': totalInt2 == 0 ? 0.0 : _r4(validInt2 / totalInt2),
    'a2Suspected': suspectedA2,
    'a2Pairs': a2Pairs,
  };
}

void main() {
  test('rn01 A6 per-beat interval diagnosis', () {
    const rel = 'RN01_DownbeatNys_MORAN.A6_pad2_c_c05.frames.json';
    final path = '$_dataRoot/sprint_step2_out/frames/$rel';
    final frames = framesFromJson(File(path).readAsStringSync());
    expect(frames.length, 1100, reason: 'RN01 A6 frames file must be the 1100-frame Step 2 file');

    // ---- Item 1: exact valid rate ----
    final nValidFull = frames.where((f) => f.confidence >= 0.5).length;
    expect(nValidFull, 990);
    final validFracFull = nValidFull / frames.length;

    // Longest continuous valid run >= 20 frames (Step 2 definition).
    final runsList = <Map<String, int>>[];
    var s = -1;
    for (var i = 0; i <= frames.length; i++) {
      final valid = i < frames.length && frames[i].confidence >= 0.5;
      if (valid && s < 0) s = i;
      if (!valid && s >= 0) {
        runsList.add({'start': frames[s].tMs, 'end': frames[i - 1].tMs, 'n': i - s});
        s = -1;
      }
    }
    final longRuns = runsList.where((r) => r['n']! >= 20).toList()
      ..sort((a, b) => b['n']!.compareTo(a['n']!));
    expect(longRuns.first['n'], 903);
    expect(longRuns.first['start'], 9854);
    expect(longRuns.first['end'], 54970);
    final sub = frames
        .where((f) => f.tMs >= longRuns.first['start']! && f.tMs <= longRuns.first['end']!)
        .toList();
    expect(sub.length, 903);
    expect(sub.where((f) => f.confidence >= 0.5).length, 903);

    Map<String, dynamic> realRun(List<FrameLandmarks> fs) {
      final lines = <String>[];
      final saved = irisV41Debug;
      irisV41Debug = (line) => lines.add(line);
      late WaveformResultV41 r41;
      try {
        r41 = analyzeIrisSeriesV41(fs, V41Config.full);
      } finally {
        irisV41Debug = saved;
      }
      final r3 = analyzeIrisSeriesV3(fs);
      return {
        'nFrames': fs.length,
        'nValid': fs.where((f) => f.confidence >= 0.5).length,
        'validFrac': fs.where((f) => f.confidence >= 0.5).length / fs.length,
        'combined': r41.combined.name,
        'h': {
          'tri': r41.horizontal.triState.name,
          'beats': r41.horizontal.beatCount,
          'beatsHigh': r41.horizontal.beatCountHigh,
          'dir': r41.horizontal.fastPhaseDirection,
          'sigma': r41.horizontal.noiseSigmaU,
          'channel': r41.channelH,
        },
        'v': {
          'tri': r41.vertical.triState.name,
          'beats': r41.vertical.beatCount,
          'beatsHigh': r41.vertical.beatCountHigh,
          'dir': r41.vertical.fastPhaseDirection,
          'sigma': r41.vertical.noiseSigmaU,
          'channel': r41.channelV,
        },
        'v3Combined': r3.combined.name,
        'v3hBeats': r3.horizontal.beatCount,
        'v3vBeats': r3.vertical.beatCount,
        'a1Lines': lines.where((l) => l.startsWith('A1_v41')).toList(),
        'a2Lines': lines.where((l) => l.startsWith('A2_v41')).toList(),
        'bLines': lines.where((l) => l.startsWith('B_v41')).toList(),
      };
    }

    final full = realRun(frames);
    final seg = realRun(sub);

    // ---- Reproduction of b16 (real-code lines, verbatim) ----
    const fullA1 = [
      'A1_v41 cand=7 coh=5 verBeats=2 validInt=1/4 suspectedA1=false highNoiseGate=false beatsT=[7.00,8.05]',
      'A1_v41 cand=93 coh=6 verBeats=2 validInt=1/3 suspectedA1=false highNoiseGate=false beatsT=[10.10,10.55]',
      'A1_v41 cand=12 coh=0 verBeats=0 validInt=0/0 suspectedA1=false highNoiseGate=false beatsT=[]',
      'A1_v41 cand=73 coh=8 verBeats=2 validInt=1/4 suspectedA1=false highNoiseGate=false beatsT=[34.91,35.36]',
    ];
    const segA1 = [
      'A1_v41 cand=96 coh=8 verBeats=4 validInt=2/5 suspectedA1=false highNoiseGate=false beatsT=[10.10,10.55,39.21,39.71]',
      'A1_v41 cand=73 coh=8 verBeats=2 validInt=1/4 suspectedA1=false highNoiseGate=false beatsT=[34.91,35.36]',
    ];
    const fullA2 = [
      'A2_v41 aDom=0.0961 domN=3 crispN=3 keptN=3 coh=0 verBeats=0 validInt=0/0 suspectedA2=false beatsT=[]',
      'A2_v41 aDom=0.0479 domN=55 crispN=55 keptN=32 coh=4 verBeats=3 validInt=2/2 suspectedA2=false beatsT=[18.96,20.36,21.11]',
      'A2_v41 aDom=0.1195 domN=4 crispN=4 keptN=2 coh=0 verBeats=0 validInt=0/0 suspectedA2=false beatsT=[]',
      'A2_v41 aDom=0.0336 domN=0 crispN=0 keptN=0 coh=0 verBeats=0 validInt=0/0 suspectedA2=false beatsT=[]',
    ];
    const segA2 = [
      'A2_v41 aDom=0.0479 domN=55 crispN=55 keptN=32 coh=4 verBeats=3 validInt=2/2 suspectedA2=false beatsT=[18.96,20.36,21.11]',
      'A2_v41 aDom=0.0336 domN=0 crispN=0 keptN=0 coh=0 verBeats=0 validInt=0/0 suspectedA2=false beatsT=[]',
    ];
    expect(full['a1Lines'], fullA1, reason: 'full-run A1 lines must reproduce b16 verbatim');
    expect(seg['a1Lines'], segA1, reason: 'longest-segment A1 lines must reproduce b16 verbatim');
    expect(full['a2Lines'], fullA2, reason: 'full-run A2 lines must reproduce b16 verbatim');
    expect(seg['a2Lines'], segA2, reason: 'longest-segment A2 lines must reproduce b16 verbatim');
    expect(full['bLines'], ['B_v41 std range=3..19 noPeak', 'B_v41 std range=20..39 noPeak', 'B_v41 std range=3..19 noPeak', 'B_v41 std range=20..39 noPeak']);
    expect(seg['bLines'], ['B_v41 std range=3..19 noPeak', 'B_v41 std range=20..39 noPeak', 'B_v41 std range=3..19 noPeak', 'B_v41 std range=20..39 noPeak']);
    expect(full['combined'], 'notSeen');
    expect(seg['combined'], 'notSeen');
    expect((full['h'] as Map)['beatsHigh'], 74);
    expect((full['v'] as Map)['beatsHigh'], 68);
    expect((seg['h'] as Map)['beatsHigh'], 69);
    expect((seg['v'] as Map)['beatsHigh'], 59);
    expect(full['v3Combined'], 'notSeen');

    // ---- Transcribed audit per axis per run + fidelity gate ----
    Map<String, dynamic> auditRun(List<FrameLandmarks> fs) {
      final out = <String, dynamic>{};
      for (final horiz in [true, false]) {
        final fw = _dFuseW(fs, horiz);
        final sigma = _dSigma(fs, fw.pos);
        expect(sigma, isNotNull, reason: 'sigma must exist for RN01 A6');
        final segs = _dSegments(fs, fw.pos);
        final segAudits = [
          for (final sg in segs) _auditSegment(fs, sg, fw.pos, fw.weight, sigma!)
        ];
        out[horiz ? 'H' : 'V'] = {
          'sigma': sigma,
          'nJudgedSegments': segs.length,
          'segments': segAudits,
          'beatsHighFromLoose': segAudits.fold<int>(
              0, (a, s) => a + (s['looseSameSign'] as int)),
        };
      }
      return out;
    }

    final auditFull = auditRun(frames);
    final auditSeg = auditRun(sub);

    // Segment counts: full run has 2 judged segments per axis
    // (4.15-8.75 s + 9.85-54.97 s, split at the 8753->9854 ms gap);
    // longest-segment run has 1 per axis.
    expect((auditFull['H'] as Map)['nJudgedSegments'], 2);
    expect((auditFull['V'] as Map)['nJudgedSegments'], 2);
    expect((auditSeg['H'] as Map)['nJudgedSegments'], 1);
    expect((auditSeg['V'] as Map)['nJudgedSegments'], 1);
    // beatsHigh must equal the summed per-segment looseSameSign
    // (no segment suspected, so beatsHigh == looseSameSign per segment).
    expect((auditFull['H'] as Map)['beatsHighFromLoose'], 74);
    expect((auditFull['V'] as Map)['beatsHighFromLoose'], 68);
    expect((auditSeg['H'] as Map)['beatsHighFromLoose'], 69);
    expect((auditSeg['V'] as Map)['beatsHighFromLoose'], 59);
    // Sigmas must match b16.
    expect(((auditFull['H'] as Map)['sigma'] as double),
        closeTo(0.005433306368232913, 1e-9));
    expect(((auditFull['V'] as Map)['sigma'] as double),
        closeTo(0.00414018364800356, 1e-9));
    expect(((auditSeg['H'] as Map)['sigma'] as double),
        closeTo(0.0053766572186134355, 1e-9));
    expect(((auditSeg['V'] as Map)['sigma'] as double),
        closeTo(0.004078368610962222, 1e-9));

    // Fidelity gate: transcribed lines == real-code lines, in emission
    // order [H-s1, H-s2, V-s1, V-s2] (full) / [H, V] (longest segment).
    List<String> transcribedA1(Map<String, dynamic> audit) {
      final lines = <String>[];
      for (final ax in ['H', 'V']) {
        for (final s in (audit[ax] as Map)['segments'] as List) {
          lines.add((s as Map)['a1LineTranscribed'] as String);
        }
      }
      return lines;
    }

    List<String> transcribedA2(Map<String, dynamic> audit) {
      final lines = <String>[];
      for (final ax in ['H', 'V']) {
        for (final s in (audit[ax] as Map)['segments'] as List) {
          lines.add((s as Map)['a2LineTranscribed'] as String);
        }
      }
      return lines;
    }

    expect(transcribedA1(auditFull), fullA1,
        reason: 'transcribed A1 must reproduce the real-code full-run lines exactly');
    expect(transcribedA1(auditSeg), segA1,
        reason: 'transcribed A1 must reproduce the real-code longest-segment lines exactly');
    expect(transcribedA2(auditFull), fullA2,
        reason: 'transcribed A2 must reproduce the real-code full-run lines exactly');
    expect(transcribedA2(auditSeg), segA2,
        reason: 'transcribed A2 must reproduce the real-code longest-segment lines exactly');

    final doc = {
      'file': rel,
      'detector':
          'frozen v4.1d analyzeIrisSeriesV41(frames, V41Config.full); A6 frames reused as-is, no re-extraction, no logic/threshold change',
      'validRate': {
        'full': {'nValid': nValidFull, 'n': frames.length, 'rate': validFracFull},
        'longestSegment': {'nValid': 903, 'n': 903, 'rate': 1.0},
        'longestRun': {'startMs': 9854, 'endMs': 54970, 'n': 903},
        'nValidRuns': runsList.length,
      },
      'axisAttribution': {
        'rule':
            'emission order: analyzeIrisSeriesV41 calls the H axis first (all its segments in time order), then the V axis (iris_waveform_v4_1.dart lines 134-135)',
        'fullRun': {
          'a1Line1': 'H segment 1 (4.15-8.75 s)',
          'a1Line2': 'H segment 2 (9.85-54.97 s)',
          'a1Line3': 'V segment 1 (4.15-8.75 s)',
          'a1Line4': 'V segment 2 (9.85-54.97 s)',
          'a2Lines': 'same order as A1',
          'bLines': 'H-s2 (2 ranges) then V-s2 (2 ranges); segment 1 skips B (dur 4.60 s < 6 s)',
        },
        'longestSegmentRun': {'a1Line1': 'H', 'a1Line2': 'V', 'a2Lines': 'same order as A1'},
        'correctionVsStep2Report':
            'Step 2 report RN01 A6 row attributed the H-s2 lines (full cand=93 ver [10.10,10.55] validInt 1/3; longest cand=96 ver [10.10,10.55,39.21,39.71] validInt 2/5) and the H-s2 A2 line (ver [18.96,20.36,21.11] validInt 2/2) to the V axis. Emission order + this independent transcription prove they are H-axis lines. The true V-s2 lines are A1 cand=73 ver [34.91,35.36] validInt 1/4 and A2 aDom=0.0336 ver 0. RN01 A2-A5 rows are NOT affected (their quoted V lines are the 4th A1 lines = V-s2, verified by line position in b7/b8/b11/b13).',
      },
      'denominatorSemantics': {
        'a1': 'validInt counts CONSECUTIVE PAIRS among the locally-coherent CANDIDATES (coh list), not intervals between verified beats. Denominator = same-sign pairs with gap <= 2.5 s. Verified beats are the ENDPOINTS of valid pairs, so 4 verified beats can sit on 5 counted candidate pairs (2 valid pairs give 4 endpoints; the other 3 counted pairs failed slope/FSVR).',
        'a2': 'same candidate-pair logic on the A2 coherent set (coh2), denominator = same-sign pairs with gap in [0.70, 4.50] s.',
      },
      'realCode': {'full': full, 'longestSegment': seg},
      'fidelity': {
        'b16Reproduced': true,
        'transcribedA1MatchesReal': true,
        'transcribedA2MatchesReal': true,
        'beatsHighMatchesLooseSameSign': true,
      },
      'audit': {'full': auditFull, 'longestSegment': auditSeg},
    };
    _writeJson('rn01_a6_interval_diag', doc);

    // ---- Print the per-interval tables (log) ----
    void printAxis(String runName, Map<String, dynamic> audit) {
      for (final ax in ['H', 'V']) {
        final a = audit[ax] as Map;
        for (var si = 0; si < (a['segments'] as List).length; si++) {
          final s = (a['segments'] as List)[si] as Map;
          // ignore: avoid_print
          print('$runName $ax seg$si [${s['tStartMs']}-${s['tEndMs']} ms] sigma=${s['sigma']} stepFloor=${s['stepFloor']}');
          // ignore: avoid_print
          print('  ${s['a1LineTranscribed']}');
          for (final pr in (s['a1Pairs'] as List)) {
            final p = pr as Map;
            // ignore: avoid_print
            print('    A1 pair${p['pair']} ${p['tA']}->${p['tB']} IBI=${p['ibiSec']} denom=${p['denominator']} verdict=${p['verdict']} nInt=${p['nInterior']} slope=${p['slope']} floor=${p['slopeFloor']} fsvr=${p['fsvr']} confLow=${p['nConfLow']} maxGap=${p['maxGapInsideSec']}');
          }
          // ignore: avoid_print
          print('  ${s['a2LineTranscribed']}');
          for (final pr in (s['a2Pairs'] as List)) {
            final p = pr as Map;
            // ignore: avoid_print
            print('    A2 pair${p['pair']} ${p['tA']}->${p['tB']} IBI=${p['ibiSec']} denom=${p['denominator']} verdict=${p['verdict']} nInt=${p['nInterior']} slopeW=${p['slopeWide']} netDisp=${p['netDisp']}/${p['netDispReq']} confLow=${p['nConfLow']} maxGap=${p['maxGapInsideSec']}');
          }
        }
      }
    }

    printAxis('FULL', auditFull);
    printAxis('LONGEST-SEG', auditSeg);
  });
}
