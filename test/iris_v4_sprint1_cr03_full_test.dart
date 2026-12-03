// Sprint Step 1 (2026-12-03): CR-03 full-film (95.5 s) deep dive —
// read-only diagnosis on the FROZEN v4.1d detector. No detector lib,
// no manuscript, no frozen archive is touched; this file only READS
// frames and CALLS the live detector (analyzeIrisSeriesV41 /
// analyzeIrisSeriesV3) plus a small fusion helper transcribed from
// _analyzeAxisV41 (for the SNR-proxy diagnostic only).
//
// Input (produced by this step, never overwriting the 17 s cache):
//   $FM3_DATA_ROOT/sprint_step1_out/frames/CR-03-FULL.frames.json
//   (1910 samples @ 20 fps over 95.5 s, extract_frames.py,
//   --max-frames 2000 so the sampling density stays 20 fps like the
//   17 s extract; the build18 1200-frame cap would have forced
//   12.57 fps sampling and changed the validFps semantics).
// Outputs: JSONs under env V4_SPRINT1_OUT_DIR (default sprint1_out).
// Data root: env FM3_DATA_ROOT (default /root/fm3 if present).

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
  if (Directory('/root/fm3/sprint_step1_out').existsSync()) return '/root/fm3';
  return Directory.current.parent.path;
}

String get _outDir {
  final env = Platform.environment['V4_SPRINT1_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'sprint1_out';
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

/// SNR proxy = std(detended fused) / sigma, Step 5 definition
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

  // Exact gate reason, derived from the verdict + debug lines.
  String gateReason(String axis, AxisVerdict a) {
    if (a.triState == TriState.suspectedNystagmus) return 'detected';
    if (a.validFraction < 0.4) {
      return 'axisAbstain: validFrac ${a.validFraction.toStringAsFixed(3)} < 0.40';
    }
    if (nValid < 20) return 'axisAbstain: <20 valid frames';
    if (a.noiseSigmaU == 0) {
      return 'axisAbstain: no judged segment (>=10 frames, >=2.0 s, gaps <=300 ms)';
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
  test('sprint1 CR-03 full-film 95.5 s deep dive', () {
    final framesPath =
        '$_dataRoot/sprint_step1_out/frames/CR-03-FULL.frames.json';
    final frames =
        framesFromJson(File(framesPath).readAsStringSync());
    expect(frames.length, 1910);

    // ---- per-10 s valid-rate buckets ----
    final buckets = <Map<String, dynamic>>[];
    for (var k = 0; k < 10; k++) {
      final lo = k * 10000, hi = (k + 1) * 10000;
      final inBucket =
          frames.where((f) => f.tMs >= lo && f.tMs < hi).toList();
      final nv = inBucket.where((f) => f.confidence >= 0.5).length;
      buckets.add({
        'bucket': '${k * 10}-${(k + 1) * 10}s',
        'n': inBucket.length,
        'nValid': nv,
        'validFrac': inBucket.isEmpty ? 0.0 : nv / inBucket.length,
      });
    }

    // ---- continuous valid-frame runs (any conf==0 breaks the run) ----
    final runs = <Map<String, dynamic>>[];
    var s = -1;
    for (var i = 0; i <= frames.length; i++) {
      final valid = i < frames.length && frames[i].confidence >= 0.5;
      if (valid && s < 0) s = i;
      if (!valid && s >= 0) {
        runs.add({
          'startMs': frames[s].tMs,
          'endMs': frames[i - 1].tMs,
          'n': i - s,
        });
        s = -1;
      }
    }
    final longRuns = runs.where((r) => (r['n'] as int) >= 20).toList();

    final doc = <String, dynamic>{
      'clip': 'CR-03-FULL',
      'sourceVideoSha256':
          '82eec110bd8617ce97a65b8aca254362c831d80f725d3dc94e630cd8f0c1894d',
      'durationMs': 95500,
      'nFrames': frames.length,
      'nValid': frames.where((f) => f.confidence >= 0.5).length,
      'per10sBuckets': buckets,
      'validRuns': runs,
      'nValidRuns': runs.length,
      'longRunsGe20': longRuns,
    };

    // ---- (a) full 95.5 s ----
    doc['fullRun'] = _runDetector(
        'full-0-95.5s', frames, 0, frames.last.tMs.toDouble());

    // ---- (b) each continuous valid-frame segment >= 20 frames ----
    final segRuns = <Map<String, dynamic>>[];
    for (final r in longRuns) {
      final sub = frames
          .where((f) =>
              f.tMs >= (r['startMs'] as int) && f.tMs <= (r['endMs'] as int))
          .toList();
      segRuns.add(_runDetector(
          'segment-${r['startMs']}-${r['endMs']}ms',
          sub,
          (r['startMs'] as int).toDouble(),
          (r['endMs'] as int).toDouble()));
    }
    doc['segmentRuns'] = segRuns;

    // ---- (c) 15 s sliding windows, step 5 s ----
    final winRuns = <Map<String, dynamic>>[];
    for (var start = 0; start <= 80000; start += 5000) {
      final end = start + 15000;
      final sub = frames
          .where((f) => f.tMs >= start && f.tMs < end)
          .toList();
      winRuns.add(_runDetector('window-${start ~/ 1000}-${end ~/ 1000}s',
          sub, start.toDouble(), end.toDouble()));
    }
    doc['windowRuns'] = winRuns;

    _writeJson('sprint1_cr03_full', doc);
    // ignore: avoid_print
    print('CR-03-FULL valid ${doc['nValid']}/1910; '
        'full=${(doc['fullRun'] as Map)['v41Combined']}; '
        'segments=${segRuns.length}; windows=${winRuns.length}');
  });
}
