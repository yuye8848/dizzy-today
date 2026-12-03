// Closing supplementary (2026-12-03): A6 pure-padding runs — frozen v4.1d
// detector runs over the four A6 (2.0x gray padding, centered, conf 0.5)
// frames.json files (CR-05, RN02, RN05, RN06). Read-only diagnosis on the
// FROZEN v4.1d detector.
// No detector lib, no manuscript, no frozen archive is touched; this
// file only READS frames and CALLS the live detector
// (analyzeIrisSeriesV41 / analyzeIrisSeriesV3) plus the same small
// fusion helper transcribed from _analyzeAxisV41 that Steps 1/5 used
// (SNR-proxy diagnostic only).
//
// Inputs: frames.json files under
//   $FM3_DATA_ROOT/closing_supp_out/frames/
// listed in env V4_CLOSING_TARGETS (comma-separated relative names,
// e.g. "CR-02.A2_pad2_c_c02.frames.json,RN01_DownbeatNys_MORAN.expB.frames.json").
// Outputs: closing_supp_detector_runs.json under env V4_CLOSING_OUT_DIR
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
  if (Directory('/root/fm3/closing_supp_out').existsSync()) return '/root/fm3';
  return Directory.current.parent.path;
}

String get _outDir {
  final env = Platform.environment['V4_CLOSING_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'closing_supp_out';
}

String get _batch {
  final env = Platform.environment['V4_CLOSING_BATCH'];
  return (env != null && env.isNotEmpty) ? env : 'runs';
}

List<String> get _targets {
  final env = Platform.environment['V4_CLOSING_TARGETS'];
  if (env == null || env.isEmpty) return [];
  return env.split(',').map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
}

void _writeJson(String name, Map<String, dynamic> doc) {
  Directory(_outDir).createSync(recursive: true);
  final f = File('$_outDir/$name.json');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

double _median(List<double> xs) {
  if (xs.isEmpty) return 0;
  final s = List<double>.from(xs)..sort();
  final m = s.length ~/ 2;
  return s.length.isOdd ? s[m] : (s[m - 1] + s[m]) / 2;
}

/// Fusion transcribed from _analyzeAxisV41 (read-only; SNR proxy only).
List<double?> _fuse(List<FrameLandmarks> frames, bool horizontal) {
  final n = frames.length;
  final pos = List<double?>.filled(n, null);
  double? dispEye(Pt? iris, Pt? inner, Pt? outer) {
    if (iris == null || inner == null || outer == null) return null;
    final w = (outer.x - inner.x).abs();
    if (w < 1e-6) return null;
    final cx = (inner.x + outer.x) / 2;
    final cy = (inner.y + outer.y) / 2;
    return horizontal ? (iris.x - cx) / w : (iris.y - cy) / w;
  }

  for (var i = 0; i < n; i++) {
    final f = frames[i];
    if (f.confidence < 0.5) continue;
    if (i > 0 && framesIdentical(f, frames[i - 1])) continue;
    final l = dispEye(f.irisL, f.canthusLi, f.canthusLo);
    final r = dispEye(f.irisR, f.canthusRi, f.canthusRo);
    if (l != null && r != null) {
      if ((l - r).abs() <= 0.25) {
        pos[i] = (l + r) / 2;
      } else {
        final prev = i > 0 ? pos[i - 1] : null;
        if (prev == null) {
          pos[i] = (l + r) / 2;
        } else {
          pos[i] = (l - prev).abs() <= (r - prev).abs() ? l : r;
        }
      }
    } else if (l != null || r != null) {
      pos[i] = l ?? r;
    }
  }
  return pos;
}

/// SNR proxy = std(detrended fused) / sigma, Step 5 definition
/// (detrend: +/-1.25 s rolling median on the 50 ms grid).
double _snrProxy(List<FrameLandmarks> frames, List<double?> pos, double sigma) {
  if (sigma <= 0) return 0;
  final idx = [for (var i = 0; i < frames.length; i++) if (pos[i] != null) i];
  if (idx.length < 20) return 0;
  final vals = <double>[];
  for (var k = 0; k < idx.length; k++) {
    final i = idx[k];
    final t = frames[i].tMs;
    final win = <double>[];
    for (var j = 0; j < idx.length; j++) {
      if ((frames[idx[j]].tMs - t).abs() <= 1250) win.add(pos[idx[j]]!);
    }
    vals.add(pos[i]! - _median(win));
  }
  final mean = vals.reduce((a, b) => a + b) / vals.length;
  final sd = math.sqrt(
      vals.map((v) => (v - mean) * (v - mean)).reduce((a, b) => a + b) /
          vals.length);
  return sd / sigma;
}

/// One live v4.1d (+v3 reference) run over a frame sub-list.
/// Returns the run record; debug lines are kept verbatim as the
/// exact gate evidence.
Map<String, dynamic> _runDetector(
    String id, List<FrameLandmarks> frames, double tStartMs, double tEndMs) {
  final nValid = frames.where((f) => f.confidence >= 0.5).length;
  final validFrac = frames.isEmpty ? 0.0 : nValid / frames.length;
  final fps = validFps(frames);

  final v41Lines = <String>[];
  final savedV41 = irisV41Debug;
  irisV41Debug = (line) => v41Lines.add(line);
  late WaveformResultV41 r41;
  try {
    r41 = analyzeIrisSeriesV41(frames, V41Config.full);
  } finally {
    irisV41Debug = savedV41;
  }
  final r3 = analyzeIrisSeriesV3(frames);

  // ACF peak: best peakR over the B_v41 lines (both lag ranges).
  double? acfPeakR;
  int? acfPeakLag;
  for (final l in v41Lines.where((x) => x.startsWith('B_v41'))) {
    final m = RegExp(r'peakLag=(\d+) peakR=([\d.]+)').firstMatch(l);
    if (m != null) {
      final r = double.parse(m.group(2)!);
      if (acfPeakR == null || r > acfPeakR) {
        acfPeakR = r;
        acfPeakLag = int.parse(m.group(1)!);
      }
    }
  }
  final a1 = v41Lines.where((l) => l.startsWith('A1_v41')).toList();
  final a2 = v41Lines.where((l) => l.startsWith('A2_v41')).toList();
  final b = v41Lines.where((l) => l.startsWith('B_v41')).toList();

  Map<String, dynamic> axisRec(AxisVerdict a, String ch) => {
        'tri': a.triState.name,
        'beats': a.beatCount,
        'beatsHigh': a.beatCountHigh,
        'dir': a.fastPhaseDirection,
        'slowV': a.slowPhaseVelocity,
        'sigma': a.noiseSigmaU,
        'validFrac': a.validFraction,
        'channel': ch,
      };

  final posH = _fuse(frames, true);
  final posV = _fuse(frames, false);
  final snrH = _snrProxy(frames, posH, r41.horizontal.noiseSigmaU);
  final snrV = _snrProxy(frames, posV, r41.vertical.noiseSigmaU);

  // Inter-eye Pearson r on the detrended fused per-eye series
  // (Step 5 definition: detrended left vs right eye series).
  double? interEyeR(bool horiz) {
    final posL = <double>[];
    final posR = <double>[];
    // Recompute per-eye series directly from frames.
    double? dispEye(Pt? iris, Pt? inner, Pt? outer) {
      if (iris == null || inner == null || outer == null) return null;
      final w = (outer.x - inner.x).abs();
      if (w < 1e-6) return null;
      final cx = (inner.x + outer.x) / 2;
      final cy = (inner.y + outer.y) / 2;
      return horiz ? (iris.x - cx) / w : (iris.y - cy) / w;
    }

    final idx = <int>[];
    for (var i = 0; i < frames.length; i++) {
      final f = frames[i];
      if (f.confidence < 0.5) continue;
      final l = dispEye(f.irisL, f.canthusLi, f.canthusLo);
      final r = dispEye(f.irisR, f.canthusRi, f.canthusRo);
      if (l != null && r != null) {
        idx.add(i);
        posL.add(l);
        posR.add(r);
      }
    }
    if (idx.length < 10) return null;
    // Detrend each series with the same +/-1.25 s rolling median.
    List<double> detrend(List<double> vals) {
      final out = <double>[];
      for (var k = 0; k < idx.length; k++) {
        final t = frames[idx[k]].tMs;
        final win = <double>[];
        for (var j = 0; j < idx.length; j++) {
          if ((frames[idx[j]].tMs - t).abs() <= 1250) win.add(vals[j]);
        }
        out.add(vals[k] - _median(win));
      }
      return out;
    }

    final dl = detrend(posL);
    final dr = detrend(posR);
    final n = dl.length;
    final ml = dl.reduce((a, b) => a + b) / n;
    final mr = dr.reduce((a, b) => a + b) / n;
    var sxy = 0.0, sxx = 0.0, syy = 0.0;
    for (var k = 0; k < n; k++) {
      sxy += (dl[k] - ml) * (dr[k] - mr);
      sxx += (dl[k] - ml) * (dl[k] - ml);
      syy += (dr[k] - mr) * (dr[k] - mr);
    }
    if (sxx <= 0 || syy <= 0) return null;
    return sxy / math.sqrt(sxx * syy);
  }

  String gateReason(String axis, AxisVerdict a) {
    if (a.triState == TriState.suspectedNystagmus) return 'detected';
    if (a.validFraction < 0.4) {
      return 'axisAbstain: validFrac ${a.validFraction.toStringAsFixed(3)} < 0.40';
    }
    if (nValid < 20) return 'axisAbstain: <20 valid frames';
    if (a.noiseSigmaU == 0) {
      return 'axisAbstain: no judged segment (>=10 frames, >=2.0 s, gaps <=300 ms)';
    }
    if (a.validFraction < 0.6) {
      return 'insufficientQuality: validFrac ${a.validFraction.toStringAsFixed(3)} < 0.60 '
          '(channels ran; no segment reached suspected)';
    }
    return 'notSeen: no segment reached suspected '
        '(suspectedSec >= 2.0 s AND totalBeats >= 3); '
        'A1/A2/B funnel lines verbatim in debugLines';
  }

  return {
    'id': id,
    'tStartMs': tStartMs,
    'tEndMs': tEndMs,
    'nFrames': frames.length,
    'nValid': nValid,
    'validFrac': validFrac,
    'validFpsMedianGap': fps,
    'v41Combined': r41.combined.name,
    'h': axisRec(r41.horizontal, r41.channelH),
    'v': axisRec(r41.vertical, r41.channelV),
    'v3Combined': r3.combined.name,
    'v3hBeats': r3.horizontal.beatCount,
    'v3vBeats': r3.vertical.beatCount,
    'acfPeakR': acfPeakR,
    'acfPeakLag': acfPeakLag,
    'snrProxyH': snrH,
    'snrProxyV': snrV,
    'interEyeRH': interEyeR(true),
    'interEyeRV': interEyeR(false),
    'gateReasonH': gateReason('H', r41.horizontal),
    'gateReasonV': gateReason('V', r41.vertical),
    'debugLines': {
      'A1': a1,
      'A2': a2,
      'B': b,
    },
  };
}

void main() {
  test('closing supplementary A6 detector runs', () {
    final targets = _targets;
    expect(targets, isNotEmpty,
        reason: 'set V4_CLOSING_TARGETS to the frames.json files to run');
    final runs = <Map<String, dynamic>>[];
    for (final rel in targets) {
      final path = '$_dataRoot/closing_supp_out/frames/$rel';
      final frames = framesFromJson(File(path).readAsStringSync());
      final rec = <String, dynamic>{'file': rel};
      rec['fullRun'] = _runDetector(
          '$rel-full', frames, 0, frames.last.tMs.toDouble());
      // Longest continuous valid run >= 20 frames, if any.
      final runsList = <Map<String, int>>[];
      var s = -1;
      for (var i = 0; i <= frames.length; i++) {
        final valid = i < frames.length && frames[i].confidence >= 0.5;
        if (valid && s < 0) s = i;
        if (!valid && s >= 0) {
          runsList.add({'start': frames[s].tMs, 'end': frames[i - 1].tMs,
                        'n': i - s});
          s = -1;
        }
      }
      final longRuns = runsList.where((r) => r['n']! >= 20).toList()
        ..sort((a, b) => b['n']!.compareTo(a['n']!));
      rec['nValidRuns'] = runsList.length;
      rec['longestValidRun'] =
          longRuns.isEmpty ? null : longRuns.first;
      if (longRuns.isNotEmpty) {
        final r = longRuns.first;
        final sub = frames
            .where((f) => f.tMs >= r['start']! && f.tMs <= r['end']!)
            .toList();
        rec['longestSegmentRun'] = _runDetector(
            '$rel-seg-${r['start']}-${r['end']}ms',
            sub, r['start']!.toDouble(), r['end']!.toDouble());
      }
      runs.add(rec);
      // ignore: avoid_print
      print('$rel: n=${frames.length} '
          'full=${(rec['fullRun'] as Map)['v41Combined']}');
    }
    _writeJson('closing_supp_detector_runs_$_batch', {'runs': runs});
  });
}
