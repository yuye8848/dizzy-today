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

// Step 5: clinical frontend lock-loss attribution + CR-03 full-valid
// sample waveform dissection (read-only diagnosis).
// FM3 v4 iteration, branch feat/v4-iteration. Manuscript work is PAUSED;
// this file touches no manuscript, no detector lib, no frozen archive.
// It is a DIAGNOSTIC test in the Steps 2.5/2.6/2.6b/4 tradition: it mirrors
// (reproduces, never patches) detector logic and the analyzeCapture gate,
// and every mirrored number is checked against the real detector's own
// debug lines / verdicts before it is used (fidelity gates, reported
// per test; a failed fidelity gate fails the test).
//
// Tasks (see v4_iteration/backtest_2026-12-01/
//   step5_clinical_frontend_dissection_2026-12-03.md):
//  1. Per-frame frontend attribution for all 17 clinical items:
//     confidence==0 vs 0<conf<0.5 vs conf>=0.5-but-no-displacement vs
//     duplicate-dropped vs both/single-eye valid; threshold-relaxation
//     recovery simulation; extractor .extract.json cross-check.
//  2. Waveform + detector dissection of CR-03 (main), RN02, RN03, CR-05
//     with OKN 6118/1496/9969 and Polanco POL_S1/S2 as controls:
//     per-eye conjugate correlation, DFT/ACF spectra, v3 mirror, and
//     the v4.1d all-three-channel funnel (A1 + A2 + B mirrors, with a
//     full B tryRange mirror and whole-axis routing fidelity).
//  3. Per-target recoverability evidence roll-up (13 targets).
// Outputs: JSONs under env V4_STEP5_OUT_DIR (default step5_out).
//
// Data root: env FM3_DATA_ROOT (default /root/fm3 if present, else the
// parent of the current package dir). Clinical paths (same as Step 4):
//   clinical_run/out/frames/<CR>.frames.json (+ .extract.json, .csv)
//   realnys_out_20261130/frames/<MORAN>.frames.json (+ .extract.json)
//   v4_backtest/inputs/okn/corpus8_2026-11-26/<stamp>.wave.json
//   polanco_out_20261130/frames/POL_S1|S2.frames.json (candidates as Step 4)

String get _outDir5 {
  final env = Platform.environment['V4_STEP5_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'step5_out';
}

void _writeStep5(String name, Map<String, dynamic> doc) {
  Directory(_outDir5).createSync(recursive: true);
  final f = File('$_outDir5/$name.json');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

double _meanS5(List<double> xs) =>
    xs.isEmpty ? 0 : xs.reduce((a, b) => a + b) / xs.length;

double _stdS5(List<double> xs) {
  if (xs.length < 2) return 0;
  final m = _meanS5(xs);
  return math.sqrt(
      xs.fold(0.0, (s, v) => s + (v - m) * (v - m)) / (xs.length - 1));
}

double _pearsonS5(List<double> xs, List<double> ys) {
  if (xs.length < 3 || xs.length != ys.length) return double.nan;
  final mx = _meanS5(xs), my = _meanS5(ys);
  var num = 0.0, dx = 0.0, dy = 0.0;
  for (int i = 0; i < xs.length; i++) {
    num += (xs[i] - mx) * (ys[i] - my);
    dx += (xs[i] - mx) * (xs[i] - mx);
    dy += (ys[i] - my) * (ys[i] - my);
  }
  if (dx <= 0 || dy <= 0) return double.nan;
  return num / math.sqrt(dx * dy);
}

/// Rolling-median detrend (+-1.25 s window, same window as the detector's
/// _analyzeAxis detrend), over a segment's time base.
List<double?> _detrendS5(
    List<double> t, List<double?> raw, double halfWinSec) {
  final out = List<double?>.filled(t.length, null);
  for (int i = 0; i < t.length; i++) {
    if (raw[i] == null) continue;
    final win = <double>[];
    for (int j = 0; j < t.length; j++) {
      if (raw[j] == null) continue;
      if ((t[j] - t[i]).abs() <= halfWinSec) win.add(raw[j]!);
      if (t[j] - t[i] > halfWinSec) break;
    }
    if (win.isEmpty) continue;
    out[i] = raw[i]! - _medianS4(win);
  }
  return out;
}

// ---------- Task 1: per-frame frontend attribution ----------

/// Fusion-order partition of one clinical frame series. Categories are
/// mutually exclusive and follow the detector's consumption order
/// (lib/iris_waveform_v4_1.dart _analyzeAxisV41 fusion block):
///   conf<0.5  -> dropped (split conf==0 vs 0<conf<0.5);
///   conf>=0.5 but bit-identical to the previous series frame -> dropped
///     as a duplicate (fusion dedup is vs the previous SERIES frame);
///   conf>=0.5, not a duplicate, but neither eye displacement computable
///     -> dropped (sub-causes: both iris null / canthus null / degenerate
///     eye width);
///   otherwise valid: both eyes (agree |l-r|<=0.25 vs diverge) or
///     single-eye left-only / right-only.
/// Recovery simulation: for thresholds T in {0.1, 0.2, 0.3}, the frames
/// that would become usable if the confidence line were lowered to T
/// alone (conf>=T AND >=1 eye displacement AND not a duplicate), under
/// BOTH dedup rules (fusion rule: vs previous series frame; validFps
/// rule: vs previous counted frame).
Map<String, dynamic> _attribS5(List<FrameLandmarks> frames) {
  final n = frames.length;
  var c0 = 0, cMid = 0, cHi = 0;
  final midConfs = <double>[];
  var dupFusion = 0, noDisp = 0, both = 0, lOnly = 0, rOnly = 0;
  var bothAgree = 0, bothDiverge = 0;
  var noDispIris = 0, noDispCanthus = 0, noDispWidth = 0;
  // Longest run of consecutive conf==0 frames, and of valid frames.
  var run0Len = 0, run0Start = -1, run0End = -1;
  var cur0Len = 0, cur0Start = -1;
  var runVLen = 0, runVStart = -1, runVEnd = -1;
  var curVLen = 0, curVStart = -1;
  var nRuns0 = 0, nRunsV = 0;
  var maxGapValidMs = 0, prevValidMs = -1;
  var dupPairsAll = 0;
  final seenGeom = <String>{};
  bool isValidFrame(FrameLandmarks f, int i) {
    if (f.confidence < 0.5) return false;
    if (i > 0 && framesIdentical(f, frames[i - 1])) return false;
    final l = _eyeDispS4(f.irisL, f.canthusLi, f.canthusLo, true);
    final r = _eyeDispS4(f.irisR, f.canthusRi, f.canthusRo, true);
    return l != null || r != null;
  }

  for (int i = 0; i < n; i++) {
    final f = frames[i];
    final key = [
      f.irisL, f.irisR, f.canthusLi, f.canthusLo, f.canthusRi, f.canthusRo
    ].map((p) => p == null ? 'null' : '${p.x},${p.y}').join('|');
    seenGeom.add(key);
    if (i > 0 && framesIdentical(f, frames[i - 1])) dupPairsAll++;
    final c = f.confidence;
    if (c == 0) {
      c0++;
    } else if (c < 0.5) {
      cMid++;
      midConfs.add(c);
    } else {
      cHi++;
    }
    // Runs of conf==0.
    if (c == 0) {
      if (cur0Len == 0) {
        cur0Start = i;
        nRuns0++;
      }
      cur0Len++;
      if (cur0Len > run0Len) {
        run0Len = cur0Len;
        run0Start = cur0Start;
        run0End = i;
      }
    } else {
      cur0Len = 0;
    }
    final valid = isValidFrame(f, i);
    if (valid) {
      if (curVLen == 0) {
        curVStart = i;
        nRunsV++;
      }
      curVLen++;
      if (curVLen > runVLen) {
        runVLen = curVLen;
        runVStart = curVStart;
        runVEnd = i;
      }
      if (prevValidMs >= 0 && f.tMs - prevValidMs > maxGapValidMs) {
        maxGapValidMs = f.tMs - prevValidMs;
      }
      prevValidMs = f.tMs;
    } else {
      curVLen = 0;
    }
    if (c < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) {
      dupFusion++;
      continue;
    }
    final l = _eyeDispS4(f.irisL, f.canthusLi, f.canthusLo, true);
    final r = _eyeDispS4(f.irisR, f.canthusRi, f.canthusRo, true);
    if (l == null && r == null) {
      noDisp++;
      if (f.irisL == null && f.irisR == null) {
        noDispIris++;
      } else if (f.canthusLi == null ||
          f.canthusLo == null ||
          f.canthusRi == null ||
          f.canthusRo == null) {
        noDispCanthus++;
      } else {
        noDispWidth++;
      }
      continue;
    }
    if (l != null && r != null) {
      both++;
      if ((l - r).abs() <= 0.25) {
        bothAgree++;
      } else {
        bothDiverge++;
      }
    } else if (l != null) {
      lOnly++;
    } else {
      rOnly++;
    }
  }

  Map<String, dynamic> recoveryAt(double thresh) {
    var fus = 0, cnt = 0;
    FrameLandmarks? prevCounted;
    for (int i = 0; i < n; i++) {
      final f = frames[i];
      if (f.confidence < thresh) continue;
      final l = _eyeDispS4(f.irisL, f.canthusLi, f.canthusLo, true);
      final r = _eyeDispS4(f.irisR, f.canthusRi, f.canthusRo, true);
      if (l == null && r == null) continue;
      if (!(i > 0 && framesIdentical(f, frames[i - 1]))) fus++;
      if (prevCounted != null && framesIdentical(f, prevCounted)) continue;
      prevCounted = f;
      cnt++;
    }
    return {
      'threshold': thresh,
      'fusionValid': fus,
      'countedValidFpsRule': cnt,
      'validFracCounted': n == 0 ? 0.0 : cnt / n,
    };
  }

  final counted05 = _countedS4(frames);
  return {
    'nFrames': n,
    'confEq0': c0,
    'confMid0to05': cMid,
    'confGe05': cHi,
    'confMidQuantiles': cMid == 0
        ? null
        : {
            'p50': _percentileS4(midConfs, 0.50),
            'p90': _percentileS4(midConfs, 0.90),
            'max': midConfs.reduce(math.max),
            'min': midConfs.reduce(math.min),
          },
    'distinctGeometries': seenGeom.length,
    'dupPairsAll': dupPairsAll,
    'dupVsPrevSeriesFrame': dupFusion,
    'noDispGe05': noDisp,
    'noDispIrisNull': noDispIris,
    'noDispCanthusNull': noDispCanthus,
    'noDispDegenerateWidth': noDispWidth,
    'bothEyes': both,
    'bothEyesAgree': bothAgree,
    'bothEyesDiverge': bothDiverge,
    'leftOnly': lOnly,
    'rightOnly': rOnly,
    'fusionValid': both + lOnly + rOnly,
    'countedValidFpsRule': counted05.count,
    'conf0Runs': nRuns0,
    'longestConf0Run': run0Len == 0
        ? null
        : {
            'frames': run0Len,
            'startS': frames[run0Start].tMs / 1000.0,
            'endS': frames[run0End].tMs / 1000.0,
            'seconds': (frames[run0End].tMs - frames[run0Start].tMs) / 1000.0,
          },
    'validRuns': nRunsV,
    'longestValidRun': runVLen == 0
        ? null
        : {
            'frames': runVLen,
            'startS': frames[runVStart].tMs / 1000.0,
            'endS': frames[runVEnd].tMs / 1000.0,
          },
    'maxGapBetweenValidMs': maxGapValidMs,
    'recovery': [recoveryAt(0.1), recoveryAt(0.2), recoveryAt(0.3)],
  };
}

/// On-disk extractor metadata for one clinical item (read-only): the
/// .extract.json sidecar written by the MediaPipe extraction harness,
/// plus the harness results.json entry (dup_pairs + offline/live gate
/// outcome). Returns null fields for anything absent on disk.
Map<String, dynamic> _extractMetaS5(String id, String group) {
  final base = group == 'moran'
      ? '$_dataRoot/realnys_out_20261130'
      : '$_dataRoot/clinical_run/out';
  final extPath = '$base/frames/$id.extract.json';
  Map<String, dynamic>? ext;
  if (File(extPath).existsSync()) {
    ext = jsonDecode(File(extPath).readAsStringSync()) as Map<String, dynamic>;
  }
  Map<String, dynamic>? resEntry;
  final resPath = '$base/results.json';
  if (File(resPath).existsSync()) {
    final all = jsonDecode(File(resPath).readAsStringSync())
        as Map<String, dynamic>;
    final e = all[id];
    if (e is Map<String, dynamic>) resEntry = e;
  }
  final csvPath = '$base/frames/$id.csv';
  Map<String, dynamic>? csvInfo;
  if (File(csvPath).existsSync()) {
    final lines = File(csvPath).readAsStringSync().split('\n');
    final rows = lines.where((l) => l.trim().isNotEmpty).toList();
    csvInfo = {
      'path': csvPath,
      'header': rows.isEmpty ? null : rows.first,
      'nRowsExclHeader': rows.length <= 1 ? 0 : rows.length - 1,
    };
  }
  return {
    'extractJsonPath': extPath,
    'extractJsonPresent': ext != null,
    'srcWidth': ext?['src_width'],
    'srcHeight': ext?['src_height'],
    'srcFps': ext?['src_fps'],
    'durationMs': ext?['duration_ms'],
    'durationSource': ext?['duration_source'],
    'sampled': ext?['sampled'],
    'found': ext?['found'],
    'foundRate': ext?['found_rate'],
    'model': ext?['model'],
    'mediapipeVersion': ext?['mediapipe_version'],
    'videoPathOnDisk': null,
    'resultsJsonEntry': resEntry == null
        ? null
        : {
            'dupPairs': resEntry['dup_pairs'],
            'offline': resEntry['offline'],
          },
    'csv': csvInfo,
  };
}

// ---------- Task 2: per-eye / spectral dissection ----------

/// Per-eye displacement series over one judged segment, detrended with
/// the detector's +-1.25 s rolling median, plus the fused detrended
/// series (from the segment mirror). Pearson r between the detrended
/// left- and right-eye series distinguishes true bilateral conjugate
/// eye movement (r near +1, similar amplitude) from single-eye or
/// frontend-jitter artefacts (r near 0, or one eye flat).
Map<String, dynamic> _eyeStatsS5(
    List<FrameLandmarks> frames, List<int> seg, _Seg41 s, bool horizontal) {
  final t = s.t;
  final lRaw = <double?>[], rRaw = <double?>[];
  for (final i in seg) {
    final f = frames[i];
    lRaw.add(_eyeDispS4(f.irisL, f.canthusLi, f.canthusLo, horizontal));
    rRaw.add(_eyeDispS4(f.irisR, f.canthusRi, f.canthusRo, horizontal));
  }
  final lDet = _detrendS5(t, lRaw, 1.25);
  final rDet = _detrendS5(t, rRaw, 1.25);
  final bothIdx = [
    for (int i = 0; i < t.length; i++)
      if (lDet[i] != null && rDet[i] != null) i
  ];
  final lVals = [for (final i in bothIdx) lDet[i]!];
  final rVals = [for (final i in bothIdx) rDet[i]!];
  final dVals = s.d;
  final sorted = List<double>.from(dVals)..sort();
  double pct(List<double> xs, double q) => _percentileS4(xs, q);
  final gaps = [
    for (int i = 1; i < t.length; i++) (t[i] - t[i - 1]) * 1000
  ];
  gaps.sort();
  return {
    'nSeg': seg.length,
    'nLeftUsable': lRaw.where((v) => v != null).length,
    'nRightUsable': rRaw.where((v) => v != null).length,
    'nBothDetrended': bothIdx.length,
    'pearsonLR': _pearsonS5(lVals, rVals),
    'stdLeftDetrended': _stdS5(lVals),
    'stdRightDetrended': _stdS5(rVals),
    'stdFusedDetrended': _stdS5(dVals),
    'fusedDetrendedP5': pct(sorted, 0.05),
    'fusedDetrendedP95': pct(sorted, 0.95),
    'fusedDetrendedP2P': sorted.isEmpty ? 0.0 : sorted.last - sorted.first,
    'fusedDetrendedMaxAbs': dVals.isEmpty
        ? 0.0
        : dVals.map((v) => v.abs()).reduce(math.max),
    'medianGapMs': gaps.isEmpty ? 0.0 : gaps[gaps.length ~/ 2],
    'gap50msShare': gaps.isEmpty
        ? 0.0
        : gaps.where((g) => (g - 50).abs() < 1).length / gaps.length,
  };
}

/// Naive DFT power spectrum of a detrended segment series, assuming a
/// uniform time base at dt = median gap (stated per call; the gap
/// distribution is reported alongside so non-uniformity is visible).
/// Dominant frequency searched in 0.2-8 Hz; band powers as shares of
/// total non-DC power; ACF peak in the 0.15-1.0 s lag window (B-style).
Map<String, dynamic> _dftS5(List<double> d, double dt) {
  final n = d.length;
  if (n < 20 || dt <= 0) {
    return {'insufficient': true, 'n': n, 'dt': dt};
  }
  final mean = _meanS5(d);
  final x = [for (final v in d) v - mean];
  final powers = <double>[];
  for (int k = 0; k <= n ~/ 2; k++) {
    var re = 0.0, im = 0.0;
    for (int i = 0; i < n; i++) {
      final ang = -2 * math.pi * k * i / n;
      re += x[i] * math.cos(ang);
      im += x[i] * math.sin(ang);
    }
    powers.add(re * re + im * im);
  }
  final total = powers.skip(1).fold(0.0, (a, b) => a + b);
  final df = 1.0 / (n * dt);
  var domK = -1, domP = 0.0;
  double band(double f0, double f1) {
    var s = 0.0;
    for (int k = 1; k < powers.length; k++) {
      final f = k * df;
      if (f >= f0 && f < f1) s += powers[k];
    }
    return total > 0 ? s / total : 0.0;
  }

  for (int k = 1; k < powers.length; k++) {
    final f = k * df;
    if (f >= 0.2 && f <= 8.0 && powers[k] > domP) {
      domP = powers[k];
      domK = k;
    }
  }
  // ACF peak in 0.15-1.0 s.
  final varSum = x.fold(0.0, (s, v) => s + v * v);
  double acf(int lag) {
    var s = 0.0;
    for (int i = 0; i + lag < n; i++) {
      s += x[i] * x[i + lag];
    }
    return varSum > 0 ? s / varSum : 0.0;
  }

  final lagLo = (0.15 / dt).round(), lagHi = (1.0 / dt).round();
  var acfPeakR = -2.0, acfPeakLag = -1;
  for (int lag = lagLo; lag <= lagHi && lag < n; lag++) {
    final r = acf(lag);
    if (r > acfPeakR) {
      acfPeakR = r;
      acfPeakLag = lag;
    }
  }
  return {
    'n': n,
    'dt': dt,
    'freqResolutionHz': df,
    'nyquistHz': 1.0 / (2 * dt),
    'totalPowerNonDc': total,
    'domFreqHz': domK < 0 ? null : domK * df,
    'domPowerShare': total > 0 ? domP / total : 0.0,
    'bandPendular02to08': band(0.2, 0.8),
    'bandNystagmus08to4': band(0.8, 4.0),
    'bandHigh4to8': band(4.0, 8.0),
    'acfPeakLag': acfPeakLag,
    'acfPeakR': acfPeakR,
    'acfPeakFreqHz':
        acfPeakLag > 0 ? 1.0 / (acfPeakLag * dt) : null,
  };
}

// ---------- Task 2: Channel B mirror (transcribed from
// lib/iris_waveform_v4_1.dart _judgeSegmentV41 tryRange/evalFold/
// fold/foldScore/foldAt, b1b2 path only, V41Config.full) ----------
// Returns the full funnel record for one judged segment. Fidelity:
// the reconstructed live B_v41 debug lines must equal the real
// detector's lines in order (checked per axis), and the routed
// segment verdict must reproduce the real detector's axis-level
// (tri, beats, beatsHigh, channel, dir) through _routeSegS5 +
// _axisRouteS5 (full and skipA).

Map<String, dynamic> _bMirrorS5(_Seg41 s, int looseSameSign) {
  final m = s.m;
  final t = s.t, d = s.d, w = s.w;
  final sigma = s.sigma;
  final durSec = t.last - t.first;
  final attempts = <Map<String, dynamic>>[];
  Map<String, dynamic>? bResult;
  var stage = 'notRun';
  if (durSec < 6) {
    return {
      'durSec': durSec,
      'stage': 'durTooShort',
      'suspected': false,
      'beats': 0,
      'beatsHigh': looseSameSign,
      'attempts': attempts,
    };
  }
  final gaps = [for (int i = 1; i < m; i++) t[i] - t[i - 1]]..sort();
  final dt = gaps[gaps.length ~/ 2];
  final lagMin = math.max(2, (0.15 / dt).ceil());
  final classicHi = math.min(m ~/ 3, (1.0 / dt).floor());
  final extHi = math.min(m ~/ 3, (2.0 / dt).floor());

  Map<String, dynamic>? tryRange(
      List<double> series, List<double> wt, int lo, int hi) {
    final att = <String, dynamic>{
      'range': [lo, hi],
      'stage': 'pending',
      'peakLine': null,
      'fallbackLine': null,
      'peaks': <Map<String, dynamic>>[],
    };
    attempts.add(att);
    if (hi <= lo + 2) {
      att['stage'] = 'rangeTooNarrow';
      return null;
    }
    final mean = series.reduce((a, b) => a + b) / m;
    final dd = [for (final v in series) v - mean];
    final varSum = dd.fold(0.0, (s, v) => s + v * v);
    if (varSum < 1e-12) {
      att['stage'] = 'flatSeries';
      return null;
    }
    double acf(int lag) {
      double sum = 0;
      for (int i = 0; i + lag < m; i++) {
        sum += dd[i] * dd[i + lag];
      }
      return sum / varSum;
    }

    double r2xWindow(int lag) {
      final tol = math.max(1, (0.10 * lag).round());
      final wLo = math.max(1, 2 * lag - tol);
      final wHi = math.min(m - 1, 2 * lag + tol);
      var r = double.negativeInfinity;
      for (int l = wLo; l <= wHi; l++) {
        if (acf(l) > r) r = acf(l);
      }
      return r;
    }

    // B1 peak search.
    final acfArr = <double>[for (int lag = 0; lag <= hi + 1; lag++) acf(lag)];
    double a(int lag) => lag < acfArr.length ? acfArr[lag] : acf(lag);
    double promAt(int k, double r) {
      var minLeft = double.infinity;
      for (int j = 1; j < k; j++) {
        if (a(j) < minLeft) minLeft = a(j);
      }
      return r - minLeft;
    }

    final peaks = <({int lag, double r, double prom})>[];
    for (int k = lo; k <= hi; k++) {
      final r = a(k);
      if (r < 0.15) continue;
      if (!(r > a(k - 1) && r >= a(k + 1))) continue;
      final prom = promAt(k, r);
      if (prom < 0.10) continue;
      peaks.add((lag: k, r: r, prom: prom));
    }
    att['peaks'] = [
      for (final pk in peaks)
        {'lag': pk.lag, 'r': pk.r, 'prom': pk.prom}
    ];
    var found = -1;
    var foundR = 0.0, foundProm = 0.0;
    for (final pk in peaks) {
      if (pk.r > foundR) {
        foundR = pk.r;
        found = pk.lag;
        foundProm = pk.prom;
      }
    }
    if (found < 0 || foundProm < 0.15) {
      att['stage'] = 'noPeak';
      att['peakLine'] = 'B_v41 std range=$lo..$hi noPeak';
      return null;
    }
    final bestR = foundR;
    var periodLag = found;
    for (final pk in peaks) {
      if (pk.r >= 0.75 * bestR && pk.prom >= 0.12) {
        periodLag = pk.lag;
        break;
      }
    }
    final r2x = r2xWindow(periodLag);
    att['found'] = found;
    att['peakR'] = bestR;
    att['prom'] = foundProm;
    att['periodLag'] = periodLag;
    att['r2x'] = r2x;
    att['peakLine'] = 'B_v41 std range=$lo..$hi peakLag=$found '
        'peakR=${bestR.toStringAsFixed(3)} prom=${foundProm.toStringAsFixed(3)} '
        'periodLag=$periodLag r2x=${r2x.toStringAsFixed(3)}';
    if (r2x < 0.35 * bestR) {
      att['stage'] = 'r2xFail';
      return null;
    }

    List<double> fold(double period, int bins) {
      final binSum = List<double>.filled(bins, 0);
      final binCnt = List<int>.filled(bins, 0);
      final binW = List<double>.filled(bins, 0);
      for (int i = 0; i < m; i++) {
        final ph = ((t[i] - t.first) % period) / period;
        final b = math.min(bins - 1, (ph * bins).floor());
        binSum[b] += wt[i] * series[i];
        binW[b] += wt[i];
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
        return {
          'periodSec': period,
          'bn': bn,
          'step': step,
          'stepThresh': stepThresh,
          'binNoise': binNoise,
          'ok': false,
          'failStage': 'stepBelowThresh',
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
      final ok = (conc >= 0.65) && (!secondStep || lsOk);
      final slow = lsOk ? lsSlope : -step / (period * (bn - 1) / bn);
      final cycles = (durSec / period).floor();
      String failStage = 'pass';
      if (!ok) {
        failStage =
            conc < 0.65 ? 'concFail' : 'secondStepNoLs';
      }
      return {
        'periodSec': period,
        'bn': bn,
        'step': step,
        'stepThresh': stepThresh,
        'binNoise': binNoise,
        'conc': conc,
        'secondStep': secondStep,
        'lsOk': lsOk,
        'lsSlope': lsSlope,
        'slowSlope': slow,
        'cycles': cycles,
        'ok': ok,
        'failStage': failStage,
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

    Map<String, dynamic> foldAt(int lag) {
      var periodSec = lag * dt;
      {
        var bestScore = double.negativeInfinity;
        void scan(double centre, double loF, double hiF, int steps) {
          for (int sIdx = 0; sIdx <= steps; sIdx++) {
            final cand = centre * (loF + (hiF - loF) * sIdx / steps);
            final sc = foldScore(cand);
            if (sc > bestScore) {
              bestScore = sc;
              periodSec = cand;
            }
          }
        }

        scan(lag * dt, 0.88, 1.12, 24);
        scan(periodSec, 0.99, 1.01, 12);
      }
      var ev = evalFold(periodSec);
      var halfTried = false;
      Map<String, dynamic>? halfEval;
      if (!(ev['ok'] as bool) && (ev['secondStep'] as bool? ?? false)) {
        halfTried = true;
        var half = periodSec / 2;
        var bestScore = double.negativeInfinity;
        for (int sIdx = 0; sIdx <= 12; sIdx++) {
          final cand = half * (0.97 + 0.06 * sIdx / 12);
          final sc = foldScore(cand);
          if (sc > bestScore) {
            bestScore = sc;
            half = cand;
          }
        }
        final ev2 = evalFold(half);
        halfEval = ev2;
        if (ev2['ok'] as bool) {
          periodSec = half;
          ev = ev2;
        }
      }
      final rec = <String, dynamic>{
        'lagIn': lag,
        'periodSecRefined': periodSec,
        'eval': ev,
        'halfTried': halfTried,
        'halfEval': halfEval,
      };
      if (ev['ok'] as bool) {
        var maxOff = 0.0;
        for (final f in [0.83, 1.19, 1.47]) {
          final off = evalFold(periodSec * f);
          if ((off['step'] as double).abs() > maxOff) {
            maxOff = (off['step'] as double).abs();
          }
        }
        rec['offPeakMaxStep'] = maxOff;
        rec['offPeakRatio'] =
            maxOff > 0 ? (ev['step'] as double).abs() / maxOff : double.infinity;
        if ((ev['step'] as double).abs() < 1.8 * maxOff) {
          rec['failStage'] = 'offPeakFail';
          return {'verdict': null, 'diag': rec};
        }
      }
      if (!(ev['ok'] as bool) || (ev['cycles'] as int) < 6) {
        rec['failStage'] = !(ev['ok'] as bool)
            ? (ev['failStage'] as String)
            : 'cyclesTooFew';
        return {'verdict': null, 'diag': rec};
      }
      final cycles = ev['cycles'] as int;
      final step = ev['step'] as double;
      rec['failStage'] = 'pass';
      return {
        'verdict': {
          'suspected': true,
          'beats': cycles,
          'beatsHigh': math.max(cycles, looseSameSign),
          'fastPos': step > 0 ? cycles : 0,
          'fastNeg': step < 0 ? cycles : 0,
          'slowSlope': ev['slowSlope'],
          'channel': 'B',
          'periodSec': periodSec,
          'freqHz': 1.0 / periodSec,
          'step': step,
          'conc': ev['conc'],
          'cycles': cycles,
        },
        'diag': rec,
      };
    }

    final firstCall = foldAt(periodLag);
    att['firstFold'] = firstCall['diag'];
    final first = firstCall['verdict'] as Map<String, dynamic>?;
    if (first != null) {
      att['stage'] = 'pass';
      return first;
    }
    if (periodLag != found) {
      final r2xF = r2xWindow(found);
      att['fallbackLine'] = 'B_v41 fallback peakLag=$found '
          'r2x=${r2xF.toStringAsFixed(3)}';
      if (r2xF >= 0.35 * bestR) {
        final fbCall = foldAt(found);
        att['fallbackFold'] = fbCall['diag'];
        final fb = fbCall['verdict'] as Map<String, dynamic>?;
        if (fb != null) {
          att['stage'] = 'passViaFallback';
          return fb;
        }
      } else {
        att['fallbackR2xFail'] = true;
      }
    }
    att['stage'] = 'foldFail';
    return null;
  }

  var res = tryRange(d, w, lagMin, classicHi);
  if (res == null && extHi > classicHi) {
    res = tryRange(d, w, math.max(lagMin, classicHi + 1), extHi);
  }
  if (res != null) {
    stage = 'pass';
    bResult = res;
  } else {
    stage = attempts.isEmpty
        ? 'notRun'
        : (attempts.last['stage'] as String);
  }
  return {
    'durSec': durSec,
    'dt': dt,
    'lagMin': lagMin,
    'classicHi': classicHi,
    'extHi': extHi,
    'stage': stage,
    'suspected': res != null,
    'beats': res == null ? 0 : res['beats'],
    'beatsHigh': res == null ? looseSameSign : res['beatsHigh'],
    'attempts': attempts,
    'result': bResult,
  };
}

// ---------- Task 2: segment routing + axis aggregation mirrors ----------

int _signOfBeatS5(_Seg41 s, double beatTime) {
  for (final ci in s.cand) {
    if ((s.t[ci] - beatTime).abs() < 1e-9) {
      return s.stepJump[ci] > 0 ? 1 : -1;
    }
  }
  var best = s.cand.first;
  var bd = double.infinity;
  for (final ci in s.cand) {
    final dd = (s.t[ci] - beatTime).abs();
    if (dd < bd) {
      bd = dd;
      best = ci;
    }
  }
  return s.stepJump[best] > 0 ? 1 : -1;
}

/// Replicates _judgeSegmentV41's routing (A1 first, then B, then A2;
/// A1/A2 suppressed under the v4.1d high-noise single-beat gate
/// sigma>0.05; skipA suppresses A1/A2 returns, B only). The A2
/// verdict is taken from the mirror even under the gate for the funnel
/// record, but the ROUTING applies the gate exactly as live code does.
Map<String, dynamic> _routeSegS5(
    _Seg41 s, _A1S4 a1, _A2S4? a2, Map<String, dynamic> b, bool skipA) {
  final highNoiseGate = s.sigma > 0.05;
  Map<String, dynamic>? resA1;
  if (a1.suspected && !highNoiseGate) {
    var fp = 0, fn = 0;
    for (final bt in a1.beatTimes) {
      if (_signOfBeatS5(s, bt) > 0) {
        fp++;
      } else {
        fn++;
      }
    }
    final slopes = [
      for (final iv in a1.intervals)
        if (iv['stage'] == 'pass') (iv['slope'] as double)
    ];
    resA1 = {
      'suspected': true,
      'beats': a1.verBeats,
      'beatsHigh': math.max(a1.verBeats, s.looseSameSign),
      'fastPos': fp,
      'fastNeg': fn,
      'slowSlope': slopes.isEmpty ? null : _medianS4(slopes),
      'channel': 'A1',
    };
  }
  Map<String, dynamic>? resB;
  if (b['suspected'] as bool) {
    final r = b['result'] as Map<String, dynamic>;
    resB = {
      'suspected': true,
      'beats': r['beats'],
      'beatsHigh': r['beatsHigh'],
      'fastPos': r['fastPos'],
      'fastNeg': r['fastNeg'],
      'slowSlope': r['slowSlope'],
      'channel': 'B',
    };
  }
  Map<String, dynamic>? resA2;
  if (a2 != null && a2.suspected && !highNoiseGate) {
    var fp = 0, fn = 0;
    for (final bt in a2.beatTimes) {
      if (_signOfBeatS5(s, bt) > 0) {
        fp++;
      } else {
        fn++;
      }
    }
    final slopes = [
      for (final pr in a2.pairs)
        if (pr['stage'] == 'pass') (pr['slope'] as double)
    ];
    resA2 = {
      'suspected': true,
      'beats': a2.verBeats,
      'beatsHigh': math.max(a2.verBeats, s.looseSameSign),
      'fastPos': fp,
      'fastNeg': fn,
      'slowSlope': slopes.isEmpty ? null : _medianS4(slopes),
      'channel': 'A2',
    };
  }
  late Map<String, dynamic> chosen;
  late String route;
  if (!skipA && resA1 != null) {
    chosen = resA1;
    route = 'A1';
  } else if (resB != null) {
    chosen = resB;
    route = 'B';
  } else if (!skipA && resA2 != null) {
    chosen = resA2;
    route = 'A2';
  } else {
    chosen = {
      'suspected': false,
      'beats': 0,
      'beatsHigh': s.looseSameSign,
      'fastPos': 0,
      'fastNeg': 0,
      'slowSlope': null,
      'channel': 'none',
    };
    route = 'none';
  }
  return {
    'route': route,
    'highNoiseGate': highNoiseGate,
    'resA1': resA1,
    'resB': resB,
    'resA2': resA2,
    'chosen': chosen,
  };
}

/// Replicates _analyzeAxisV41's aggregation over judged segments.
Map<String, dynamic> _axisRouteS5(
    double validFrac,
    int nValid,
    List<Map<String, dynamic>> segRoutes,
    List<double> segDurSecs,
    bool horizontal) {
  if (validFrac < 0.4 || nValid < 20) {
    return {
      'tri': 'insufficientQuality',
      'beats': 0,
      'beatsHigh': 0,
      'dir': null,
      'channel': 'none',
      'earlyExit': 'validFracOrCount',
    };
  }
  if (segRoutes.isEmpty) {
    return {
      'tri': 'insufficientQuality',
      'beats': 0,
      'beatsHigh': 0,
      'dir': null,
      'channel': 'none',
      'earlyExit': 'noJudgedSegment',
    };
  }
  var totalBeats = 0, totalBeatsHigh = 0, fastPos = 0, fastNeg = 0;
  var suspectedSec = 0.0;
  final channels = <String>{};
  final slopes = <double>[];
  for (int i = 0; i < segRoutes.length; i++) {
    final ch = segRoutes[i]['chosen'] as Map<String, dynamic>;
    totalBeats += ch['beats'] as int;
    totalBeatsHigh += ch['beatsHigh'] as int;
    if (ch['suspected'] as bool) {
      suspectedSec += segDurSecs[i];
      fastPos += ch['fastPos'] as int;
      fastNeg += ch['fastNeg'] as int;
      channels.add(ch['channel'] as String);
      if (ch['slowSlope'] != null) slopes.add(ch['slowSlope'] as double);
    }
  }
  final suspected = suspectedSec >= 2.0 && totalBeats >= 3;
  if (!suspected) {
    return {
      'tri': validFrac >= 0.6 ? 'notSeen' : 'insufficientQuality',
      'beats': totalBeats,
      'beatsHigh': totalBeatsHigh,
      'dir': null,
      'channel': 'none',
      'suspectedSec': suspectedSec,
    };
  }
  final fastSign = fastPos >= fastNeg ? 1 : -1;
  final dir = horizontal
      ? (fastSign > 0 ? 'right' : 'left')
      : (fastSign > 0 ? 'down' : 'up');
  return {
    'tri': 'suspectedNystagmus',
    'beats': totalBeats,
    'beatsHigh': totalBeatsHigh,
    'dir': dir,
    'channel': channels.join('+'),
    'suspectedSec': suspectedSec,
    'slowV': slopes.isEmpty ? null : _medianS4(slopes),
  };
}

// ---------- Shared dissection of one item (Task 2 + Task 3) ----------

bool _judgedSegS5(List<FrameLandmarks> frames, List<int> seg) {
  if (seg.length < 10) return false;
  final dur = (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
  return dur >= 2.0;
}

Map<String, dynamic> _dissectS5(
    String queue, String id, List<FrameLandmarks> framesIn,
    Map<String, int> fid) {
  final frames = List<FrameLandmarks>.of(framesIn)
    ..sort((a, b) => a.tMs.compareTo(b.tMs));
  // Live v3 (capture its 'A ...' debug lines).
  final v3Lines = <String>[];
  final savedV3 = irisV3Debug;
  irisV3Debug = (line) => v3Lines.add(line);
  late dynamic r3;
  try {
    r3 = analyzeIrisSeriesV3(frames);
  } finally {
    irisV3Debug = savedV3;
  }
  // Live v4.1d full (capture A1/A2/B debug lines).
  final v41Lines = <String>[];
  final savedV41 = irisV41Debug;
  irisV41Debug = (line) => v41Lines.add(line);
  late dynamic r41;
  try {
    r41 = analyzeIrisSeriesV41(frames, V41Config.full);
  } finally {
    irisV41Debug = savedV41;
  }
  // Live v4.1d skipA (axis-level only; isolates Channel B).
  final r41skip =
      analyzeIrisSeriesV41(frames, const V41Config(skipA: true));

  final a1Live = v41Lines.where((l) => l.startsWith('A1_v41')).toList();
  final a2Live = v41Lines.where((l) => l.startsWith('A2_v41')).toList();
  final bLive = v41Lines.where((l) => l.startsWith('B_v41')).toList();
  final v3Live = v3Lines.where((l) => l.startsWith('A cand=')).toList();
  var a1Idx = 0, a2Idx = 0, v3Idx = 0;
  final predBLines = <String>[];

  Map<String, dynamic> axisRec(
      AxisVerdict av, String channel, AxisVerdict avSkip, String chSkip) {
    return {
      'tri': av.triState.name,
      'beats': av.beatCount,
      'beatsHigh': av.beatCountHigh,
      'dir': av.fastPhaseDirection,
      'slowV': av.slowPhaseVelocity,
      'sigma': av.noiseSigmaU,
      'validFrac': av.validFraction,
      'channel': channel,
      'skipA': {
        'tri': avSkip.triState.name,
        'beats': avSkip.beatCount,
        'beatsHigh': avSkip.beatCountHigh,
        'dir': avSkip.fastPhaseDirection,
        'slowV': avSkip.slowPhaseVelocity,
        'sigma': avSkip.noiseSigmaU,
        'validFrac': avSkip.validFraction,
        'channel': chSkip,
      },
    };
  }

  final axes = <Map<String, dynamic>>[];
  for (final horizontal in [true, false]) {
    final fuse = _fuseS4(frames, horizontal);
    final nValid = fuse.validIdx.length;
    final validFrac = frames.isEmpty ? 0.0 : nValid / frames.length;
    final axisVerdict = horizontal
        ? r41.horizontal as AxisVerdict
        : r41.vertical as AxisVerdict;
    final axisVerdictSkip = horizontal
        ? r41skip.horizontal as AxisVerdict
        : r41skip.vertical as AxisVerdict;
    final axisV3 = horizontal
        ? r3.horizontal as AxisVerdict
        : r3.vertical as AxisVerdict;
    final sigma = axisVerdict.noiseSigmaU;
    final segs = _segmentsS4(fuse.validIdx, frames);
    final judgedSegs = segs.where((s) => _judgedSegS5(frames, s)).toList();
    final axisActive = validFrac >= 0.4 && nValid >= 20 && sigma > 0;
    final segRecs = <Map<String, dynamic>>[];
    final routesFull = <Map<String, dynamic>>[];
    final routesSkip = <Map<String, dynamic>>[];
    final durSecs = <double>[];
    _Seg41? longestSeg41;
    List<int>? longestSegList;
    double longestDur = -1;
    for (final seg in judgedSegs) {
      if (!axisActive) break;
      final s = _Seg41(frames, seg, fuse.pos, fuse.weight, sigma);
      final durSec = s.t.last - s.t.first;
      if (durSec > longestDur) {
        longestDur = durSec;
        longestSeg41 = s;
        longestSegList = seg;
      }
      final a1 = _a1S4(s);
      final a2 = s.cand.isEmpty ? null : _a2S4(s);
      final b = _bMirrorS5(s, s.looseSameSign);
      final routeFull = _routeSegS5(s, a1, a2, b, false);
      final routeSkip = _routeSegS5(s, a1, a2, b, true);
      routesFull.add(routeFull);
      routesSkip.add(routeSkip);
      durSecs.add(durSec);
      // A1 fidelity vs the live line.
      var ok1 = false;
      if (a1Idx < a1Live.length) {
        final mA1 = RegExp(
                r'A1_v41 cand=(\d+) coh=(\d+) verBeats=(\d+) validInt=(\d+)/(\d+) suspectedA1=(true|false) highNoiseGate=(true|false) beatsT=\[([^\]]*)\]')
            .firstMatch(a1Live[a1Idx]);
        if (mA1 != null) {
          final beatsT = a1.beatTimes
              .map((v) => v.toStringAsFixed(2))
              .join(',');
          ok1 = int.parse(mA1.group(1)!) == a1.cand &&
              int.parse(mA1.group(2)!) == a1.coh &&
              int.parse(mA1.group(3)!) == a1.verBeats &&
              int.parse(mA1.group(4)!) == a1.validInt &&
              int.parse(mA1.group(5)!) == a1.totalInt &&
              (mA1.group(6)! == 'true') == a1.suspected &&
              (mA1.group(7)! == 'true') == (sigma > 0.05) &&
              mA1.group(8)! == beatsT;
        }
      }
      if (!ok1) fid['a1'] = (fid['a1'] ?? 0) + 1;
      a1Idx++;
      // A2 fidelity vs the live line (only when live prints one).
      final lineExpected = s.cand.isNotEmpty && sigma <= 0.05;
      var ok2 = !lineExpected;
      if (lineExpected && a2Idx < a2Live.length && a2 != null) {
        final mA2 = RegExp(
                r'A2_v41 aDom=([\d.]+) domN=(\d+) crispN=(\d+) keptN=(\d+) coh=(\d+) verBeats=(\d+) validInt=(\d+)/(\d+) suspectedA2=(true|false) beatsT=\[([^\]]*)\]')
            .firstMatch(a2Live[a2Idx]);
        if (mA2 != null) {
          final beatsT = a2.beatTimes
              .map((v) => v.toStringAsFixed(2))
              .join(',');
          ok2 = (double.parse(mA2.group(1)!) - a2.aDom).abs() < 5e-5 &&
              int.parse(mA2.group(2)!) == a2.domN &&
              int.parse(mA2.group(3)!) == a2.crispN &&
              int.parse(mA2.group(4)!) == a2.keptN &&
              int.parse(mA2.group(5)!) == a2.coh &&
              int.parse(mA2.group(6)!) == a2.verBeats &&
              int.parse(mA2.group(7)!) == a2.validInt &&
              int.parse(mA2.group(8)!) == a2.totalInt &&
              (mA2.group(9)! == 'true') == a2.suspected &&
              mA2.group(10)! == beatsT;
        }
      }
      if (!ok2) fid['a2'] = (fid['a2'] ?? 0) + 1;
      if (lineExpected) a2Idx++;
      // B predicted lines, in live order (classic attempt, then extended).
      for (final att in b['attempts'] as List) {
        final am = att as Map<String, dynamic>;
        if (am['peakLine'] != null) {
          predBLines.add(am['peakLine'] as String);
        }
        if (am['fallbackLine'] != null) {
          predBLines.add(am['fallbackLine'] as String);
        }
      }
      // v3 mirror + fidelity vs the live 'A ...' line.
      final sV3 = _SegV3(frames, seg, fuse.pos, fuse.weight, sigma);
      final v3a = _v3aS4(sV3);
      var okV3 = false;
      if (v3Idx < v3Live.length) {
        final mV3 = RegExp(
                r'A cand=(\d+) beats=(\d+) cons=([\d.]+) verified=(\d+)/(-?\d+) suspectedA=(true|false)')
            .firstMatch(v3Live[v3Idx]);
        if (mV3 != null) {
          okV3 = int.parse(mV3.group(1)!) == v3a.cand &&
              int.parse(mV3.group(2)!) == v3a.beats &&
              mV3.group(3)! == v3a.cons.toStringAsFixed(2) &&
              int.parse(mV3.group(4)!) == v3a.verified &&
              int.parse(mV3.group(5)!) == v3a.intervals &&
              (mV3.group(6)! == 'true') == v3a.suspected;
        }
      }
      if (!okV3) fid['v3'] = (fid['v3'] ?? 0) + 1;
      v3Idx++;
      final eye = _eyeStatsS5(frames, seg, s, horizontal);
      segRecs.add({
        'startS': frames[seg.first].tMs / 1000.0,
        'endS': frames[seg.last].tMs / 1000.0,
        'nFrames': seg.length,
        'durSec': durSec,
        'sigma': sigma,
        'looseCand': s.candLoose.length,
        'loosePos': s.candLoose.where((i) => s.stepJump[i] > 0).length,
        'looseSameSign': s.looseSameSign,
        'a1': {
          'cand': a1.cand,
          'coh': a1.coh,
          'verBeats': a1.verBeats,
          'validInt': a1.validInt,
          'totalInt': a1.totalInt,
          'suspected': a1.suspected,
          'beatTimes': a1.beatTimes,
          'intervals': a1.intervals,
          'mirrorMatchesDebug': ok1,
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
                'lineExpected': lineExpected,
                'mirrorMatchesDebug': ok2,
              },
        'b': b,
        'routeFull': routeFull,
        'routeSkipA': routeSkip,
        'v3': {
          'cand': v3a.cand,
          'beats': v3a.beats,
          'verified': v3a.verified,
          'intervals': v3a.intervals,
          'cons': v3a.cons,
          'suspectedA': v3a.suspected,
          'beatTimes': v3a.beatTimes,
          'intervalDiags': v3a.intervalDiags,
          'mirrorMatchesDebug': okV3,
        },
        'eyeStats': eye,
      });
    }
    // B-line fidelity (whole item, H lines then V lines in order).
    // (Checked once, after the V axis, via the fid entry below.)
    // Axis routing fidelity, full and skipA.
    final axFull = _axisRouteS5(
        validFrac, nValid, routesFull, durSecs, horizontal);
    final axSkip = _axisRouteS5(
        validFrac, nValid, routesSkip, durSecs, horizontal);
    bool axisEq(Map<String, dynamic> mir, AxisVerdict real, String ch) {
      if (mir['tri'] != real.triState.name) return false;
      if (mir['beats'] != real.beatCount) return false;
      if (mir['beatsHigh'] != real.beatCountHigh) return false;
      if (mir['dir'] != real.fastPhaseDirection) return false;
      if (mir['channel'] != ch) return false;
      return true;
    }

    if (!axisEq(axFull, axisVerdict,
        horizontal ? r41.channelH as String : r41.channelV as String)) {
      fid['axisFull'] = (fid['axisFull'] ?? 0) + 1;
    }
    if (!axisEq(axSkip, axisVerdictSkip,
        horizontal ? r41skip.channelH as String : r41skip.channelV as String)) {
      fid['axisSkipA'] = (fid['axisSkipA'] ?? 0) + 1;
    }
    final svMir = axFull['slowV'];
    final svReal = axisVerdict.slowPhaseVelocity;
    if ((svMir == null) != (svReal == null) ||
        (svMir != null &&
            svReal != null &&
            ((svMir as double) - svReal).abs() > 1e-9)) {
      fid['slowV'] = (fid['slowV'] ?? 0) + 1;
    }
    // DFT + eye stats on the longest judged segment.
    Map<String, dynamic>? longest;
    if (longestSeg41 != null && longestSegList != null) {
      final s = longestSeg41;
      final gaps = [
        for (int i = 1; i < s.m; i++) s.t[i] - s.t[i - 1]
      ]..sort();
      final dt = gaps[gaps.length ~/ 2];
      longest = {
        'nFrames': s.m,
        'durSec': s.t.last - s.t.first,
        'dtMedian': dt,
        'dft': _dftS5(s.d, dt),
        'eyeStats': _eyeStatsS5(frames, longestSegList, s, horizontal),
      };
    }
    axes.add({
      'axis': horizontal ? 'H' : 'V',
      'sigma': sigma,
      'validFrac': validFrac,
      'nValid': nValid,
      'nSegments': segs.length,
      'nJudgedSegments': judgedSegs.length,
      'axisActive': axisActive,
      'v3': {
        'tri': axisV3.triState.name,
        'beats': axisV3.beatCount,
        'beatsHigh': axisV3.beatCountHigh,
        'dir': axisV3.fastPhaseDirection,
        'slowV': axisV3.slowPhaseVelocity,
        'sigma': axisV3.noiseSigmaU,
        'validFrac': axisV3.validFraction,
      },
      'v41full': axisRec(axisVerdict, horizontal ? r41.channelH as String : r41.channelV as String, axisVerdictSkip, horizontal ? r41skip.channelH as String : r41skip.channelV as String),
      'axisMirrorFull': axFull,
      'axisMirrorSkipA': axSkip,
      'segments': segRecs,
      'longestJudgedSegment': longest,
    });
  }
  // Whole-item B-line fidelity.
  var bMismatch = 0;
  final maxLen =
      predBLines.length > bLive.length ? predBLines.length : bLive.length;
  for (int i = 0; i < maxLen; i++) {
    final p = i < predBLines.length ? predBLines[i] : null;
    final l = i < bLive.length ? bLive[i] : null;
    if (p != l) bMismatch++;
  }
  fid['bLines'] = (fid['bLines'] ?? 0) + bMismatch;
  if (a1Idx != a1Live.length) {
    fid['a1'] = (fid['a1'] ?? 0) + (a1Live.length - a1Idx).abs();
  }
  if (a2Idx != a2Live.length) {
    fid['a2'] = (fid['a2'] ?? 0) + (a2Live.length - a2Idx).abs();
  }
  if (v3Idx != v3Live.length) {
    fid['v3'] = (fid['v3'] ?? 0) + (v3Live.length - v3Idx).abs();
  }
  return {
    'queue': queue,
    'id': id,
    'nFrames': frames.length,
    'v3Combined': _triName(r3.combined as TriState),
    'v41Combined': _triName(r41.combined as TriState),
    'v41CombinedSkipA': _triName(r41skip.combined as TriState),
    'bLinesLive': bLive,
    'bLinesPredicted': predBLines,
    'bLinesMismatch': bMismatch,
    'axes': axes,
  };
}

void main() {
  test('step5_task1_attribution', () {
    // Task 1: per-frame frontend attribution for all 17 clinical items.
    // Fidelity: fusion-mirror validFrac == detector validFrac on every
    // item; mirror median-fps == real validFps on every item; the
    // fusion-order partition sums to nFrames; fusionValid == nValid;
    // extractor .extract.json found/found_rate cross-check.
    final items = <Map<String, dynamic>>[];
    var validFracMismatch = 0;
    var fpsMirrorMismatch = 0;
    var fusionMismatch = 0;
    var partitionMismatch = 0;
    var extractMismatch = 0;

    final allIds = <(String, String, String, String)>[
      for (final e in _moran.entries)
        (e.key, 'moran', e.value.$1, e.value.$2),
      for (final id in _tierA) (id, 'tierA', 'target', ''),
    ];
    for (final (id, group, truth, truthDir) in allIds) {
      final path = group == 'moran'
          ? '$_dataRoot/realnys_out_20261130/frames/$id.frames.json'
          : '$_dataRoot/clinical_run/out/frames/$id.frames.json';
      final frames = _loadFramesFile(path)
        ..sort((a, b) => a.tMs.compareTo(b.tMs));
      final r3 = analyzeIrisSeriesV3(frames);
      final r41 = analyzeIrisSeriesV41(frames, V41Config.full);
      final fuseH = _fuseS4(frames, true);
      final nValid = fuseH.validIdx.length;
      final validFrac = frames.isEmpty ? 0.0 : nValid / frames.length;
      if ((validFrac - (r3.horizontal as AxisVerdict).validFraction).abs() >
              1e-12 ||
          (validFrac - (r41.horizontal as AxisVerdict).validFraction).abs() >
              1e-12) {
        validFracMismatch++;
      }
      if ((_newValidFpsMirrorS4(frames) - validFps(frames)).abs() > 1e-9) {
        fpsMirrorMismatch++;
      }
      final att = _attribS5(frames);
      if (att['fusionValid'] != nValid) fusionMismatch++;
      final partitionSum = (att['confEq0'] as int) +
          (att['confMid0to05'] as int) +
          (att['dupVsPrevSeriesFrame'] as int) +
          (att['noDispGe05'] as int) +
          (att['bothEyes'] as int) +
          (att['leftOnly'] as int) +
          (att['rightOnly'] as int);
      if (partitionSum != frames.length) partitionMismatch++;
      final meta = _extractMetaS5(id, group);
      var extractOk = true;
      if (meta['found'] != null && meta['found'] != att['confGe05']) {
        extractOk = false;
      }
      if (meta['foundRate'] != null &&
          ((meta['foundRate'] as double) - validFrac).abs() > 1e-3) {
        extractOk = false;
      }
      final resEntry = meta['resultsJsonEntry'] as Map<String, dynamic>?;
      if (resEntry != null &&
          resEntry['dupPairs'] != null &&
          resEntry['dupPairs'] != att['dupPairsAll']) {
        extractOk = false;
      }
      if (!extractOk) extractMismatch++;
      // ignore: avoid_print
      print('STEP5_T1 $id n=${frames.length} validFrac=${validFrac.toStringAsFixed(4)} '
          'conf0=${att['confEq0']} confMid=${att['confMid0to05']} '
          'dupFus=${att['dupVsPrevSeriesFrame']} noDisp=${att['noDispGe05']} '
          'both=${att['bothEyes']} L=${att['leftOnly']} R=${att['rightOnly']} '
          'extractOk=$extractOk');
      items.add({
        'id': id,
        'group': group,
        'truth': truth,
        'truthDir': truthDir,
        'path': path,
        'nFrames': frames.length,
        'nValid': nValid,
        'validFrac': validFrac,
        'validFpsMedian': validFps(frames),
        'v3': {
          'combined': _triName(r3.combined as TriState),
          'sigmaH': (r3.horizontal as AxisVerdict).noiseSigmaU,
          'sigmaV': (r3.vertical as AxisVerdict).noiseSigmaU,
        },
        'v41full': {
          'combined': _triName(r41.combined as TriState),
          'sigmaH': (r41.horizontal as AxisVerdict).noiseSigmaU,
          'sigmaV': (r41.vertical as AxisVerdict).noiseSigmaU,
        },
        'attribution': att,
        'extractMeta': meta,
        'extractCrossCheckOk': extractOk,
      });
    }
    final doc = {
      'leg': 'step5_task1_attribution',
      'n': items.length,
      'fidelity': {
        'validFracMirrorMismatches': validFracMismatch,
        'mirrorMedianFpsVsRealValidFpsMismatches': fpsMirrorMismatch,
        'fusionValidMismatches': fusionMismatch,
        'partitionMismatches': partitionMismatch,
        'extractCrossCheckMismatches': extractMismatch,
      },
      'items': items,
    };
    _writeStep5('step5_task1_attribution', doc);
    // ignore: avoid_print
    print('STEP5_T1 done validFracMismatch=$validFracMismatch '
        'fpsMismatch=$fpsMirrorMismatch fusionMismatch=$fusionMismatch '
        'partitionMismatch=$partitionMismatch extractMismatch=$extractMismatch');
    expect(validFracMismatch, 0,
        reason: 'fusion mirror validFrac must match the detector');
    expect(fpsMirrorMismatch, 0,
        reason: 'mirror counting must reproduce real validFps');
    expect(fusionMismatch, 0,
        reason: 'attribution fusionValid must equal detector nValid');
    expect(partitionMismatch, 0,
        reason: 'fusion-order partition must sum to nFrames');
    expect(extractMismatch, 0,
        reason: 'extractor found/dup_pairs must match the frame file');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('step5_task2_waveform', () {
    // Task 2: CR-03 (main), RN02, RN03, CR-05 + OKN detected controls
    // 6118/1496/9969 + Polanco POL_S1 (Channel B positive control) /
    // POL_S2. Fidelity: A1/A2/v3 mirrors vs live debug lines, B mirror
    // vs live B_v41 lines (exact strings, in order), whole-axis routing
    // mirrors (full + skipA) vs the real detector (tri/beats/beatsHigh/
    // dir/channel/slowV). All must be 0 mismatches.
    final fid = <String, int>{
      'a1': 0,
      'a2': 0,
      'bLines': 0,
      'v3': 0,
      'axisFull': 0,
      'axisSkipA': 0,
      'slowV': 0,
    };
    final items = <Map<String, dynamic>>[];
    final groundTruth = <String, Map<String, dynamic>>{};
    for (final (id, group, truth, truthDir) in <(String, String, String, String)>[
      ('CR-03', 'tierA', 'target', ''),
      ('RN02_VestibularNysFrenzelFace_MORAN', 'moran', 'target', ''),
      ('RN03_SpasmusNutans_MORAN', 'moran', 'offtarget', ''),
      ('CR-05', 'tierA', 'target', ''),
    ]) {
      final path = group == 'moran'
          ? '$_dataRoot/realnys_out_20261130/frames/$id.frames.json'
          : '$_dataRoot/clinical_run/out/frames/$id.frames.json';
      final rec = _dissectS5('clinical', id, _loadFramesFile(path), fid);
      rec['truth'] = truth;
      rec['truthDir'] = truthDir;
      rec['extractMeta'] = _extractMetaS5(id, group);
      // Ground-truth fields on disk vs absent (per field, explicit).
      final fileToken = id.contains('VestibularNys')
          ? 'vestibular nystagmus (Frenzel face)'
          : id.contains('SpasmusNutans')
              ? 'spasmus nutans'
              : null;
      rec['groundTruthOnDisk'] = {
        'diagnosisOrType': {
          'present': fileToken != null,
          'value': fileToken,
          'source': fileToken == null
              ? null
              : 'filename token of $id.frames.json',
        },
        'nystagmusType': {
          'present': fileToken != null,
          'value': fileToken,
          'source': fileToken == null
              ? null
              : 'filename token of $id.frames.json',
        },
        'expectedDirection': {'present': false, 'value': null, 'source': null},
        'attackWindow': {'present': false, 'value': null, 'source': null},
        'videoSource': {
          'present': false,
          'value': null,
          'source': null,
          'note': 'no video path in .extract.json, manifest.json or '
              'results.json; no video file inside the allowed directories',
        },
      };
      groundTruth[id] = rec['groundTruthOnDisk'] as Map<String, dynamic>;
      items.add(rec);
      // ignore: avoid_print
      print('STEP5_T2 clinical $id done fid=$fid');
    }
    final oknDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    for (final s in ['1795597736118', '1795695071496', '1795695339969']) {
      final rec =
          _dissectS5('okn', s, _loadWaveSeries('$oknDir/$s.wave.json'), fid);
      items.add(rec);
      // ignore: avoid_print
      print('STEP5_T2 okn $s done fid=$fid');
    }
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
      final rec = _dissectS5(
          'polanco', id, _loadFramesFile('$polDir/$id.frames.json'), fid);
      items.add(rec);
      // ignore: avoid_print
      print('STEP5_T2 polanco $id done fid=$fid');
    }
    final doc = {
      'leg': 'step5_task2_waveform',
      'n': items.length,
      'fidelity': fid,
      'groundTruth': groundTruth,
      'items': items,
    };
    _writeStep5('step5_task2_waveform', doc);
    // ignore: avoid_print
    print('STEP5_T2 done fid=$fid');
    expect(fid['a1'], 0, reason: 'A1 mirror must match live A1_v41 lines');
    expect(fid['a2'], 0, reason: 'A2 mirror must match live A2_v41 lines');
    expect(fid['bLines'], 0,
        reason: 'B mirror lines must match live B_v41 lines exactly');
    expect(fid['v3'], 0, reason: 'v3 mirror must match live A lines');
    expect(fid['axisFull'], 0,
        reason: 'full routing mirror must match the real v4.1d axis');
    expect(fid['axisSkipA'], 0,
        reason: 'skipA routing mirror must match the real skipA axis');
    expect(fid['slowV'], 0,
        reason: 'routed slow-phase velocity must match the real detector');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('step5_task3_matrix', () {
    // Task 3 evidence roll-up for the 13 targets: Task 1 attribution +
    // Task 2 dissection evidence per target (no classification here;
    // the classification lives in the report). Fidelity counters are
    // recorded but not gated here (gated in test 2); the dissection
    // helper is deterministic, so the same inputs give the same values.
    final fid = <String, int>{
      'a1': 0,
      'a2': 0,
      'bLines': 0,
      'v3': 0,
      'axisFull': 0,
      'axisSkipA': 0,
      'slowV': 0,
    };
    final rows = <Map<String, dynamic>>[];
    final allIds = <(String, String, String, String)>[
      for (final e in _moran.entries)
        if (e.value.$1 == 'target') (e.key, 'moran', e.value.$1, e.value.$2),
      for (final id in _tierA) (id, 'tierA', 'target', ''),
    ];
    for (final (id, group, truth, truthDir) in allIds) {
      final path = group == 'moran'
          ? '$_dataRoot/realnys_out_20261130/frames/$id.frames.json'
          : '$_dataRoot/clinical_run/out/frames/$id.frames.json';
      final frames = _loadFramesFile(path)
        ..sort((a, b) => a.tMs.compareTo(b.tMs));
      final att = _attribS5(frames);
      final meta = _extractMetaS5(id, group);
      final dis = _dissectS5('clinical', id, frames, fid);
      // Longest fusion segment (descriptive) vs longest judged segment
      // (detector-judged) per axis, from the dissection record.
      final axisSummary = <Map<String, dynamic>>[];
      for (final ax in dis['axes'] as List) {
        final am = ax as Map<String, dynamic>;
        final segs = am['segments'] as List;
        Map<String, dynamic>? longestJudged;
        for (final s in segs) {
          final sm = s as Map<String, dynamic>;
          if (longestJudged == null ||
              (sm['durSec'] as double) >
                  (longestJudged['durSec'] as double)) {
            longestJudged = sm;
          }
        }
        axisSummary.add({
          'axis': am['axis'],
          'sigma': am['sigma'],
          'validFrac': am['validFrac'],
          'axisActive': am['axisActive'],
          'nJudgedSegments': am['nJudgedSegments'],
          'v3': am['v3'],
          'v41full': am['v41full'],
          'longestJudgedSegment': longestJudged == null
              ? null
              : {
                  'startS': longestJudged['startS'],
                  'endS': longestJudged['endS'],
                  'durSec': longestJudged['durSec'],
                  'nFrames': longestJudged['nFrames'],
                  'routeFull': longestJudged['routeFull'],
                  'bStage': (longestJudged['b'] as Map<String, dynamic>)['stage'],
                  'bAttempts': (longestJudged['b'] as Map<String, dynamic>)['attempts'],
                  'eyeStats': longestJudged['eyeStats'],
                  'a1cand': (longestJudged['a1'] as Map<String, dynamic>)['cand'],
                  'a1coh': (longestJudged['a1'] as Map<String, dynamic>)['coh'],
                  'a2': longestJudged['a2'],
                },
          'longestJudgedDft': am['longestJudgedSegment'],
        });
      }
      rows.add({
        'id': id,
        'group': group,
        'truth': truth,
        'truthDir': truthDir,
        'nFrames': frames.length,
        'validFrac': (dis['axes'] as List).first['validFrac'],
        'attribution': att,
        'extractMeta': meta,
        'axes': axisSummary,
      });
      // ignore: avoid_print
      print('STEP5_T3 $id done');
    }
    final doc = {
      'leg': 'step5_task3_matrix',
      'n': rows.length,
      'fidelity': fid,
      'rows': rows,
    };
    _writeStep5('step5_task3_matrix', doc);
    // ignore: avoid_print
    print('STEP5_T3 done n=${rows.length} fid=$fid');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
