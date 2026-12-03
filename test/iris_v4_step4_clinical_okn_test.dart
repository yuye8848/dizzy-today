// Step 4: real-data & clinical closure — read-only diagnosis.
// FM3 v4 iteration, branch feat/v4-iteration. Manuscript work is PAUSED;
// this file touches no manuscript, no detector lib, no frozen archive.
// It is a DIAGNOSTIC test in the Steps 2.5/2.6/2.6b tradition: it mirrors
// (reproduces, never patches) detector logic and the analyzeCapture gate,
// and every mirrored number is checked against the real detector's own
// debug lines / verdicts before it is used (fidelity gates, reported
// per test; a failed fidelity gate fails the test).
//
// Tasks (see v4_iteration/backtest_2026-12-01/step4_clinical_okn_closure_2026-12-02.md):
//  1. OKN 10 stimulus ground-truth alignment + non-detection causes.
//  2. analyzeCapture display-layer end-to-end closure (v3/v4/v4.1d) +
//     gate-drift localization (build21 commit 8de6138).
//  3. Clinical 13-target bottleneck dissection + CR-05 diagnosis.
// Outputs: JSONs under env V4_STEP4_OUT_DIR (default step4_out).
//
// Data root: env FM3_DATA_ROOT (default /root/fm3 if present, else the
// parent of the current package dir). Layout (same as the Step 3d eval):
//   v4_backtest/inputs/okn/corpus8_2026-11-26/<stamp>.wave.json
//   v4_backtest/inputs/okn/device_takes_2026-11-25/<stamp>.wave.json
//   replay/out_step12/frames/<clip>.frames.json
//   v4_backtest/inputs/b2/<clip>.frames.json
//   polanco_out_20261130/frames/POL_S1|S2.frames.json
//   realnys_out_20261130/frames/<MORAN>.frames.json
//   clinical_run/out/frames/<CR>.frames.json
// Frozen evidence read (never written) under the data root:
//   replay/evidence_step12/results.json, validation/scores/metrics.json,
//   v4_backtest/grid_after2.csv (frozen audit grid_after2.csv, synced
//   read-only for the cell-by-cell gate comparison).

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:dizzy_today/iris_waveform_v4.dart';
import 'package:dizzy_today/iris_waveform_v4_1.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dataRoot {
  final env = Platform.environment['FM3_DATA_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  if (Directory('/root/fm3/v4_backtest').existsSync()) return '/root/fm3';
  return Directory.current.parent.path;
}

String get _outDir {
  final env = Platform.environment['V4_STEP4_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'step4_out';
}

void _writeStep4(String name, Map<String, dynamic> doc) {
  Directory(_outDir).createSync(recursive: true);
  final f = File('$_outDir/$name.json');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

String _triName(TriState t) => t == TriState.suspectedNystagmus
    ? 'suspectedNystagmus'
    : t == TriState.notSeen
        ? 'notSeen'
        : 'insufficientQuality';

Map<String, dynamic> _axisMap(AxisVerdict a) => {
      'tri': a.triState.name,
      'beats': a.beatCount,
      'beatsHigh': a.beatCountHigh,
      'dir': a.fastPhaseDirection,
      'slowV': a.slowPhaseVelocity,
      'sigma': a.noiseSigmaU,
      'validFrac': a.validFraction,
    };

List<FrameLandmarks> _loadFramesFile(String path) {
  final content = File(path).readAsStringSync();
  return framesFromJson(content);
}

List<FrameLandmarks> _loadWaveSeries(String path) {
  final doc = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final series = doc['series'] as List;
  return framesFromJson(jsonEncode(series));
}

double _medianS4(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double _percentileS4(List<double> xs, double q) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final idx = ((q * s.length).ceil() - 1).clamp(0, s.length - 1);
  return s[idx];
}

/// _eyeDisp, transcribed verbatim from iris_waveform_v3.dart (private
/// there; the mirror needs its own copy). Width always from x-coords,
// even for the vertical axis.
double? _eyeDispS4(Pt? iris, Pt? inner, Pt? outer, bool horizontal) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  final cx = (inner.x + outer.x) / 2;
  final cy = (inner.y + outer.y) / 2;
  return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
}

// ---------- analyzeCapture gate mirror (read-only) ----------

/// Replicates analyzeCapture's gate decision tree exactly, for a caller
/// supplied detector result (v3/v4/v4.1d). captureQc is null for all
/// Step 4 queues (no capture-QC info in the archived frame files), so
/// the poorCaptureQc branch never fires here. Line is the offline
/// chain's 0.09 (all Step 4 inputs are offline-frames data).
({String gate, String displayTri}) _gateMirror(
    TriState combined, double sigmaH, double sigmaV, double fps, int nFrames,
    {double line = 0.09}) {
  String reason;
  if (nFrames < 10 ||
      combined == TriState.insufficientQuality ||
      sigmaH == 0 ||
      sigmaV == 0) {
    reason = 'insufficientData';
  } else if (fps < 20.0) {
    reason = 'lowFps';
  } else if (math.max(sigmaH, sigmaV) > line) {
    reason = 'highNoise';
  } else {
    reason = 'ok';
  }
  final allowed = reason == 'ok';
  return (
    gate: reason,
    displayTri: allowed ? _triName(combined) : 'insufficientQuality'
  );
}

/// Counted (usable, de-duplicated) frames, shared by both fps
/// calibres: confidence >= 0.5, at least one eye displacement
/// computable, exact duplicates of the previous counted frame dropped.
/// Transcribed from validFps (iris_capture.dart); only the final rate
/// formula differs between the two calibres.
class _CountedS4 {
  final int count;
  final int firstMs;
  final int lastMs;
  final List<int> dtsMs;
  const _CountedS4(this.count, this.firstMs, this.lastMs, this.dtsMs);
}

_CountedS4 _countedS4(List<FrameLandmarks> frames) {
  var first = -1, last = -1, count = 0;
  final dtsMs = <int>[];
  FrameLandmarks? prevCounted;
  for (final f in frames) {
    if (f.confidence < 0.5) continue;
    final l = _eyeDispS4(f.irisL, f.canthusLi, f.canthusLo, true);
    final r = _eyeDispS4(f.irisR, f.canthusRi, f.canthusRo, true);
    if (l == null && r == null) continue;
    if (prevCounted != null && framesIdentical(f, prevCounted)) continue;
    if (prevCounted != null) dtsMs.add(f.tMs - prevCounted.tMs);
    prevCounted = f;
    if (first < 0) first = f.tMs;
    last = f.tMs;
    count++;
  }
  return _CountedS4(count, first, last, dtsMs);
}

/// Pre-build21 (through build20) validFps: span rate of the counted
/// frames, (count-1)/span. The ONLY difference from today's validFps
/// is this final formula (git show 8de6138).
double _oldValidFpsS4(List<FrameLandmarks> frames) {
  final c = _countedS4(frames);
  if (c.count < 2 || c.lastMs <= c.firstMs) return 0;
  return (c.count - 1) / ((c.lastMs - c.firstMs) / 1000.0);
}

/// Median-gap rate recomputed from the mirror's own counting, for the
/// fidelity check against the real validFps().
double _newValidFpsMirrorS4(List<FrameLandmarks> frames) {
  final c = _countedS4(frames);
  if (c.count < 2 || c.lastMs <= c.firstMs || c.dtsMs.isEmpty) return 0;
  final dts = List<int>.from(c.dtsMs)..sort();
  final mid = dts.length ~/ 2;
  final medMs = dts.length.isOdd
      ? dts[mid].toDouble()
      : (dts[mid - 1] + dts[mid]) / 2.0;
  if (medMs <= 0) return 0;
  return 1000.0 / medMs;
}

// ---------- fusion mirror (shared by v3/v4/v4.1d _analyzeAxis) ----------

class _FusionS4 {
  final List<double?> pos;
  final List<double> weight;
  final List<int> validIdx;
  const _FusionS4(this.pos, this.weight, this.validIdx);
}

/// Transcribed from _analyzeAxisV41's fusion block (identical text in
/// v3/v4). Fidelity: validIdx.length/n must equal the detector's
/// reported validFraction on every item it is used for.
_FusionS4 _fuseS4(List<FrameLandmarks> frames, bool horizontal) {
  final n = frames.length;
  final pos = List<double?>.filled(n, null);
  final weight = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = _eyeDispS4(f.irisL, f.canthusLi, f.canthusLo, horizontal);
    final r = _eyeDispS4(f.irisR, f.canthusRi, f.canthusRo, horizontal);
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
  return _FusionS4(pos, weight, validIdx);
}

/// Split at gaps > 300 ms (detector segment rule).
List<List<int>> _segmentsS4(List<int> validIdx, List<FrameLandmarks> frames) {
  if (validIdx.isEmpty) return [];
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
  return segments;
}

// ---------- v4.1d segment mirror (transcribed from iris_waveform_v4_1.dart) ----------
// Covers _judgeSegmentV41 up to the A1/A2 verdicts (Channel B is NOT
// mirrored here: the real detector's B debug lines are used as-is).
// The mirror records per-candidate / per-interval diagnostics the
// detector does not expose, so non-detection causes can be named.
// Fidelity: per segment, (cand, coh, verBeats, validInt, suspectedA1)
// and (aDom, domN, crispN, keptN, coh, verBeats, validInt, suspectedA2)
// must equal the real detector's irisV41Debug lines for the same
// segment (checked in the tests; mismatch fails the test).

class _Seg41 {
  final List<double> t, p, w, d, dWide, stepJump, stepShort;
  final double sigma, stepFloor, looseFloor;
  final int m;
  late final List<int> cand, candLoose;
  late final int looseSameSign;
  _Seg41(List<FrameLandmarks> frames, List<int> seg, List<double?> pos,
      List<double> weight, this.sigma)
      : m = seg.length,
        t = [for (final i in seg) frames[i].tMs / 1000.0],
        p = [for (final i in seg) pos[i]!],
        w = [for (final i in seg) weight[i]],
        d = List<double>.filled(seg.length, 0),
        dWide = List<double>.filled(seg.length, 0),
        stepJump = List<double>.filled(seg.length, 0),
        stepShort = List<double>.filled(seg.length, 0),
        stepFloor = math.max(2.8 * sigma, 0.014),
        looseFloor = math.max(2.0 * sigma, 0.010) {
    // Detrend: +-1.25 s rolling median (d) and +-2.5 s (dWide, A2).
    for (int i = 0; i < m; i++) {
      final win = <double>[];
      for (int j = 0; j < m; j++) {
        if ((t[j] - t[i]).abs() * 1000 <= 1250) win.add(p[j]);
        if (t[j] - t[i] > 1.25) break;
      }
      d[i] = p[i] - _medianS4(win);
    }
    for (int i = 0; i < m; i++) {
      final win = <double>[];
      for (int j = 0; j < m; j++) {
        if ((t[j] - t[i]).abs() * 1000 <= 2500) win.add(p[j]);
        if (t[j] - t[i] > 2.5) break;
      }
      dWide[i] = p[i] - _medianS4(win);
    }
    // One-sided extrapolated step measurement (v4.1d: 1.35x cap, the
    // v4.1c sigma>0.05 disable-extrapolation branch deleted).
    for (int i = 0; i < m; i++) {
      final leftFit = _fitSide(0, i, t[i] - 0.180, t[i] - 0.015, t[i]);
      final rightFit = _fitSide(i + 1, m, t[i] + 0.015, t[i] + 0.180, t[i]);
      if (!leftFit.valid || !rightFit.valid) continue;
      final bRaw = _wMean(0, i, t[i] - 0.110, t[i] - 0.001);
      final aRaw = _wMean(i + 1, m, t[i] + 0.001, t[i] + 0.110);
      if (bRaw.isNaN || aRaw.isNaN) continue;
      final rawDiff = aRaw - bRaw;
      final extrapDiff = rightFit.interceptAtTi - leftFit.interceptAtTi;
      if (extrapDiff * rawDiff <= 0) {
        stepJump[i] = 0;
      } else {
        final capped = math.min(extrapDiff.abs(), 1.35 * rawDiff.abs());
        stepJump[i] = extrapDiff.sign * capped;
      }
      final bS = _wMean(0, i, t[i] - 0.055, t[i] - 0.001);
      final aS = _wMean(i + 1, m, t[i] + 0.001, t[i] + 0.055);
      stepShort[i] = (bS.isNaN || aS.isNaN) ? 0 : aS - bS;
    }
    cand = _scanCandidates(stepFloor);
    candLoose = _scanCandidates(looseFloor);
    if (candLoose.isEmpty) {
      looseSameSign = 0;
    } else {
      final lp = candLoose.where((i) => stepJump[i] > 0).length;
      looseSameSign = math.max(lp, candLoose.length - lp);
    }
  }

  double _wMean(int from, int to, double t0, double t1) {
    var sw = 0.0, sv = 0.0;
    for (int j = from; j < to; j++) {
      if (t[j] >= t0 && t[j] <= t1) {
        sw += w[j];
        sv += w[j] * d[j];
      }
    }
    return sw > 0 ? sv / sw : double.nan;
  }

  ({double interceptAtTi, double slope, bool valid}) _fitSide(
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
    if (idxs.isEmpty || sw <= 0) {
      return (interceptAtTi: 0, slope: 0, valid: false);
    }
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

  List<int> _scanCandidates(double floor) {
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

  List<int> _localCoherent(List<int> cands) {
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

  List<int> _localCoherentA2(List<int> cands) {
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
}

class _A1S4 {
  final int cand, coh, verBeats, validInt, totalInt;
  final bool suspected;
  final List<double> beatTimes;
  final List<Map<String, dynamic>> intervals;
  const _A1S4(this.cand, this.coh, this.verBeats, this.validInt, this.totalInt,
      this.suspected, this.beatTimes, this.intervals);
}

/// A1 (v4 Channel A) mirror with per-interval diagnostics.
_A1S4 _a1S4(_Seg41 s) {
  final cohBeats = s._localCoherent(s.cand);
  final verifiedBeatSet = <int>{};
  final slowSlopes = <double>[];
  var validIntervals = 0, totalSameSignIntervals = 0;
  final intervals = <Map<String, dynamic>>[];
  for (int k = 0; k + 1 < cohBeats.length; k++) {
    final a = cohBeats[k], b = cohBeats[k + 1];
    final signA = s.stepJump[a] > 0 ? 1 : -1;
    final signB = s.stepJump[b] > 0 ? 1 : -1;
    final gapSec = s.t[b] - s.t[a];
    final rec = <String, dynamic>{
      'aT': s.t[a],
      'bT': s.t[b],
      'gap': gapSec,
      'signA': signA,
      'signB': signB,
    };
    if (signA != signB) {
      rec['stage'] = 'signMismatch';
      intervals.add(rec);
      continue;
    }
    if (gapSec > 2.5) {
      rec['stage'] = 'gapTooLong';
      intervals.add(rec);
      continue;
    }
    totalSameSignIntervals++;
    final idx = [
      for (int i = a; i <= b; i++)
        if (s.t[i] - s.t[a] > 0.05 && s.t[b] - s.t[i] > 0.02) i
    ];
    if (idx.length < 3) {
      rec['stage'] = 'tooFewPoints';
      rec['nPts'] = idx.length;
      intervals.add(rec);
      continue;
    }
    var sw = 0.0, st = 0.0, sp = 0.0;
    for (final i in idx) {
      sw += s.w[i];
      st += s.w[i] * s.t[i];
      sp += s.w[i] * s.d[i];
    }
    if (sw <= 0) {
      rec['stage'] = 'zeroWeight';
      intervals.add(rec);
      continue;
    }
    final mt = st / sw;
    final mp = sp / sw;
    double num = 0, den = 0;
    for (final i in idx) {
      num += s.w[i] * (s.t[i] - mt) * (s.d[i] - mp);
      den += s.w[i] * (s.t[i] - mt) * (s.t[i] - mt);
    }
    if (den < 1e-9) {
      rec['stage'] = 'zeroDenominator';
      intervals.add(rec);
      continue;
    }
    final slope = num / den;
    final slopeNoise = s.sigma / math.sqrt(den);
    final slopeFloor = math.max(1.5 * slopeNoise, 0.02);
    rec['slope'] = slope;
    rec['slopeFloor'] = slopeFloor;
    if (slope * signA >= 0 || slope.abs() < slopeFloor) {
      rec['stage'] = 'slopeFail';
      intervals.add(rec);
      continue;
    }
    double tBefore = s.t[a] - 0.05;
    for (int i = a - 1; i >= 0; i--) {
      if (s.t[a] - s.t[i] >= 0.01) {
        tBefore = s.t[i];
        break;
      }
    }
    double tAfter = s.t[a] + 0.05;
    for (int i = a + 1; i < s.m; i++) {
      if (s.t[i] - s.t[a] >= 0.01) {
        tAfter = s.t[i];
        break;
      }
    }
    final dtFast = (tAfter - tBefore).clamp(0.035, 0.100);
    final vFast = s.stepJump[a].abs() / dtFast;
    final fsvr = vFast / slope.abs();
    rec['fsvr'] = fsvr;
    if (fsvr >= 2.5) {
      validIntervals++;
      verifiedBeatSet.add(a);
      verifiedBeatSet.add(b);
      slowSlopes.add(slope);
      rec['stage'] = 'pass';
    } else {
      rec['stage'] = 'fsvrFail';
    }
    intervals.add(rec);
  }
  final verifiedBeats = verifiedBeatSet.toList()..sort();
  final verifyRate = totalSameSignIntervals == 0
      ? 0.0
      : validIntervals / totalSameSignIntervals;
  final suspected = verifiedBeats.length >= 3 && verifyRate >= 0.60;
  return _A1S4(
      s.cand.length,
      cohBeats.length,
      verifiedBeats.length,
      validIntervals,
      totalSameSignIntervals,
      suspected,
      [for (final bi in verifiedBeats) s.t[bi]],
      intervals);
}

class _A2S4 {
  final double aDom;
  final int domN, crispN, keptN, coh, verBeats, validInt, totalInt;
  final bool suspected;
  final List<double> beatTimes;
  final List<Map<String, dynamic>> pairs;
  final List<Map<String, dynamic>> keptCands;
  const _A2S4(this.aDom, this.domN, this.crispN, this.keptN, this.coh,
      this.verBeats, this.validInt, this.totalInt, this.suspected,
      this.beatTimes, this.pairs, this.keptCands);
}

/// A2 (v4.1b slow-OKN fallback) mirror with per-pair diagnostics.
/// Returns null when the real A2 block does not run (cand empty).
_A2S4? _a2S4(_Seg41 s) {
  if (s.cand.isEmpty) return null;
  final aDom = _percentileS4(
      [for (final i in s.cand) s.stepJump[i].abs()], 0.90);
  var domN = 0, crispN = 0, keptN = 0, coh2N = 0, validInt2 = 0;
  var totalInt2 = 0, verN2 = 0;
  var verBeats2 = <int>[];
  var suspectedA2 = false;
  final pairs = <Map<String, dynamic>>[];
  final keptCands = <Map<String, dynamic>>[];
  if (aDom >= 0.045 && aDom >= 1.8 * s.stepFloor) {
    var dom = <int>[];
    for (final i in s.cand) {
      if (s.stepJump[i].abs() < 0.45 * aDom) continue;
      domN++;
      if (s.stepShort[i] * s.stepJump[i] < 0 ||
          s.stepShort[i].abs() < 0.50 * s.stepJump[i].abs()) {
        continue;
      }
      crispN++;
      dom.add(i);
    }
    final kept = <int>[];
    for (final ci in dom) {
      var rebound = false;
      for (final cj in s.cand) {
        final dtj = s.t[cj] - s.t[ci];
        if (dtj >= 0.05 &&
            dtj <= 0.35 &&
            s.stepJump[cj] * s.stepJump[ci] < 0 &&
            s.stepJump[cj].abs() >= 0.5 * s.stepJump[ci].abs()) {
          rebound = true;
          break;
        }
      }
      if (!rebound) kept.add(ci);
    }
    dom = kept;
    keptN = dom.length;
    if (dom.length >= 4) {
      final coh2 = s._localCoherentA2(dom);
      coh2N = coh2.length;
      // Per kept candidate, its +-6 s window counts (why coh can be 0).
      for (final ci in dom) {
        final signCi = s.stepJump[ci] > 0 ? 1 : -1;
        var winPos = 0, winNeg = 0;
        for (final cj in dom) {
          if ((s.t[cj] - s.t[ci]).abs() <= 6.0) {
            if (s.stepJump[cj] > 0) {
              winPos++;
            } else {
              winNeg++;
            }
          }
        }
        final winTotal = winPos + winNeg;
        final same = signCi > 0 ? winPos : winNeg;
        keptCands.add({
          't': s.t[ci],
          'sign': signCi,
          'stepJump': s.stepJump[ci],
          'winPos': winPos,
          'winNeg': winNeg,
          'same': same,
          'total': winTotal,
          'purity': winTotal > 0 ? same / winTotal : 0.0,
          'coherent': same >= 3 && winTotal > 0 && same / winTotal >= 0.75,
        });
      }
      final verSet2 = <int>{};
      final slopes2 = <double>[];
      for (int k = 0; k + 1 < coh2.length; k++) {
        final a = coh2[k], b = coh2[k + 1];
        final signA = s.stepJump[a] > 0 ? 1 : -1;
        final signB = s.stepJump[b] > 0 ? 1 : -1;
        final gapSec = s.t[b] - s.t[a];
        final rec = <String, dynamic>{
          'aT': s.t[a],
          'bT': s.t[b],
          'gap': gapSec,
          'signA': signA,
          'signB': signB,
        };
        if (signA != signB) {
          rec['stage'] = 'signMismatch';
          pairs.add(rec);
          continue;
        }
        if (gapSec < 0.70 || gapSec > 4.50) {
          rec['stage'] = 'gapOutOfRange';
          pairs.add(rec);
          continue;
        }
        totalInt2++;
        final idx = [
          for (int i = a; i <= b; i++)
            if (s.t[i] - s.t[a] > 0.05 && s.t[b] - s.t[i] > 0.02) i
        ];
        if (idx.length < 3) {
          rec['stage'] = 'tooFewPoints';
          rec['nPts'] = idx.length;
          pairs.add(rec);
          continue;
        }
        var sw = 0.0, st = 0.0, sp = 0.0;
        for (final i in idx) {
          sw += s.w[i];
          st += s.w[i] * s.t[i];
          sp += s.w[i] * s.dWide[i];
        }
        if (sw <= 0) {
          rec['stage'] = 'zeroWeight';
          pairs.add(rec);
          continue;
        }
        final mt = st / sw;
        final mp = sp / sw;
        double num = 0, den = 0;
        for (final i in idx) {
          num += s.w[i] * (s.t[i] - mt) * (s.dWide[i] - mp);
          den += s.w[i] * (s.t[i] - mt) * (s.t[i] - mt);
        }
        if (den < 1e-9) {
          rec['stage'] = 'zeroDenominator';
          pairs.add(rec);
          continue;
        }
        final slope = num / den;
        final slopeNoise = s.sigma / math.sqrt(den);
        final slopeFloor = math.max(1.5 * slopeNoise, 0.02);
        rec['slope'] = slope;
        rec['slopeFloor'] = slopeFloor;
        if (slope * signA >= 0 || slope.abs() < slopeFloor) {
          rec['stage'] = 'slopeFail';
          pairs.add(rec);
          continue;
        }
        double medianInWindow(double t0, double t1, double fallback) {
          final vals = <double>[];
          for (int i = 0; i < s.m; i++) {
            if (s.t[i] >= t0 && s.t[i] <= t1) vals.add(s.dWide[i]);
          }
          return vals.isEmpty ? fallback : _medianS4(vals);
        }

        final postA =
            medianInWindow(s.t[a] + 0.02, s.t[a] + 0.5, s.dWide[a]);
        final preB =
            medianInWindow(s.t[b] - 0.5, s.t[b] - 0.02, s.dWide[b]);
        final netDisp = preB - postA;
        rec['netDisp'] = netDisp;
        rec['netDispNeed'] = 0.30 * s.stepJump[a].abs();
        if (netDisp * signA >= 0 ||
            netDisp.abs() < 0.30 * s.stepJump[a].abs()) {
          rec['stage'] = 'netDispFail';
          pairs.add(rec);
          continue;
        }
        validInt2++;
        verSet2.add(a);
        verSet2.add(b);
        slopes2.add(slope);
        rec['stage'] = 'pass';
        pairs.add(rec);
      }
      final verBeats2List = verSet2.toList()..sort();
      verBeats2 = verBeats2List;
      verN2 = verBeats2.length;
      final rate2 = totalInt2 == 0 ? 0.0 : validInt2 / totalInt2;
      suspectedA2 = verBeats2.length >= 4 && rate2 >= 0.60;
    }
  }
  return _A2S4(aDom, domN, crispN, keptN, coh2N, verN2, validInt2, totalInt2,
      suspectedA2, [for (final bi in verBeats2) s.t[bi]], pairs, keptCands);
}

// ---------- v3 Channel A mirror (transcribed from iris_waveform_v3.dart) ----------
// Only the Channel A half of _judgeSegment (the beat-time source for
// CR-05). Fidelity: per segment, (cand, beats, cons, verified,
// suspectedA) must equal the real detector's irisV3Debug 'A ...' line.

class _SegV3 {
  final List<double> t, p, w, d, stepResp, stepShort;
  final double sigma, stepFloor, looseFloor;
  final int m;
  late final List<int> cand, candLoose;
  late final int looseSameSign;
  _SegV3(List<FrameLandmarks> frames, List<int> seg, List<double?> pos,
      List<double> weight, this.sigma)
      : m = seg.length,
        t = [for (final i in seg) frames[i].tMs / 1000.0],
        p = [for (final i in seg) pos[i]!],
        w = [for (final i in seg) weight[i]],
        d = List<double>.filled(seg.length, 0),
        stepResp = List<double>.filled(seg.length, 0),
        stepShort = List<double>.filled(seg.length, 0),
        stepFloor = math.max(2.8 * sigma, 0.014),
        looseFloor = math.max(2.0 * sigma, 0.010) {
    for (int i = 0; i < m; i++) {
      final win = <double>[];
      for (int j = 0; j < m; j++) {
        if ((t[j] - t[i]).abs() * 1000 <= 1250) win.add(p[j]);
        if (t[j] - t[i] > 1.25) break;
      }
      d[i] = p[i] - _medianS4(win);
    }
    for (int i = 0; i < m; i++) {
      final before = _wMean(0, i, t[i] - 0.110, t[i] - 0.001);
      final after = _wMean(i + 1, m, t[i] + 0.001, t[i] + 0.110);
      if (before.isNaN || after.isNaN) continue;
      stepResp[i] = after - before;
      final bS = _wMean(0, i, t[i] - 0.055, t[i] - 0.001);
      final aS = _wMean(i + 1, m, t[i] + 0.001, t[i] + 0.055);
      stepShort[i] = (bS.isNaN || aS.isNaN) ? 0 : aS - bS;
    }
    cand = _scanCandidates(stepFloor);
    candLoose = _scanCandidates(looseFloor);
    if (candLoose.isEmpty) {
      looseSameSign = 0;
    } else {
      final lp = candLoose.where((i) => stepResp[i] > 0).length;
      looseSameSign = math.max(lp, candLoose.length - lp);
    }
  }

  double _wMean(int from, int to, double t0, double t1) {
    var sw = 0.0, sv = 0.0;
    for (int j = from; j < to; j++) {
      if (t[j] >= t0 && t[j] <= t1) {
        sw += w[j];
        sv += w[j] * d[j];
      }
    }
    return sw > 0 ? sv / sw : double.nan;
  }

  List<int> _scanCandidates(double floor) {
    final out = <int>[];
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
}

class _V3AS4 {
  final int cand, beats, verified, intervals;
  final double cons;
  final bool suspected;
  final List<double> beatTimes;
  final List<Map<String, dynamic>> intervalDiags;
  const _V3AS4(this.cand, this.beats, this.verified, this.intervals,
      this.cons, this.suspected, this.beatTimes, this.intervalDiags);
}

_V3AS4 _v3aS4(_SegV3 s) {
  final posSteps = s.cand.where((i) => s.stepResp[i] > 0).length;
  final negSteps = s.cand.length - posSteps;
  final stepSign = posSteps >= negSteps ? 1 : -1;
  final consistency = s.cand.isEmpty
      ? 0.0
      : math.max(posSteps, negSteps) / s.cand.length;
  final beats = consistency >= 0.8
      ? s.cand
          .where((i) => (s.stepResp[i] > 0 ? 1 : -1) == stepSign)
          .toList()
      : <int>[];
  var verified = 0;
  final slowSlopes = <double>[];
  final intervalDiags = <Map<String, dynamic>>[];
  for (int k = 0; k + 1 < beats.length; k++) {
    final a = beats[k], b = beats[k + 1];
    final idx = [
      for (int i = a; i <= b; i++)
        if (s.t[i] - s.t[a] > 0.06 && s.t[b] - s.t[i] > 0.02) i
    ];
    final rec = <String, dynamic>{'aT': s.t[a], 'bT': s.t[b]};
    if (idx.length < 4) {
      rec['stage'] = 'tooFewPoints';
      rec['nPts'] = idx.length;
      intervalDiags.add(rec);
      continue;
    }
    var sw = 0.0, st = 0.0, sp = 0.0;
    for (final i in idx) {
      sw += s.w[i];
      st += s.w[i] * s.t[i];
      sp += s.w[i] * s.d[i];
    }
    if (sw <= 0) {
      rec['stage'] = 'zeroWeight';
      intervalDiags.add(rec);
      continue;
    }
    final mt = st / sw;
    final mp = sp / sw;
    double num = 0, den = 0;
    for (final i in idx) {
      num += s.w[i] * (s.t[i] - mt) * (s.d[i] - mp);
      den += s.w[i] * (s.t[i] - mt) * (s.t[i] - mt);
    }
    if (den < 1e-9) {
      rec['stage'] = 'zeroDenominator';
      intervalDiags.add(rec);
      continue;
    }
    final slope = num / den;
    final slopeNoise = s.sigma / math.sqrt(den);
    final slopeFloor = math.max(1.5 * slopeNoise, 0.02);
    rec['slope'] = slope;
    rec['slopeFloor'] = slopeFloor;
    if (slope * stepSign < 0 && slope.abs() >= slopeFloor) {
      verified++;
      slowSlopes.add(slope);
      rec['stage'] = 'pass';
    } else {
      rec['stage'] = 'slopeFail';
    }
    intervalDiags.add(rec);
  }
  final intervals = beats.length - 1;
  final verifyRate = intervals == 0 ? 0.0 : verified / intervals;
  final suspectedA = beats.length >= 3 && verifyRate >= 0.6;
  return _V3AS4(
      s.cand.length,
      beats.length,
      verified,
      intervals,
      consistency,
      suspectedA,
      [for (final bi in beats) s.t[bi]],
      intervalDiags);
}

// ---------- frozen id lists (copied from the Step 3d eval test) ----------

const List<String> _step12Ids = [
  'bad_codec_fixation',
  'bad_codec_nys',
  'bad_dark_fixation',
  'bad_dark_nys',
  'bad_headstrong_fixation',
  'bad_headstrong_nys',
  'bad_lowfps_nys',
  'neg_blink_only',
  'neg_fixation_bright',
  'neg_fixation_dim',
  'neg_gaze_shift',
  'neg_gaze_shift_vertical',
  'neg_head_drift',
  'neg_head_sway',
  'neg_pursuit_fast',
  'neg_pursuit_slow',
  'pos_f1p0_le_s10_a100',
  'pos_f1p0_le_s20_a100',
  'pos_f1p0_le_s40_a100',
  'pos_f1p0_ri_s10_a100',
  'pos_f1p0_ri_s20_a100',
  'pos_f1p0_ri_s40_a100',
  'pos_f2p0_le_s10_a100',
  'pos_f2p0_le_s20_a100',
  'pos_f2p0_le_s20_a50',
  'pos_f2p0_le_s40_a100',
  'pos_f2p0_le_s40_a50',
  'pos_f2p0_ri_s10_a100',
  'pos_f2p0_ri_s20_a100',
  'pos_f2p0_ri_s20_a50',
  'pos_f2p0_ri_s40_a100',
  'pos_f2p0_ri_s40_a50',
  'pos_f3p5_le_s10_a100',
  'pos_f3p5_le_s20_a100',
  'pos_f3p5_le_s20_a50',
  'pos_f3p5_le_s40_a100',
  'pos_f3p5_le_s40_a50',
  'pos_f3p5_ri_s10_a100',
  'pos_f3p5_ri_s20_a100',
  'pos_f3p5_ri_s20_a50',
  'pos_f3p5_ri_s40_a100',
  'pos_f3p5_ri_s40_a50',
  'pos_f5p0_le_s10_a100',
  'pos_f5p0_le_s20_a100',
  'pos_f5p0_le_s40_a100',
  'pos_f5p0_ri_s10_a100',
  'pos_f5p0_ri_s20_a100',
  'pos_f5p0_ri_s40_a100',
];

const List<String> _oknStamps = [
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

const List<String> _deviceNegStamps = [
  '1795568287901',
  '1795568478689',
  '1795586936950',
  '1795590948205',
  '1795590998805',
  '1795597703030',
];

const Map<String, (String, String)> _moran = {
  'RN01_DownbeatNys_MORAN': ('target', 'down'),
  'RN02_VestibularNysFrenzelFace_MORAN': ('target', ''),
  'RN03_SpasmusNutans_MORAN': ('offtarget', ''),
  'RN04_CongenitalNys_MORAN': ('offtarget', ''),
  'RN05_SquareWaveJerks_MORAN': ('offtarget', ''),
  'RN06_ConvergenceRetractionNys_MORAN': ('offtarget', ''),
};

const List<String> _tierA = [
  'CR-02',
  'CR-03',
  'CR-04',
  'CR-05',
  'CR-08-V1',
  'CR-08-V2',
  'CR-08-V3',
  'CR-09',
  'CR-15',
  'CR-18',
  'CR-19',
];

// ---------- synthetic grid generator (verbatim from the Step 3d eval) ----------

class _GaussS4 {
  final math.Random _r;
  _GaussS4(this._r);
  double next() {
    final u1 = math.max(_r.nextDouble(), 1e-9);
    final u2 = _r.nextDouble();
    return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
  }
}

double Function(double) _sawS4(double freqHz, double excursion, int fastSign) {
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

const double _lwS4 = 0.12;

List<FrameLandmarks> _synthS4({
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
  final g = _GaussS4(rnd);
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
    double nI() => g.next() * sigmaUnits * _lwS4;
    double nC() => g.next() * sigmaUnits * _lwS4 * 0.5;
    frames.add(FrameLandmarks(
      tMs: (t * 1000).round(),
      irisL: inBlink ? null : Pt(0.36 + dH * _lwS4 + nI(), 0.50 + dV * _lwS4 + nI()),
      irisR: inBlink ? null : Pt(0.66 + dH * _lwS4 + nI(), 0.50 + dV * _lwS4 + nI()),
      canthusLi: Pt(0.30 + nC(), 0.50 + nC()),
      canthusLo: Pt(0.42 + nC(), 0.50 + nC()),
      canthusRi: Pt(0.60 + nC(), 0.50 + nC()),
      canthusRo: Pt(0.72 + nC(), 0.50 + nC()),
      confidence: inBlink ? 0.0 : 1.0,
    ));
  }
  return frames;
}

void main() {
  test('step4_display_closure', () {
    // Task 2: today's analyzeCapture (real, v3) + gate mirror for
    // v4/v4.1d-full, on 6 queues; old-vs-new fps estimator per item.
    // Fidelity: mirror-v3 must equal the real analyzeCapture on every
    // item (gate, displayTri, sigmaH/V); mirror median-fps must equal
    // the real validFps on every item.
    var mirrorMismatch = 0;
    var fpsMirrorMismatch = 0;
    final items = <Map<String, dynamic>>[];

    Map<String, dynamic> runItem(
        String queue, String id, List<FrameLandmarks> frames) {
      final sorted = List<FrameLandmarks>.of(frames)
        ..sort((a, b) => a.tMs.compareTo(b.tMs));
      final real = analyzeCapture(sorted, source: FrameSource.offlineFrames);
      final fpsNew = real.fps;
      final fpsOld = _oldValidFpsS4(sorted);
      final fpsMirror = _newValidFpsMirrorS4(sorted);
      if ((fpsMirror - fpsNew).abs() > 1e-9) fpsMirrorMismatch++;
      final r3 = real.result;
      final r4 = analyzeIrisSeriesV4(sorted);
      final r41 = analyzeIrisSeriesV41(sorted, V41Config.full);

      Map<String, dynamic> perVariant(
          TriState combined, AxisVerdict h, AxisVerdict v) {
        final gNew = _gateMirror(
            combined, h.noiseSigmaU, v.noiseSigmaU, fpsNew, sorted.length);
        final gOld = _gateMirror(
            combined, h.noiseSigmaU, v.noiseSigmaU, fpsOld, sorted.length);
        return {
          'triRaw': _triName(combined),
          'beatsH': h.beatCount,
          'beatsV': v.beatCount,
          'dirH': h.fastPhaseDirection,
          'dirV': v.fastPhaseDirection,
          'sigmaH': h.noiseSigmaU,
          'sigmaV': v.noiseSigmaU,
          'validFracH': h.validFraction,
          'validFracV': v.validFraction,
          'gateNew': gNew.gate,
          'displayNew': gNew.displayTri,
          'gateOld': gOld.gate,
          'displayOld': gOld.displayTri,
        };
      }

      final m3 = perVariant(r3.combined, r3.horizontal, r3.vertical);
      if (m3['gateNew'] != real.gateReason ||
          m3['displayNew'] != real.displayTri.name ||
          ((real.sigmaU - (m3['sigmaH'] as double)).abs() > 1e-12) ||
          ((real.sigmaUV - (m3['sigmaV'] as double)).abs() > 1e-12)) {
        mirrorMismatch++;
        // ignore: avoid_print
        print('MIRROR_MISMATCH $id real gate=${real.gateReason} '
            'display=${real.displayTri.name} mirror=$m3');
      }
      final m4 = perVariant(r4.combined, r4.horizontal, r4.vertical);
      final m41 = perVariant(r41.combined, r41.horizontal, r41.vertical);
      return {
        'queue': queue,
        'id': id,
        'nFrames': sorted.length,
        'fpsNew': fpsNew,
        'fpsOld': fpsOld,
        'rawFps': real.rawFps,
        'v3': m3,
        'v4': m4,
        'v41full': m41,
        'v41chH': r41.channelH,
        'v41chV': r41.channelV,
      };
    }

    // Queue: step-12 replay frames (48).
    final step12Dir = '$_dataRoot/replay/out_step12/frames';
    for (final id in _step12Ids) {
      items.add(runItem(
          'step12', id, _loadFramesFile('$step12Dir/$id.frames.json')));
    }
    // Queue: eye-frontend b2 series (48).
    final b2Dir = '$_dataRoot/v4_backtest/inputs/b2';
    for (final id in _step12Ids) {
      items.add(
          runItem('eyeFrontend', id, _loadFramesFile('$b2Dir/$id.frames.json')));
    }
    // Queue: OKN 10.
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    for (final s in _oknStamps) {
      items.add(runItem('okn', s, _loadWaveSeries('$oknDir/$s.wave.json')));
    }
    // Queue: device healthy negatives (6).
    final corpusDir = oknDir;
    final deviceDir =
        '$_dataRoot/v4_backtest/inputs/okn/device_takes_2026-11-25';
    for (final s in _deviceNegStamps) {
      final inDevice = File('$deviceDir/$s.wave.json').existsSync();
      final path =
          inDevice ? '$deviceDir/$s.wave.json' : '$corpusDir/$s.wave.json';
      items.add(runItem('deviceNeg', s, _loadWaveSeries(path)));
    }
    // Queue: Polanco 2 segments.
    final polCandidates = [
      '$_dataRoot/polanco_out_20261130/frames',
      '$_dataRoot/v4_backtest/inputs/validation/polanco_2026-11-30/replay_out/frames',
      '$_dataRoot/validation/polanco_2026-11-30/replay_out/frames',
    ];
    String? polDir;
    for (final c in polCandidates) {
      if (File('$c/POL_S1.frames.json').existsSync()) {
        polDir = c;
        break;
      }
    }
    if (polDir == null) fail('Polanco frames not found under any candidate dir');
    for (final id in ['POL_S1', 'POL_S2']) {
      items.add(
          runItem('polanco', id, _loadFramesFile('$polDir/$id.frames.json')));
    }
    // Queue: clinical 17 (6 Moran + 11 Tier A).
    for (final e in _moran.entries) {
      final path =
          '$_dataRoot/realnys_out_20261130/frames/${e.key}.frames.json';
      items.add(runItem('clinical', e.key, _loadFramesFile(path)));
    }
    for (final id in _tierA) {
      final path = '$_dataRoot/clinical_run/out/frames/$id.frames.json';
      items.add(runItem('clinical', id, _loadFramesFile(path)));
    }

    // Per-queue x variant display tallies (new estimator) + flips.
    Map<String, Map<String, int>> tally(String variant, String field) {
      final out = <String, Map<String, int>>{};
      for (final it in items) {
        final q = it['queue'] as String;
        final v = (it[variant] as Map<String, dynamic>)[field] as String;
        out.putIfAbsent(q, () => {});
        out[q]![v] = (out[q]![v] ?? 0) + 1;
      }
      return out;
    }

    final flips = <Map<String, dynamic>>[];
    for (final it in items) {
      for (final v in ['v3', 'v4', 'v41full']) {
        final vm = it[v] as Map<String, dynamic>;
        if (vm['gateNew'] != vm['gateOld'] ||
            vm['displayNew'] != vm['displayOld']) {
          flips.add({
            'queue': it['queue'],
            'id': it['id'],
            'variant': v,
            'fpsNew': it['fpsNew'],
            'fpsOld': it['fpsOld'],
            'gateNew': vm['gateNew'],
            'gateOld': vm['gateOld'],
            'displayNew': vm['displayNew'],
            'displayOld': vm['displayOld'],
            'triRaw': vm['triRaw'],
          });
        }
      }
    }

    // Frozen step-12 display baseline (replay/evidence_step12/results.json).
    Map<String, dynamic> frozenStep12 = {};
    var frozenStep12Compared = 0;
    var frozenStep12Diffs = 0;
    final frozenDiffs = <Map<String, dynamic>>[];
    final frozenPath = '$_dataRoot/replay/evidence_step12/results.json';
    if (File(frozenPath).existsSync()) {
      final frozen = jsonDecode(File(frozenPath).readAsStringSync())
          as Map<String, dynamic>;
      for (final it in items.where((e) => e['queue'] == 'step12')) {
        final id = it['id'] as String;
        final f = frozen[id] as Map<String, dynamic>?;
        if (f == null) continue;
        final off = f['offline'] as Map<String, dynamic>;
        final v3 = it['v3'] as Map<String, dynamic>;
        frozenStep12Compared++;
        final sameDisplay = v3['displayNew'] == off['tri_display'];
        final sameGate = v3['gateNew'] == off['gate_reason'];
        if (!sameDisplay || !sameGate) {
          frozenStep12Diffs++;
          frozenDiffs.add({
            'id': id,
            'frozenGate': off['gate_reason'],
            'todayGate': v3['gateNew'],
            'frozenDisplay': off['tri_display'],
            'todayDisplay': v3['displayNew'],
            'frozenValidFps': off['valid_fps'],
            'todayFpsNew': it['fpsNew'],
            'todayFpsOld': it['fpsOld'],
            'triRaw': v3['triRaw'],
          });
        }
      }
      frozenStep12 = {
        'file': frozenPath,
        'compared': frozenStep12Compared,
        'diffs': frozenStep12Diffs,
        'diffItems': frozenDiffs,
      };
    } else {
      frozenStep12 = {'file': frozenPath, 'missing': true};
    }

    final doc = {
      'leg': 'step4_display_closure',
      'n': items.length,
      'fidelity': {
        'mirrorV3VsRealAnalyzeCaptureMismatches': mirrorMismatch,
        'mirrorMedianFpsVsRealValidFpsMismatches': fpsMirrorMismatch,
      },
      'displayTallyNew': {
        for (final v in ['v3', 'v4', 'v41full']) v: tally(v, 'displayNew'),
      },
      'displayTallyOld': {
        for (final v in ['v3', 'v4', 'v41full']) v: tally(v, 'displayOld'),
      },
      'gateTallyNew': {
        for (final v in ['v3', 'v4', 'v41full']) v: tally(v, 'gateNew'),
      },
      'gateTallyOld': {
        for (final v in ['v3', 'v4', 'v41full']) v: tally(v, 'gateOld'),
      },
      'estimatorFlips': flips,
      'frozenStep12': frozenStep12,
      'items': items,
    };
    _writeStep4('step4_display_closure', doc);
    // ignore: avoid_print
    print('STEP4_CLOSURE n=${items.length} mirrorMismatch=$mirrorMismatch '
        'fpsMirrorMismatch=$fpsMirrorMismatch flips=${flips.length} '
        'frozenStep12Diffs=$frozenStep12Diffs');
    expect(mirrorMismatch, 0,
        reason: 'gate mirror must reproduce real analyzeCapture (v3)');
    expect(fpsMirrorMismatch, 0,
        reason: 'mirror counting must reproduce real validFps');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('step4_grid_gate_drift', () {
    // Task 2 (gate-drift localization): regenerate the 442 grid cells
    // with the frozen generator, run the v3 detector, and compute the
    // gate under BOTH fps calibres on the same frames. Old-form gates
    // are compared cell-by-cell against the frozen grid_after2.csv gate
    // column (synced read-only to v4_backtest/grid_after2.csv); fresh
    // detector columns are compared against the same CSV's tri/beats.
    final rows = <Map<String, dynamic>>[];
    var fpsMirrorMismatch = 0;

    void runCell(String kind, double freq, double exc, int sign, String axis,
        double sigma, double fps, int seed, List<FrameLandmarks> frames,
        String? truthDir) {
      final r3 = analyzeIrisSeriesV3(frames);
      final am = _axisMap(axis == 'H' ? r3.horizontal : r3.vertical);
      final fpsNew = validFps(frames);
      final fpsOld = _oldValidFpsS4(frames);
      if ((_newValidFpsMirrorS4(frames) - fpsNew).abs() > 1e-9) {
        fpsMirrorMismatch++;
      }
      final gNew = _gateMirror(r3.combined, r3.horizontal.noiseSigmaU,
          r3.vertical.noiseSigmaU, fpsNew, frames.length);
      final gOld = _gateMirror(r3.combined, r3.horizontal.noiseSigmaU,
          r3.vertical.noiseSigmaU, fpsOld, frames.length);
      rows.add({
        'kind': kind,
        'freq': freq,
        'exc': exc,
        'sign': sign,
        'axis': axis,
        'sigma': sigma,
        'fps': fps,
        'seed': seed,
        'truthDir': truthDir,
        'v3triAxis': am['tri'],
        'v3combined': r3.combined.name,
        'v3beatsAxis': am['beats'],
        'v3dirAxis': am['dir'],
        'fpsNew': fpsNew,
        'fpsOld': fpsOld,
        'gateNew': gNew.gate,
        'displayNew': gNew.displayTri,
        'gateOld': gOld.gate,
        'displayOld': gOld.displayTri,
      });
    }

    for (final sigma in [0.01, 0.03, 0.10]) {
      for (final freq in [0.5, 1.0, 2.0, 3.0, 3.5, 4.0, 5.0, 6.0]) {
        for (final exc in [0.03, 0.05, 0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = _synthS4(
                dispH: _sawS4(freq, exc, sign), sigmaUnits: sigma);
            runCell('nys', freq, exc, sign, 'H', sigma, 20, 7, frames,
                sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    for (final sigma in [0.01, 0.03]) {
      for (final freq in [1.0, 2.0, 3.5, 5.0]) {
        for (final exc in [0.05, 0.12]) {
          for (final sign in [1, -1]) {
            final frames = _synthS4(
                dispH: (_) => 0,
                dispV: _sawS4(freq, exc, sign),
                sigmaUnits: sigma);
            runCell('nysV', freq, exc, sign, 'V', sigma, 20, 7, frames,
                sign > 0 ? 'up' : 'down');
          }
        }
      }
    }
    for (final sigma in [0.01, 0.03]) {
      for (final freq in [3.0, 3.5, 4.0, 5.0, 6.0]) {
        for (final exc in [0.05, 0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = _synthS4(
                dispH: _sawS4(freq, exc, sign), sigmaUnits: sigma, fps: 30);
            runCell('nys30', freq, exc, sign, 'H', sigma, 30, 7, frames,
                sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    for (final sigma in [0.03, 0.10]) {
      for (final freq in [1.0, 2.0, 3.5, 5.0]) {
        for (final drawn in [0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = _synthS4(
                dispH: _sawS4(freq, drawn * 0.35, sign), sigmaUnits: sigma);
            runCell('nysComp', freq, drawn, sign, 'H', sigma, 20, 7,
                frames, sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    final negDefs = <String, List<FrameLandmarks> Function(double, int)>{
      'fixation': (s, seed) =>
          _synthS4(dispH: (_) => 0, sigmaUnits: s, seed: seed),
      'blinkHeavy': (s, seed) => _synthS4(
          dispH: (_) => 0, sigmaUnits: s, seed: seed, blinkRatePerSec: 0.8),
      'saccades': (s, seed) {
        final rnd = math.Random(seed);
        final steps = <(double, double)>[];
        var level = 0.0;
        for (var t = 1.5; t < 14; t += 1.5 + rnd.nextDouble()) {
          level = (rnd.nextDouble() - 0.5) * 0.3;
          steps.add((t, level));
        }
        return _synthS4(
            dispH: (t) {
              var v = 0.0;
              for (final st in steps) {
                if (t >= st.$1) v = st.$2;
              }
              return v;
            },
            sigmaUnits: s,
            seed: seed);
      },
      'pursuit03': (s, seed) => _synthS4(
          dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.3 * t),
          sigmaUnits: s,
          seed: seed),
      'pursuit06': (s, seed) => _synthS4(
          dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.6 * t),
          sigmaUnits: s,
          seed: seed),
      'headSway': (s, seed) => _synthS4(
          dispH: (t) => 0.08 * math.sin(2 * math.pi * 0.15 * t),
          sigmaUnits: s,
          seed: seed),
      'headDrift': (s, seed) => _synthS4(
          dispH: (t) => -0.10 + 0.20 * (t / 15), sigmaUnits: s, seed: seed),
    };
    for (final sigma in [0.01, 0.03, 0.10]) {
      for (final seed in [7, 21]) {
        negDefs.forEach((name, gen) {
          runCell('neg_$name', 0, 0, 0, 'H', sigma, 20, seed,
              gen(sigma, seed), null);
        });
      }
    }

    // Transition counts old -> new gate.
    final transitions = <String, int>{};
    for (final r in rows) {
      final k = '${r['gateOld']}->${r['gateNew']}';
      transitions[k] = (transitions[k] ?? 0) + 1;
    }
    Map<String, int> gateCounts(String field) {
      final out = <String, int>{};
      for (final r in rows) {
        final g = r[field] as String;
        out[g] = (out[g] ?? 0) + 1;
      }
      return out;
    }

    // Cell-by-cell comparison against the frozen grid_after2.csv.
    var csvCompared = 0;
    var csvGateMatch = 0;
    var csvGateMismatch = 0;
    var csvTriMatch = 0;
    var csvTriMismatch = 0;
    final csvMismatches = <Map<String, dynamic>>[];
    final csvPath = '$_dataRoot/v4_backtest/grid_after2.csv';
    var csvPresent = false;
    if (File(csvPath).existsSync()) {
      csvPresent = true;
      final lines = File(csvPath).readAsStringSync().split('\n');
      final header = lines.first.split(',');
      final gi = {
        for (int i = 0; i < header.length; i++) header[i]: i,
      };
      String keyOf(List<String> c) =>
          '${c[gi['kind']!]}|${c[gi['freq']!]}|${c[gi['exc']!]}|${c[gi['sign']!]}|'
          '${c[gi['axis']!]}|${c[gi['sigma']!]}|${c[gi['fps']!]}|${c[gi['seed']!]}';
      final csvByKey = <String, List<String>>{};
      for (final line in lines.skip(1)) {
        if (line.trim().isEmpty) continue;
        final c = line.split(',');
        csvByKey[keyOf(c)] = c;
      }
      for (final r in rows) {
        final key =
            '${r['kind']}|${(r['freq'] as double).toString()}|${(r['exc'] as double).toString()}|${r['sign']}|${r['axis']}|${(r['sigma'] as double).toString()}|${(r['fps'] as double).toString()}|${r['seed']}';
        final c = csvByKey[key];
        if (c == null) {
          csvMismatches.add({'key': key, 'problem': 'noCsvRow'});
          continue;
        }
        csvCompared++;
        if (r['gateOld'] == c[gi['gate']!]) {
          csvGateMatch++;
        } else {
          csvGateMismatch++;
          if (csvMismatches.length < 20) {
            csvMismatches.add({
              'key': key,
              'problem': 'gate',
              'csvGate': c[gi['gate']!],
              'oldGate': r['gateOld'],
              'fpsOld': r['fpsOld'],
              'fpsNew': r['fpsNew'],
            });
          }
        }
        final triOk = r['v3triAxis'] == c[gi['tri_axis']!] &&
            r['v3combined'] == c[gi['tri_combined']!] &&
            (r['v3beatsAxis'] as int) == int.parse(c[gi['beats']!]);
        if (triOk) {
          csvTriMatch++;
        } else {
          csvTriMismatch++;
          if (csvMismatches.length < 20) {
            csvMismatches.add({
              'key': key,
              'problem': 'tri',
              'csvTri': '${c[gi['tri_axis']!]}/${c[gi['tri_combined']!]}/${c[gi['beats']!]}',
              'freshTri':
                  '${r['v3triAxis']}/${r['v3combined']}/${r['v3beatsAxis']}',
            });
          }
        }
      }
    }

    final doc = {
      'leg': 'step4_grid_gate_drift',
      'nCells': rows.length,
      'fidelity': {
        'mirrorMedianFpsVsRealValidFpsMismatches': fpsMirrorMismatch,
      },
      'gateCountsOld': gateCounts('gateOld'),
      'gateCountsNew': gateCounts('gateNew'),
      'transitionsOldToNew': transitions,
      'frozenCsv': {
        'path': csvPath,
        'present': csvPresent,
        'compared': csvCompared,
        'gateMatch': csvGateMatch,
        'gateMismatch': csvGateMismatch,
        'triMatch': csvTriMatch,
        'triMismatch': csvTriMismatch,
        'mismatches': csvMismatches,
      },
      'rows': rows,
    };
    _writeStep4('step4_grid_gate_drift', doc);
    // ignore: avoid_print
    print('STEP4_GRID n=${rows.length} transitions=$transitions '
        'csvGate=$csvGateMatch/$csvCompared csvTri=$csvTriMatch/$csvCompared '
        'fpsMirrorMismatch=$fpsMirrorMismatch');
    expect(rows.length, 442, reason: 'grid must have 442 cells');
    expect(fpsMirrorMismatch, 0,
        reason: 'mirror counting must reproduce real validFps');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('step4_clinical_dissection', () {
    // Task 3: per-target valid-frame accounting + pure detector output
    // (validFrac 0.6 gate ignored) + CR-05 deep dive. Fidelity: the
    // fusion mirror's validFrac must equal the detector's on every
    // item; the v3 / v4.1d segment mirrors must equal the live debug
    // lines on CR-05.
    final items = <Map<String, dynamic>>[];
    var validFracMismatch = 0;
    Map<String, dynamic>? cr05;

    String pureClass(AxisVerdict a, int nValid, bool judgedAny) {
      if (a.triState == TriState.suspectedNystagmus) return 'suspected';
      if (a.validFraction < 0.4 || nValid < 20) {
        return 'abstain:validFrac<0.4';
      }
      if (a.noiseSigmaU == 0) return 'abstain:sigma-unmeasurable';
      if (!judgedAny) return 'abstain:no-judged-segment';
      if (a.validFraction < 0.6) {
        return 'gate0.6->insufficientQuality|pure:notSeen';
      }
      return 'notSeen';
    }

    Map<String, dynamic> pureAxis(
        AxisVerdict a, int nValid, bool judgedAny, String? channel) {
      return {
        'tri': a.triState.name,
        'pure': pureClass(a, nValid, judgedAny),
        'beats': a.beatCount,
        'beatsHigh': a.beatCountHigh,
        'dir': a.fastPhaseDirection,
        'slowV': a.slowPhaseVelocity,
        'sigma': a.noiseSigmaU,
        'validFrac': a.validFraction,
        if (channel != null) 'channel': channel,
      };
    }

    final allIds = <(String, String, String)>[
      for (final e in _moran.entries) (e.key, e.value.$1, e.value.$2),
      for (final id in _tierA) (id, 'target', ''),
    ];
    for (final (id, truth, truthDir) in allIds) {
      final group = _moran.containsKey(id) ? 'moran' : 'tierA';
      final path = group == 'moran'
          ? '$_dataRoot/realnys_out_20261130/frames/$id.frames.json'
          : '$_dataRoot/clinical_run/out/frames/$id.frames.json';
      final frames = _loadFramesFile(path)
        ..sort((a, b) => a.tMs.compareTo(b.tMs));
      final v3Lines = <String>[];
      final savedV3 = irisV3Debug;
      irisV3Debug = (line) => v3Lines.add(line);
      late dynamic r3;
      try {
        r3 = analyzeIrisSeriesV3(frames);
      } finally {
        irisV3Debug = savedV3;
      }
      final v41Lines = <String>[];
      final savedV41 = irisV41Debug;
      irisV41Debug = (line) => v41Lines.add(line);
      late dynamic r41;
      try {
        r41 = analyzeIrisSeriesV41(frames, V41Config.full);
      } finally {
        irisV41Debug = savedV41;
      }
      final fuseH = _fuseS4(frames, true);
      final fuseV = _fuseS4(frames, false);
      final validSame =
          fuseH.validIdx.length == fuseV.validIdx.length &&
              fuseH.validIdx
                  .asMap()
                  .entries
                  .every((e) => e.value == fuseV.validIdx[e.key]);
      final nValid = fuseH.validIdx.length;
      final validFrac = frames.isEmpty ? 0.0 : nValid / frames.length;
      if ((validFrac - r3.horizontal.validFraction).abs() > 1e-12 ||
          (validFrac - r41.horizontal.validFraction).abs() > 1e-12) {
        validFracMismatch++;
      }
      final segs = _segmentsS4(fuseH.validIdx, frames);
      bool judged(List<int> seg) {
        if (seg.length < 10) return false;
        final dur =
            (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
        return dur >= 2.0;
      }

      final judgedSegs = segs.where(judged).toList();
      final judgedAny = judgedSegs.isNotEmpty;
      final fps = validFps(frames);
      final validSecondsApprox = fps > 0 ? nValid / fps : 0.0;
      final spanSeconds = nValid > 0
          ? (frames[fuseH.validIdx.last].tMs -
                  frames[fuseH.validIdx.first].tMs) /
              1000.0
          : 0.0;
      Map<String, dynamic>? longest;
      for (final seg in segs) {
        final sSec = frames[seg.first].tMs / 1000.0;
        final eSec = frames[seg.last].tMs / 1000.0;
        final cand = {
          'frames': seg.length,
          'seconds': eSec - sSec,
          'startS': sSec,
          'endS': eSec,
          'judged': judged(seg),
        };
        if (longest == null ||
            (cand['seconds'] as double) > (longest['seconds'] as double)) {
          longest = cand;
        }
      }
      final rec = <String, dynamic>{
        'id': id,
        'group': group,
        'truth': truth,
        'truthDir': truthDir,
        'nFrames': frames.length,
        'nValid': nValid,
        'validFrac': validFrac,
        'validAxesSame': validSame,
        'validSecondsApprox': validSecondsApprox,
        'validSpanSeconds': spanSeconds,
        'nSegments': segs.length,
        'nJudgedSegments': judgedSegs.length,
        'longestSegment': longest,
        'v3': {
          'combined': _triName(r3.combined as TriState),
          'h': pureAxis(r3.horizontal as AxisVerdict, nValid, judgedAny, null),
          'v': pureAxis(r3.vertical as AxisVerdict, nValid, judgedAny, null),
        },
        'v41full': {
          'combined': _triName(r41.combined as TriState),
          'h': pureAxis(r41.horizontal as AxisVerdict, nValid, judgedAny,
              r41.channelH as String),
          'v': pureAxis(r41.vertical as AxisVerdict, nValid, judgedAny,
              r41.channelV as String),
        },
      };
      items.add(rec);

      if (id == 'CR-05') {
        // ---- CR-05 deep dive ----
        // All valid-frame intervals (H axis; V identical per validSame).
        final segTable = <Map<String, dynamic>>[];
        for (int si = 0; si < segs.length; si++) {
          final seg = segs[si];
          segTable.add({
            'segIndex': si,
            'startS': frames[seg.first].tMs / 1000.0,
            'endS': frames[seg.last].tMs / 1000.0,
            'nFrames': seg.length,
            'judged': judged(seg),
          });
        }
        // v3 per-segment mirror vs live 'A ...' lines (H then V).
        final v3aLines = v3Lines
            .where((l) => l.startsWith('A cand='))
            .toList();
        final v3Segs = <Map<String, dynamic>>[];
        var v3FidelityMismatch = 0;
        var lineIdx = 0;
        for (final horizontal in [true, false]) {
          final fuse = horizontal ? fuseH : fuseV;
          final axisVerdict = horizontal
              ? r3.horizontal as AxisVerdict
              : r3.vertical as AxisVerdict;
          final sigma = axisVerdict.noiseSigmaU;
          for (final seg in _segmentsS4(fuse.validIdx, frames)) {
            if (!judged(seg)) continue;
            final s = _SegV3(frames, seg, fuse.pos, fuse.weight, sigma);
            final a = _v3aS4(s);
            final hasLine = lineIdx < v3aLines.length;
            final m = hasLine
                ? RegExp(
                        r'A cand=(\d+) beats=(\d+) cons=([\d.]+) verified=(\d+)/(-?\d+) suspectedA=(true|false)')
                    .firstMatch(v3aLines[lineIdx])
                : null;
            var ok = false;
            if (m != null) {
              ok = int.parse(m.group(1)!) == a.cand &&
                  int.parse(m.group(2)!) == a.beats &&
                  m.group(3)! == a.cons.toStringAsFixed(2) &&
                  int.parse(m.group(4)!) == a.verified &&
                  int.parse(m.group(5)!) == a.intervals &&
                  (m.group(6)! == 'true') == a.suspected;
            }
            if (!ok) v3FidelityMismatch++;
            v3Segs.add({
              'axis': horizontal ? 'H' : 'V',
              'startS': frames[seg.first].tMs / 1000.0,
              'endS': frames[seg.last].tMs / 1000.0,
              'nFrames': seg.length,
              'cand': a.cand,
              'beats': a.beats,
              'cons': a.cons,
              'verified': a.verified,
              'intervals': a.intervals,
              'suspectedA': a.suspected,
              'beatTimes': a.beatTimes,
              'intervalDiags': a.intervalDiags,
              'debugLine': hasLine ? v3aLines[lineIdx] : null,
              'mirrorMatchesDebug': ok,
              'candTimes': [
                for (final ci in s.cand)
                  {
                    't': s.t[ci],
                    'stepResp': s.stepResp[ci],
                    'stepShort': s.stepShort[ci],
                  }
              ],
            });
            lineIdx++;
          }
        }
        // v4.1d per-segment mirrors vs live 'A1_v41' / 'A2_v41' lines.
        final a1Lines = v41Lines
            .where((l) => l.startsWith('A1_v41'))
            .toList();
        final a2Lines = v41Lines
            .where((l) => l.startsWith('A2_v41'))
            .toList();
        final v41Segs = <Map<String, dynamic>>[];
        var v41FidelityMismatch = 0;
        var a1Idx = 0, a2Idx = 0;
        for (final horizontal in [true, false]) {
          final fuse = horizontal ? fuseH : fuseV;
          final axisVerdict = horizontal
              ? r41.horizontal as AxisVerdict
              : r41.vertical as AxisVerdict;
          final sigma = axisVerdict.noiseSigmaU;
          for (final seg in _segmentsS4(fuse.validIdx, frames)) {
            if (!judged(seg)) continue;
            final s = _Seg41(frames, seg, fuse.pos, fuse.weight, sigma);
            final a1 = _a1S4(s);
            final hasA1Line = a1Idx < a1Lines.length;
            final a1m = hasA1Line
                ? RegExp(
                        r'A1_v41 cand=(\d+) coh=(\d+) verBeats=(\d+) validInt=(\d+)/(\d+) suspectedA1=(true|false)')
                    .firstMatch(a1Lines[a1Idx])
                : null;
            var ok1 = false;
            if (a1m != null) {
              ok1 = int.parse(a1m.group(1)!) == a1.cand &&
                  int.parse(a1m.group(2)!) == a1.coh &&
                  int.parse(a1m.group(3)!) == a1.verBeats &&
                  int.parse(a1m.group(4)!) == a1.validInt &&
                  int.parse(a1m.group(5)!) == a1.totalInt &&
                  (a1m.group(6)! == 'true') == a1.suspected;
            }
            if (!ok1) v41FidelityMismatch++;
            a1Idx++;
            Map<String, dynamic>? a2rec;
            var ok2 = true;
            if (s.cand.isNotEmpty) {
              final a2 = _a2S4(s)!;
              final hasA2Line = a2Idx < a2Lines.length;
              final a2m = hasA2Line
                  ? RegExp(
                          r'A2_v41 aDom=([\d.]+) domN=(\d+) crispN=(\d+) keptN=(\d+) coh=(\d+) verBeats=(\d+) validInt=(\d+)/(\d+) suspectedA2=(true|false)')
                      .firstMatch(a2Lines[a2Idx])
                  : null;
              if (a2m != null) {
                ok2 = (double.parse(a2m.group(1)!) - a2.aDom).abs() < 5e-5 &&
                    int.parse(a2m.group(2)!) == a2.domN &&
                    int.parse(a2m.group(3)!) == a2.crispN &&
                    int.parse(a2m.group(4)!) == a2.keptN &&
                    int.parse(a2m.group(5)!) == a2.coh &&
                    int.parse(a2m.group(6)!) == a2.verBeats &&
                    int.parse(a2m.group(7)!) == a2.validInt &&
                    int.parse(a2m.group(8)!) == a2.totalInt &&
                    (a2m.group(9)! == 'true') == a2.suspected;
              } else {
                ok2 = false;
              }
              if (!ok2) v41FidelityMismatch++;
              a2Idx++;
              a2rec = {
                'aDom': a2.aDom,
                'domN': a2.domN,
                'crispN': a2.crispN,
                'keptN': a2.keptN,
                'coh': a2.coh,
                'verBeats': a2.verBeats,
                'validInt': a2.validInt,
                'totalInt': a2.totalInt,
                'suspected': a2.suspected,
                'beatTimes': a2.beatTimes,
                'pairs': a2.pairs,
                'keptCands': a2.keptCands,
                'debugLine': hasA2Line ? a2Lines[a2Idx - 1] : null,
                'mirrorMatchesDebug': ok2,
              };
            }
            v41Segs.add({
              'axis': horizontal ? 'H' : 'V',
              'startS': frames[seg.first].tMs / 1000.0,
              'endS': frames[seg.last].tMs / 1000.0,
              'nFrames': seg.length,
              'sigma': sigma,
              'a1': {
                'cand': a1.cand,
                'coh': a1.coh,
                'verBeats': a1.verBeats,
                'validInt': a1.validInt,
                'totalInt': a1.totalInt,
                'suspected': a1.suspected,
                'beatTimes': a1.beatTimes,
                'intervals': a1.intervals,
                'debugLine': hasA1Line ? a1Lines[a1Idx - 1] : null,
                'mirrorMatchesDebug': ok1,
                'candTimes': [
                  for (final ci in s.cand)
                    {
                      't': s.t[ci],
                      'stepJump': s.stepJump[ci],
                      'stepShort': s.stepShort[ci],
                    }
                ],
              },
              'a2': a2rec,
            });
          }
        }
        cr05 = {
          'id': 'CR-05',
          'segments': segTable,
          'v3Segments': v3Segs,
          'v3FidelityMismatch': v3FidelityMismatch,
          'v3DebugALines': v3aLines.length,
          'v41Segments': v41Segs,
          'v41FidelityMismatch': v41FidelityMismatch,
          'v41DebugA1Lines': a1Lines.length,
          'v41DebugA2Lines': a2Lines.length,
        };
        rec['cr05DeepDive'] = cr05;
      }
    }
    final doc = {
      'leg': 'step4_clinical_dissection',
      'n': items.length,
      'fidelity': {
        'validFracMirrorMismatches': validFracMismatch,
      },
      'cr05': cr05,
      'items': items,
    };
    _writeStep4('step4_clinical_dissection', doc);
    // ignore: avoid_print
    print('STEP4_CLINICAL n=${items.length} '
        'validFracMismatch=$validFracMismatch');
    expect(validFracMismatch, 0,
        reason: 'fusion mirror validFrac must match the detector');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('step4_okn_alignment', () {
    // Task 1: stimulus truth (frozen, on-disk) vs detector direction.
    // Stimulus truth per take: (stripes direction, expected anatomical
    // fast phase). Old takes: OKN一致性门修订验证报告_2026-11-26.md:47
    // (1795597736118 stripes RIGHT 240 -> fast LEFT;
    // 1795598036775 stripes LEFT 240 -> fast RIGHT). Corpus 8:
    // OKN语料库录制单_2026-11-26.md (frozen order) + 对账结果_2026-11-26.md
    // (frame counts + start times match the stamps exactly).
    // Stimulus files themselves were verified by pixel measurement in
    // this step (right: +240 px/s, left: -240 px/s, slow: +/-120 px/s).
    // Detector dir is IMAGE-frame; the anatomical reading applies the
    // settled build28 mirror flip (anatomicalFastPhaseDirection).
    const truth = {
      '1795597736118': ('right', 'left'),
      '1795598036775': ('left', 'right'),
      '1795693446892': ('right', 'left'),
      '1795693637469': ('left', 'right'),
      '1795694105582': ('right', 'left'),
      '1795694465986': ('left', 'right'),
      '1795695071496': ('right', 'left'),
      '1795695339969': ('left', 'right'),
      '1795695550088': ('right', 'left'),
      '1795696131240': ('left', 'right'),
    };
    final items = <Map<String, dynamic>>[];
    var a1FidelityMismatch = 0;
    var a2FidelityMismatch = 0;
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    for (final s in _oknStamps) {
      final frames = _loadWaveSeries('$oknDir/$s.wave.json')
        ..sort((a, b) => a.tMs.compareTo(b.tMs));
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final v41Lines = <String>[];
      final savedV41 = irisV41Debug;
      irisV41Debug = (line) => v41Lines.add(line);
      late dynamic r41;
      try {
        r41 = analyzeIrisSeriesV41(frames, V41Config.full);
      } finally {
        irisV41Debug = savedV41;
      }
      final a1Lines =
          v41Lines.where((l) => l.startsWith('A1_v41')).toList();
      final a2Lines =
          v41Lines.where((l) => l.startsWith('A2_v41')).toList();
      final axes = <Map<String, dynamic>>[];
      for (final horizontal in [true, false]) {
        final fuse = _fuseS4(frames, horizontal);
        final axisVerdict = horizontal
            ? r41.horizontal as AxisVerdict
            : r41.vertical as AxisVerdict;
        final sigma = axisVerdict.noiseSigmaU;
        final segs = _segmentsS4(fuse.validIdx, frames);
        final judgedSegs = segs.where((seg) {
          if (seg.length < 10) return false;
          final dur =
              (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
          return dur >= 2.0;
        }).toList();
        // OKN takes are single-segment; the mirror covers every judged
        // segment and the fidelity check uses the matching debug line
        // (H lines first, then V lines).
        final segRecs = <Map<String, dynamic>>[];
        for (final seg in judgedSegs) {
          final seg41 = _Seg41(frames, seg, fuse.pos, fuse.weight, sigma);
          final a1 = _a1S4(seg41);
          final a2 = _a2S4(seg41);
          segRecs.add({
            'startS': frames[seg.first].tMs / 1000.0,
            'endS': frames[seg.last].tMs / 1000.0,
            'nFrames': seg.length,
            'a1': {
              'cand': a1.cand,
              'coh': a1.coh,
              'verBeats': a1.verBeats,
              'validInt': a1.validInt,
              'totalInt': a1.totalInt,
              'suspected': a1.suspected,
              'beatTimes': a1.beatTimes,
              'intervals': a1.intervals,
              'candTimes': [
                for (final ci in seg41.cand)
                  {
                    't': seg41.t[ci],
                    'stepJump': seg41.stepJump[ci],
                    'stepShort': seg41.stepShort[ci],
                  }
              ],
            },
            'a2': a2 == null
                ? null
                : {
                    'aDom': a2.aDom,
                    'domN': a2.domN,
                    'crispN': a2.crispN,
                    'keptN': a2.keptN,
                    'coh': a2.coh,
                    'verBeats': a2.verBeats,
                    'validInt': a2.validInt,
                    'totalInt': a2.totalInt,
                    'suspected': a2.suspected,
                    'beatTimes': a2.beatTimes,
                    'pairs': a2.pairs,
                    'keptCands': a2.keptCands,
                  },
          });
        }
        axes.add({
          'axis': horizontal ? 'H' : 'V',
          'sigma': sigma,
          'validFrac': axisVerdict.validFraction,
          'nSegments': segs.length,
          'nJudgedSegments': judgedSegs.length,
          'segments': segRecs,
        });
        // Fidelity vs the live debug lines for this axis.
        final axisIdx = horizontal ? 0 : 1;
        if (a1Lines.length > axisIdx && segRecs.isNotEmpty) {
          final m = RegExp(
                  r'A1_v41 cand=(\d+) coh=(\d+) verBeats=(\d+) validInt=(\d+)/(\d+) suspectedA1=(true|false)')
              .firstMatch(a1Lines[axisIdx]);
          final a1 = (segRecs.first['a1'] as Map<String, dynamic>);
          final ok = m != null &&
              int.parse(m.group(1)!) == a1['cand'] &&
              int.parse(m.group(2)!) == a1['coh'] &&
              int.parse(m.group(3)!) == a1['verBeats'] &&
              int.parse(m.group(4)!) == a1['validInt'] &&
              int.parse(m.group(5)!) == a1['totalInt'] &&
              (m.group(6)! == 'true') == a1['suspected'];
          if (!ok) a1FidelityMismatch++;
        }
        if (a2Lines.length > axisIdx && segRecs.isNotEmpty) {
          final a2rec = segRecs.first['a2'] as Map<String, dynamic>?;
          if (a2rec != null) {
            final m = RegExp(
                    r'A2_v41 aDom=([\d.]+) domN=(\d+) crispN=(\d+) keptN=(\d+) coh=(\d+) verBeats=(\d+) validInt=(\d+)/(\d+) suspectedA2=(true|false)')
                .firstMatch(a2Lines[axisIdx]);
            final ok = m != null &&
                (double.parse(m.group(1)!) - (a2rec['aDom'] as double))
                        .abs() <
                    5e-5 &&
                int.parse(m.group(2)!) == a2rec['domN'] &&
                int.parse(m.group(3)!) == a2rec['crispN'] &&
                int.parse(m.group(4)!) == a2rec['keptN'] &&
                int.parse(m.group(5)!) == a2rec['coh'] &&
                int.parse(m.group(6)!) == a2rec['verBeats'] &&
                int.parse(m.group(7)!) == a2rec['validInt'] &&
                int.parse(m.group(8)!) == a2rec['totalInt'] &&
                (m.group(9)! == 'true') == a2rec['suspected'];
            if (!ok) a2FidelityMismatch++;
          }
        }
      }
      // Per-10 s windows (H axis): validity + candidate density, to
      // locate the 1496 gap and the 7469/0088 failure windows.
      final fuseH = _fuseS4(frames, true);
      final validSet = fuseH.validIdx.toSet();
      final hSegs = (axes.first['segments'] as List).cast<Map<String, dynamic>>();
      final hA1 = hSegs.isEmpty
          ? null
          : hSegs.first['a1'] as Map<String, dynamic>;
      final hA2 = hSegs.isEmpty
          ? null
          : hSegs.first['a2'] as Map<String, dynamic>?;
      final durationS = frames.isEmpty ? 0.0 : frames.last.tMs / 1000.0;
      final nWindows = (durationS / 10).ceil();
      final windows = <Map<String, dynamic>>[];
      for (int wi = 0; wi < nWindows; wi++) {
        final w0 = wi * 10.0, w1 = (wi + 1) * 10.0;
        var nF = 0, nV = 0;
        for (int i = 0; i < frames.length; i++) {
          final t = frames[i].tMs / 1000.0;
          if (t >= w0 && t < w1) {
            nF++;
            if (validSet.contains(i)) nV++;
          }
        }
        List<double> inWindow(List<dynamic> times) => [
              for (final t in times)
                if ((t as double) >= w0 && (t as double) < w1) t as double
            ];
        final a1Times = hA1 == null
            ? <double>[]
            : [
                for (final c in (hA1['candTimes'] as List))
                  (c as Map<String, dynamic>)['t'] as double
              ];
        final a2keptTimes = hA2 == null
            ? <double>[]
            : [
                for (final c in (hA2['keptCands'] as List))
                  (c as Map<String, dynamic>)['t'] as double
              ];
        final a2verTimes = hA2 == null
            ? <double>[]
            : (hA2['beatTimes'] as List).cast<double>();
        windows.add({
          'window': [w0, w1],
          'nFrames': nF,
          'nValid': nV,
          'validFrac': nF == 0 ? 0.0 : nV / nF,
          'a1Cand': inWindow(a1Times).length,
          'a1CandTimes': inWindow(a1Times),
          'a2Kept': inWindow(a2keptTimes).length,
          'a2KeptTimes': inWindow(a2keptTimes),
          'a2Verified': inWindow(a2verTimes).length,
          'a2VerifiedTimes': inWindow(a2verTimes),
        });
      }
      final detDirImage = (r41.horizontal as AxisVerdict).fastPhaseDirection;
      final anatDir = detDirImage == null
          ? null
          : anatomicalFastPhaseDirection(detDirImage, horizontal: true);
      final expected = truth[s]!.$2;
      final verdict = detDirImage == null
          ? 'notDetected'
          : (anatDir == expected ? 'consistent' : 'INCONSISTENT');
      items.add({
        'id': s,
        'nFrames': frames.length,
        'durationS': durationS,
        'stimulus': {
          'stripesDir': truth[s]!.$1,
          'speedPxS': s == '1795597736118' || s == '1795598036775'
              ? 240
              : (s == '1795693446892' ||
                      s == '1795693637469' ||
                      s == '1795694105582' ||
                      s == '1795694465986'
                  ? 120
                  : 240),
          'expectedFastPhaseAnatomical': expected,
        },
        'v3': {
          'combined': _triName(r3.combined as TriState),
          'h': _axisMap(r3.horizontal as AxisVerdict),
          'v': _axisMap(r3.vertical as AxisVerdict),
        },
        'v4': {
          'combined': _triName(r4.combined as TriState),
          'h': _axisMap(r4.horizontal as AxisVerdict),
          'v': _axisMap(r4.vertical as AxisVerdict),
        },
        'v41full': {
          'combined': _triName(r41.combined as TriState),
          'h': _axisMap(r41.horizontal as AxisVerdict),
          'v': _axisMap(r41.vertical as AxisVerdict),
          'chH': r41.channelH as String,
          'chV': r41.channelV as String,
        },
        'detDirImageH': detDirImage,
        'anatDirH': anatDir,
        'directionVerdict': verdict,
        'axes': axes,
        'windows10s': windows,
      });
      // ignore: avoid_print
      print('STEP4_OKN $s ${verdict} detImage=$detDirImage anat=$anatDir '
          'expected=$expected');
    }
    final doc = {
      'leg': 'step4_okn_alignment',
      'n': items.length,
      'fidelity': {
        'a1MirrorMismatches': a1FidelityMismatch,
        'a2MirrorMismatches': a2FidelityMismatch,
      },
      'directionVerdicts': {
        for (final it in items) it['id'] as String: it['directionVerdict'],
      },
      'items': items,
    };
    _writeStep4('step4_okn_alignment', doc);
    // ignore: avoid_print
    print('STEP4_OKN done a1Mismatch=$a1FidelityMismatch '
        'a2Mismatch=$a2FidelityMismatch');
    expect(a1FidelityMismatch, 0,
        reason: 'A1 mirror must match the live debug lines on OKN');
    expect(a2FidelityMismatch, 0,
        reason: 'A2 mirror must match the live debug lines on OKN');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
