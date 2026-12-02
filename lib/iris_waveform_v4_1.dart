// Iris waveform pipeline v4.1d (prototype, evolved from v4.1c — v3/v4 untouched).
// Two minimal closure changes over v4.1c (Step 3d, 2026-12-02):
//   Fix 2a ROLLBACK: the B2 early-harmonic right-dip check
//       (dipRight >= 0.08) is DELETED. Step 3c mirror-verified it net
//       negative: it did not block the nysV lag-17 shoulder peak
//       (dip >= 0.08, passes) but pushed two 0.5 Hz sigma=0.10 cells
//       from the lag-37 fold onto the true-period lag-40 fold, which
//       then failed downstream (L05 null control misses by 2%,
//       X05 step below the noise threshold). The earliest-qualified-peak
//       pick is now dip-free again: smallest-lag strict local peak with
//       acf >= 0.75*bestR and prom >= 0.12.
//   Fix 3 REPLACED by the high-noise single-beat gate: the v4.1c
//       sigma > 0.05 disable-extrapolation-amplification branch in the
//       A1 step computation is DELETED (the original v4 1.35x cap logic
//       is restored verbatim). Instead, in _judgeSegmentV41, when
//       config.b1b2 == true AND the fused segment sigma > 0.05, the
//       single-beat channels A1 and A2 are skipped entirely (their
//       verdicts are never produced) and the multi-cycle
//       coherently-averaged Channel B makes the segment-level verdict.
//       Rationale (Step 3c): at fused sigma > 0.05 (per-eye sigma=0.10
//       noise layer) A1 produces frequent FPs and wrong-direction 3-5
//       beat hallucinations and pre-empts the B route whether
//       extrapolation is on or off, while all envelope cells
//       (sigma <= 0.03, fused ~0.021) and all real queues (OKN
//       0.004-0.007, Polanco 0.011-0.015, Step-12, eye-frontend)
//       satisfy sigma <= 0.05. With config.b1b2 == false
//       (v4Equivalent) the gate is off and v4 is reproduced exactly.
// Kept untouched from v4.1c:
//   Fix 1 (conc hard gate): Channel B conc >= 0.65 is a HARD prerequisite
//       on the b1b2 path — replaces the v4.1b sine block (stepAsym), which
//       Step 3b mirror-verified as measuring bin noise, not sine symmetry
//       (FP 2.16 vs true 1.57, inverted). lsOk may only excuse a
//       single-bin secondStep spike when conc >= 0.65; it can no longer
//       bypass conc < 0.65. Deletes the maxOppBin / stepAsym / lsOkGated
//       calculations and the B_v41 sineBlock debug print.
//   Fix 2b (main-peak fallback): the fold tail is extracted into foldAt(lag);
//       when the earliest qualified peak's fold fails, the b1b2 branch
//       retries the main peak (r2x-gated >= 0.35*bestR) — recovers the
//       6 Hz cells where the lag-7 harmonic fold fails but lag 10 passes.
//   B2fix: fundamental-frequency recovery — take the EARLIEST qualified
//       strict local ACF peak (acf >= 0.75*bestR, prom >= 0.12) instead of
//       the largest peak or a peakLag/2-only halving. Recovers the true
//       period when the ACF argmax sits on a harmonic (5 Hz: lag 16 vs
//       true lag 4). No shoulder-sliding. r2x stays the window maximum
//       max(acf[2L-tol..2L+tol]).
//   A2fix: A2 coherence window widened from +-1.5 s to +-6.0 s (12 s
//       total; >= 3 same-direction dominant candidates in-window,
//       purity >= 0.75); crisp fast-phase guardrail re-checked on the
//       dominant list; adjacent verified-beat gaps limited to
//       [0.70 s, 4.50 s]; blink-rebound filter and the reverse slow-phase
//       drift check on the +-2.5 s detrended series kept; still >= 4
//       verified same-direction beats. Strict fallback routing: A1 first,
//       then B, A2 ONLY when both A1 and B fail (A2 can no longer steal
//       or flip an A1/B result).
//   B3rem: B3 slow band (2.0-3.0 s ACF) removed — net zero on all 7 legs
//       in Step 3; config switches simplify to v4Equivalent / b1b2Only /
//       full (b1b2 + a2Fallback).
// B1 (strict-local-max peak search, prom >= 0.15 for the main peak) is
// unchanged from v4.1.
// Feature toggles (V41Config) select each change for ablation; all default
// on. With all toggles off, v4.1d reproduces v4 exactly (same code paths).
// Prototype only: not wired into the app; evaluated offline in
// test/iris_v4_1_offline_eval_test.dart.

import 'dart:math' as math;

import 'iris_waveform.dart';
// AxisVerdict is defined in iris_waveform_v3.dart (not in iris_waveform.dart);
// the v3 detector code itself is never called from here.
import 'iris_waveform_v3.dart';

void Function(String line)? irisV41Debug;

/// Feature toggles for the v4.1d changes (ablation). All default on.
/// With both off, v4.1d follows the v4 code paths exactly.
class V41Config {
  final bool b1b2; // B1 peak search + B2fix lag pick + conc hard gate
  // (coupled: B2 needs B1's peak; the conc hard gate lives in the shared
  // fold evaluator and is gated on this toggle so v4Equivalent still
  // reproduces v4 exactly)
  final bool a2; // A2fix dominant-amplitude Channel A pass (fallback only)
  // Diagnostic only (never set by the ablation arms): skip Channel A so
  // Channel B can be exercised directly on items where A would pass
  // (e.g. f2p0, to verify B1 preserves its true lag-10 peak).
  final bool skipA;
  const V41Config({this.b1b2 = true, this.a2 = true, this.skipA = false});
  static const v4Equivalent = V41Config(b1b2: false, a2: false);
  static const b1b2Only = V41Config(b1b2: true, a2: false);
  static const full = V41Config(b1b2: true, a2: true);
}

class WaveformResultV41 {
  final AxisVerdict horizontal;
  final AxisVerdict vertical;
  final TriState combined;
  // Channel that produced the suspected verdict per axis:
  // 'A1' | 'A2' | 'B' | 'A1+A2' | 'A1+B' | ... ; 'none' when not suspected.
  final String channelH;
  final String channelV;
  const WaveformResultV41({
    required this.horizontal,
    required this.vertical,
    required this.combined,
    required this.channelH,
    required this.channelV,
  });
}

double? _eyeDispV41(Pt? iris, Pt? inner, Pt? outer, bool horizontal) {
  if (iris == null || inner == null || outer == null) return null;
  final w = (outer.x - inner.x).abs();
  if (w < 1e-6) return null;
  final cx = (inner.x + outer.x) / 2;
  final cy = (inner.y + outer.y) / 2;
  return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
}

double _medianV41(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

double? _sigmaFromDiffsV41(List<double> diffs) {
  if (diffs.length < 3) return null;
  final med = _medianV41(diffs);
  final mad = _medianV41([for (final d in diffs) (d - med).abs()]);
  return (1.4826 * mad) / math.sqrt(2);
}

WaveformResultV41 analyzeIrisSeriesV41(List<FrameLandmarks> frames,
    [V41Config config = const V41Config()]) {
  final h = _analyzeAxisV41(frames, true, config);
  final v = _analyzeAxisV41(frames, false, config);
  final combined = (h.$1.triState == TriState.suspectedNystagmus ||
          v.$1.triState == TriState.suspectedNystagmus)
      ? TriState.suspectedNystagmus
      : (h.$1.triState == TriState.insufficientQuality &&
              v.$1.triState == TriState.insufficientQuality)
          ? TriState.insufficientQuality
          : TriState.notSeen;
  return WaveformResultV41(
      horizontal: h.$1,
      vertical: v.$1,
      combined: combined,
      channelH: h.$2,
      channelV: v.$2);
}

/// Returns (verdict, channel) where channel is the ','-joined set of
/// channels that produced a suspected segment ('none' when not suspected).
(AxisVerdict, String) _analyzeAxisV41(
    List<FrameLandmarks> frames, bool horizontal, V41Config config) {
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
  if (n < 10) return (insufficient, 'none');

  // 1. Two-eye weighted fusion
  final pos = List<double?>.filled(n, null);
  final weight = List<double>.filled(n, 0);
  for (int i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = _eyeDispV41(f.irisL, f.canthusLi, f.canthusLo, horizontal);
    final r = _eyeDispV41(f.irisR, f.canthusRi, f.canthusRo, horizontal);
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
    return (
      AxisVerdict(
        triState: TriState.insufficientQuality,
        beatCount: 0,
        beatCountHigh: 0,
        fastPhaseDirection: null,
        slowPhaseVelocity: null,
        noiseSigmaU: 0,
        validFraction: validFraction,
      ),
      'none'
    );
  }

  // 2. Adaptive MAD noise floor
  final gapsMs = <double>[
    for (int k = 1; k < validIdx.length; k++)
      (frames[validIdx[k]].tMs - frames[validIdx[k - 1]].tMs).toDouble()
  ];
  final medianGapMs = gapsMs.isEmpty ? 0.0 : _medianV41(gapsMs);
  final pairWindowMs = math.max(80.0, 1.6 * medianGapMs);
  final diffs = <double>[];
  for (int k = 1; k < validIdx.length; k++) {
    final a = validIdx[k - 1], b = validIdx[k];
    if (frames[b].tMs - frames[a].tMs <= pairWindowMs) {
      diffs.add(pos[b]! - pos[a]!);
    }
  }
  final sigmaEst = diffs.length >= 8 ? _sigmaFromDiffsV41(diffs) : null;
  if (sigmaEst == null) {
    return (
      AxisVerdict(
        triState: TriState.insufficientQuality,
        beatCount: 0,
        beatCountHigh: 0,
        fastPhaseDirection: null,
        slowPhaseVelocity: null,
        noiseSigmaU: 0,
        validFraction: validFraction,
      ),
      'none'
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
  final suspectedChannels = <String>{};

  for (final seg in segments) {
    if (seg.length < 10) continue;
    final durSec = (frames[seg.last].tMs - frames[seg.first].tMs) / 1000.0;
    if (durSec < 2.0) continue;
    judgedAny = true;
    final res = _judgeSegmentV41(frames, seg, pos, weight, sigma, config);
    totalBeats += res.beats;
    totalBeatsHigh += res.beatsHigh;
    if (res.slowSlope != null) slowSlopesAll.add(res.slowSlope!);
    if (res.suspected) {
      suspectedSec += durSec;
      fastPos += res.fastPos;
      fastNeg += res.fastNeg;
      suspectedChannels.add(res.channel);
    }
  }

  if (!judgedAny) {
    return (
      AxisVerdict(
        triState: TriState.insufficientQuality,
        beatCount: 0,
        beatCountHigh: 0,
        fastPhaseDirection: null,
        slowPhaseVelocity: null,
        noiseSigmaU: sigma,
        validFraction: validFraction,
      ),
      'none'
    );
  }

  final suspected = suspectedSec >= 2.0 && totalBeats >= 3;
  if (!suspected) {
    return (
      AxisVerdict(
        triState: validFraction >= 0.6
            ? TriState.notSeen
            : TriState.insufficientQuality,
        beatCount: totalBeats,
        beatCountHigh: totalBeatsHigh,
        fastPhaseDirection: null,
        slowPhaseVelocity: null,
        noiseSigmaU: sigma,
        validFraction: validFraction,
      ),
      'none'
    );
  }
  final fastSign = fastPos >= fastNeg ? 1 : -1;
  final dir = horizontal
      ? (fastSign > 0 ? 'right' : 'left')
      : (fastSign > 0 ? 'down' : 'up');
  final channel =
      suspectedChannels.isEmpty ? 'none' : suspectedChannels.join('+');
  return (
    AxisVerdict(
      triState: TriState.suspectedNystagmus,
      beatCount: totalBeats,
      beatCountHigh: totalBeatsHigh,
      fastPhaseDirection: dir,
      slowPhaseVelocity:
          slowSlopesAll.isEmpty ? null : _medianV41(slowSlopesAll),
      noiseSigmaU: sigma,
      validFraction: validFraction,
    ),
    channel
  );
}

class _SegResultV41 {
  final bool suspected;
  final int beats, beatsHigh, fastPos, fastNeg;
  final double? slowSlope;
  // 'A1' | 'A2' | 'B' when suspected, 'none' otherwise.
  final String channel;
  const _SegResultV41(this.suspected, this.beats, this.beatsHigh, this.fastPos,
      this.fastNeg, this.slowSlope,
      [this.channel = 'none']);
}

class _OneSideFit {
  final double interceptAtTi;
  final double slope;
  final bool valid;
  const _OneSideFit(this.interceptAtTi, this.slope, this.valid);
}

double _percentileV41(List<double> xs, double q) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final idx = ((q * s.length).ceil() - 1).clamp(0, s.length - 1);
  return s[idx];
}

_SegResultV41 _judgeSegmentV41(List<FrameLandmarks> frames, List<int> seg,
    List<double?> pos, List<double> weight, double sigma, V41Config config) {
  final m = seg.length;
  final t = [for (final i in seg) frames[i].tMs / 1000.0];
  final p = [for (final i in seg) pos[i]!];
  final w = [for (final i in seg) weight[i]];

  // v4.1d high-noise single-beat gate: when the b1b2 path is on and the
  // fused segment sigma exceeds 0.05 (the per-eye sigma=0.10 noise
  // layer), the single-beat channels A1 and A2 are skipped entirely —
  // their verdicts are never produced — and the multi-cycle
  // coherently-averaged Channel B makes the segment-level verdict.
  // At this noise level A1 produces frequent FPs and wrong-direction
  // 3-5 beat hallucinations and pre-empts the B route. With
  // config.b1b2 == false (v4Equivalent) the gate is off and v4 is
  // reproduced exactly. (sigma here is the fused/segment sigma passed
  // in from _analyzeAxisV41 — the same variable the A1 step
  // computation uses.)
  final highNoiseGate = config.b1b2 && sigma > 0.05;

  // Detrend slow postural sway with +-1.25 s rolling median
  final halfWinMs = 1250;
  final d = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= halfWinMs) win.add(p[j]);
      if (t[j] - t[i] > 1.25) break;
    }
    d[i] = p[i] - _medianV41(win);
  }

  // Wider detrend (+-2.5 s rolling median) for A2 slow-phase verification:
  // preserves 2-4 s slow-phase ramps that the +-1.25 s window truncates.
  final dWide = List<double>.filled(m, 0);
  for (int i = 0; i < m; i++) {
    final win = <double>[];
    for (int j = 0; j < m; j++) {
      if ((t[j] - t[i]).abs() * 1000 <= 2500) win.add(p[j]);
      if (t[j] - t[i] > 2.5) break;
    }
    dWide[i] = p[i] - _medianV41(win);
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
    // (v4.1d: the v4.1c sigma > 0.05 disable-extrapolation branch is
    // DELETED — Step 3c showed it is a two-way candidate reshuffle, not
    // a one-way tightening. High-noise protection now lives in the
    // segment-level single-beat gate in _judgeSegmentV41 below.)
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
  // Shared by Pass A1 (full candidate list) and Pass A2 (dominant list only).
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

  // A2 (v4.1b): wider local-consistency window (+-6.0 s, 12 s total) for
  // low-frequency Look-OKN (2.0-3.5 s period): at most 1 dominant beat
  // fits in the old +-1.5 s window, so ">= 3 in-window" was unreachable.
  // Requires >= 3 same-direction dominant candidates in-window and
  // same-direction purity >= 0.75.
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

  irisV41Debug?.call('A1_v41 cand=${cand.length} coh=${localCoherentBeats.length} '
      'verBeats=${verifiedBeats.length} validInt=$validIntervals/$totalSameSignIntervals '
      'suspectedA1=$suspectedA highNoiseGate=$highNoiseGate '
      'beatsT=[${[for (final bi in verifiedBeats) t[bi].toStringAsFixed(2)].join(',')}]');

  // Pass A1 result (v4 Channel A, unchanged) — suppressed entirely
  // under the v4.1d high-noise single-beat gate (see above): the
  // candidate/coherence/verification computation still runs (its
  // looseSameSign feeds Channel B's beatsHigh, and the debug line
  // above records what A1 would have said), but no A1 verdict is
  // produced, so routing falls through to Channel B.
  _SegResultV41? resA1;
  if (suspectedA && !highNoiseGate) {
    int fp = 0, fn = 0;
    for (final bi in verifiedBeats) {
      if (stepJump[bi] > 0) {
        fp++;
      } else {
        fn++;
      }
    }
    resA1 = _SegResultV41(
      true,
      verifiedBeats.length,
      math.max(verifiedBeats.length, looseSameSign),
      fp,
      fn,
      slowSlopes.isEmpty ? null : _medianV41(slowSlopes),
      'A1',
    );
  }

  // Pass A2 (v4.1b): dual-scale dominant-amplitude layer for large-amplitude
  // low-frequency sawtooth drowned by slow-phase ripples. The raw candidate
  // set is dominated 2:1-4:1 by small opposite ripples, so the dominant
  // fast phases are isolated by amplitude first, then verified on the wider
  // detrended series. Guardrails are NOT lowered: crisp fast phases,
  // +-6.0 s local consistency, >= 4 verified beats, verifyRate >= 0.60,
  // slow-phase opposition plus a >= 30% net reverse displacement, and
  // blink-rebound rejection all apply. A2 runs only as a fallback: it is
  // returned only when both A1 and B fail to detect (see routing below).
  // v4.1d: also skipped entirely under the high-noise single-beat gate.
  _SegResultV41? resA2;
  if (config.a2 && cand.isNotEmpty && !highNoiseGate) {
    final aDom = _percentileV41(
        [for (final i in cand) stepJump[i].abs()], 0.90);
    var domN = 0, crispN = 0, keptN = 0, coh2N = 0, validInt2 = 0;
    var totalInt2 = 0, verN2 = 0;
    var verBeats2 = <int>[];
    var suspectedA2 = false;
    if (aDom >= 0.045 && aDom >= 1.8 * stepFloor) {
      // Dominant candidates by amplitude, then the crisp-fast-phase
      // guardrail (short-window step same sign, >= 50% of the jump).
      // scanCandidates already enforces crispness, so crispN == domN in
      // practice; the check is kept explicit so the funnel shows it.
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
      // Blink / transient-pulse rejection: a dominant candidate followed
      // within 0.05-0.35 s by an opposite-sign jump >= 0.5x its amplitude
      // is a transient rebound artifact, not a valid fast phase.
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
          if (signA != signB) continue;
          final gapSec = t[b] - t[a];
          // Low-frequency focus 0.22-1.4 Hz: gaps below 0.70 s would cross
          // into high frequency; above 4.50 s the pair is not one rhythm.
          if (gapSec < 0.70 || gapSec > 4.50) continue;
          totalInt2++;

          final idx = [
            for (int i = a; i <= b; i++)
              if (t[i] - t[a] > 0.05 && t[b] - t[i] > 0.02) i
          ];
          if (idx.length < 3) continue;

          // Slow-phase LS slope on the WIDE detrended series.
          var sw = 0.0, st = 0.0, sp = 0.0;
          for (final i in idx) {
            sw += w[i];
            st += w[i] * t[i];
            sp += w[i] * dWide[i];
          }
          if (sw <= 0) continue;
          final mt = st / sw;
          final mp = sp / sw;
          double num = 0, den = 0;
          for (final i in idx) {
            num += w[i] * (t[i] - mt) * (dWide[i] - mp);
            den += w[i] * (t[i] - mt) * (t[i] - mt);
          }
          if (den < 1e-9) continue;
          final slope = num / den;
          final slopeNoise = sigma / math.sqrt(den);
          if (slope * signA >= 0 ||
              slope.abs() < math.max(1.5 * slopeNoise, 0.02)) {
            continue;
          }

          // Net reverse displacement on dWide between the two fast phases:
          // median just after a vs median just before b must drift opposite
          // to the fast phase by >= 30% of the fast-phase amplitude.
          double medianInWindow(double t0, double t1, double fallback) {
            final vals = <double>[];
            for (int i = 0; i < m; i++) {
              if (t[i] >= t0 && t[i] <= t1) vals.add(dWide[i]);
            }
            return vals.isEmpty ? fallback : _medianV41(vals);
          }

          final postA = medianInWindow(t[a] + 0.02, t[a] + 0.5, dWide[a]);
          final preB = medianInWindow(t[b] - 0.5, t[b] - 0.02, dWide[b]);
          final netDisp = preB - postA;
          if (netDisp * signA >= 0 ||
              netDisp.abs() < 0.30 * stepJump[a].abs()) {
            continue;
          }

          validInt2++;
          verSet2.add(a);
          verSet2.add(b);
          slopes2.add(slope);
        }
        final verBeats2List = verSet2.toList()..sort();
        verBeats2 = verBeats2List;
        verN2 = verBeats2.length;
        final rate2 =
            totalInt2 == 0 ? 0.0 : validInt2 / totalInt2;
        suspectedA2 = verBeats2.length >= 4 && rate2 >= 0.60;
        if (suspectedA2) {
          int fp = 0, fn = 0;
          for (final bi in verBeats2) {
            if (stepJump[bi] > 0) {
              fp++;
            } else {
              fn++;
            }
          }
          resA2 = _SegResultV41(
            true,
            verBeats2.length,
            math.max(verBeats2.length, looseSameSign),
            fp,
            fn,
            slopes2.isEmpty ? null : _medianV41(slopes2),
            'A2',
          );
        }
      }
    }
    irisV41Debug?.call('A2_v41 aDom=${aDom.toStringAsFixed(4)} domN=$domN '
        'crispN=$crispN keptN=$keptN coh=$coh2N verBeats=$verN2 '
        'validInt=$validInt2/$totalInt2 suspectedA2=$suspectedA2 '
        'beatsT=[${[for (final bi in verBeats2) t[bi].toStringAsFixed(2)].join(',')}]');
  }

  // Strict fallback routing (v4.1b): A1 first; Channel B runs when A1
  // fails; A2 is used ONLY when both A1 and B fail to detect. This
  // prevents A2 from stealing or flipping an A1/B result (v4.1 flipped
  // a B-detected 5 Hz cell to a 6-beat A2 verdict).
  // skipA is diagnostic-only: Channel A still runs (and logs) above, but
  // its result is not returned, so Channel B is exercised directly.
  if (!config.skipA && resA1 != null) return resA1;

  // Fallback: Channel B periodicity + cycle folding (inherited from v3,
  // with B1 peak selection and the B2fix fundamental recovery in v4.1b).
  final durSec = t.last - t.first;
  if (durSec < 6) return _SegResultV41(false, 0, looseSameSign, 0, 0, null);
  final gaps = [for (int i = 1; i < m; i++) t[i] - t[i - 1]]..sort();
  final dt = gaps[gaps.length ~/ 2];

  final lagMin = math.max(2, (0.15 / dt).ceil());

  // series: detrended series to analyse (d for classic/extended).
  // wt: per-frame fusion weights.
  _SegResultV41? tryRange(List<double> series, List<double> wt, int lagMin,
      int lagMax) {
    if (lagMax <= lagMin + 2) return null;
    final mean = series.reduce((a, b) => a + b) / m;
    final dd = [for (final v in series) v - mean];
    final varSum = dd.fold(0.0, (s, v) => s + v * v);
    if (varSum < 1e-12) return null;

    double acf(int lag) {
      double s = 0;
      for (int i = 0; i + lag < m; i++) {
        s += dd[i] * dd[i + lag];
      }
      return s / varSum;
    }

    // v4.1c: r2x window-maximum helper (tol = max(1, (0.10 * lag).round()),
    // max of acf(l) over [max(1, 2*lag-tol) .. min(m-1, 2*lag+tol)]).
    // Equivalent to the old a() loop since a(lag) == acf(lag).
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

    // ---- Peak selection: B1 (+B2fix) vs v4 path ----
    int periodLag;
    double bestR;
    // Main (largest-R) peak lag; b1b2 branch only. Hoisted so the v4.1c
    // main-peak fallback dispatch below the branch can see it.
    var found = -1;
    if (config.b1b2) {
      // B1: collect ALL strict local maxima with left prominence >= 0.10.
      // The zero-lag decay slope is monotonically falling, so none of its
      // points is a strict local maximum; small bumps on the slope fail
      // the prominence test. No hard valley < 0.25 requirement: f2p0's
      // true lag-10 peak precedes a valley above 0.25.
      final acfArr = <double>[
        for (int lag = 0; lag <= lagMax + 1; lag++) acf(lag)
      ];
      // The B2 r2x window reaches 2*periodLag+tol, beyond this array;
      // fall back to direct evaluation there (acf is defined for any lag).
      double a(int lag) => lag < acfArr.length ? acfArr[lag] : acf(lag);
      double promAt(int k, double r) {
        var minLeft = double.infinity;
        for (int j = 1; j < k; j++) {
          if (a(j) < minLeft) minLeft = a(j);
        }
        return r - minLeft;
      }

      final peaks = <({int lag, double r, double prom})>[];
      for (int k = lagMin; k <= lagMax; k++) {
        final r = a(k);
        if (r < 0.15) continue;
        if (!(r > a(k - 1) && r >= a(k + 1))) continue;
        final prom = promAt(k, r);
        if (prom < 0.10) continue;
        peaks.add((lag: k, r: r, prom: prom));
      }
      // Largest peak = main peak; it still needs prominence >= 0.15.
      found = -1;
      var foundR = 0.0;
      var foundProm = 0.0;
      for (final pk in peaks) {
        if (pk.r > foundR) {
          foundR = pk.r;
          found = pk.lag;
          foundProm = pk.prom;
        }
      }
      if (found < 0 || foundProm < 0.15) {
        irisV41Debug?.call(
            'B_v41 std range=$lagMin..$lagMax noPeak');
        return null;
      }
      bestR = foundR;
      // B2fix: fundamental-frequency recovery — take the SMALLEST-lag
      // strict local peak among those with acf >= 0.75*bestR and
      // prom >= 0.12. This recovers the fundamental when the ACF argmax
      // sits on a harmonic (5 Hz: lag 16 vs true lag 4) without the old
      // peakLag/2-only halving and without shoulder-sliding.
      // (v4.1d: the v4.1c right-dip check on earlier peaks is DELETED —
      // Step 3c showed it net negative; the earliest qualified peak is
      // taken dip-free again.)
      periodLag = found;
      for (final pk in peaks) {
        if (pk.r >= 0.75 * bestR && pk.prom >= 0.12) {
          periodLag = pk.lag;
          break;
        }
      }
      // B2: r2x as a window maximum around 2*periodLag (the old single-point
      // acf(2*lagStar) read a shoulder value and produced false drops).
      final r2x = r2xWindow(periodLag);
      irisV41Debug?.call('B_v41 std '
          'range=$lagMin..$lagMax peakLag=$found '
          'peakR=${bestR.toStringAsFixed(3)} prom=${foundProm.toStringAsFixed(3)} '
          'periodLag=$periodLag r2x=${r2x.toStringAsFixed(3)}');
      if (r2x < 0.35 * bestR) return null;
    } else {
      // v4 path, unchanged.
      var bestLag = -1;
      var br = 0.0;
      for (int lag = lagMin; lag <= lagMax; lag++) {
        final r = acf(lag);
        if (r > br) {
          br = r;
          bestLag = lag;
        }
      }
      if (bestLag < 0 || br < 0.15) return null;
      bestR = br;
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
      if (2 * lagStar <= lagMax && acf(2 * lagStar) < 0.35 * bestR) {
        return null;
      }
      periodLag = lagStar;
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
      // v4.1c: conc >= 0.65 is a hard prerequisite on the b1b2 path.
      // (Step 3b showed stepAsym measures bin noise, not sine symmetry:
      // FP 2.16 vs true 1.57, inverted.) lsOk may only excuse a single-bin
      // secondStep spike when conc >= 0.65; it can no longer bypass conc < 0.65.
      // v4Equivalent path unchanged (concOk || lsOk).
      final ok = !config.b1b2
          ? (concOk || lsOk)
          : (conc >= 0.65) && (!secondStep || lsOk);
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

    // v4.1c: fold-at-lag extracted (defined after foldScore, since it
    // closes over fold/evalFold/foldScore) so the b1b2 branch can fall
    // back to the main peak when the earliest qualified peak's fold
    // fails (6 Hz: lag-7 harmonic fold fails, lag-10 main peak passes).
    // The v4 path calls it once with the same tail as before.
    _SegResultV41? foldAt(int lag) {
      var periodSec = lag * dt;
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

        scan(lag * dt, 0.88, 1.12, 24);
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
      return _SegResultV41(true, ev.cycles,
          math.max(ev.cycles, looseSameSign), fpB, fnB, ev.slowSlope, 'B');
    }

    if (config.b1b2) {
      final first = foldAt(periodLag);
      if (first != null) return first;
      if (periodLag != found) {
        final r2xF = r2xWindow(found);
        irisV41Debug?.call('B_v41 fallback peakLag=$found r2x=${r2xF.toStringAsFixed(3)}');
        if (r2xF >= 0.35 * bestR) {
          final fb = foldAt(found);
          if (fb != null) return fb;
        }
      }
      return null;
    }
    return foldAt(periodLag);
  }

  final classicHi = math.min(m ~/ 3, (1.0 / dt).floor());
  final extHi = math.min(m ~/ 3, (2.0 / dt).floor());
  _SegResultV41? resB = tryRange(d, w, lagMin, classicHi);
  resB ??= extHi > classicHi
      ? tryRange(d, w, math.max(lagMin, classicHi + 1), extHi)
      : null;
  if (resB != null) return resB;
  // A2 fallback (v4.1b): only when A1 and B both failed to detect.
  if (!config.skipA && resA2 != null) return resA2;
  return _SegResultV41(false, 0, looseSameSign, 0, 0, null);
}
