// Offline v3-vs-v4 detector comparison (v4 iteration, Step 2, Task 2).
//
// Detector-level ONLY: analyzeIrisSeriesV3 vs analyzeIrisSeriesV4 on
// IDENTICAL archived frame lists. Capture-layer gates (analyzeCapture)
// are shared code and are NOT part of this comparison.
//
// Layer note (frozen): at the detector level, bad_lowfps_nys is
// suspected/29 beats under v3 (validation/scores/metrics.json). At the
// capture layer it is insufficientQuality under the fps gate
// (replay/evidence_step12/results.json, gate lowFps, valid_fps 12.013).
// The frozen display split 12/35/1 and "degraded 2/4" are capture-layer
// numbers; the detector-level v3 baselines asserted here are 10/32
// standard, 3/4 degraded-nystagmus raw, 0/9 negatives, direction 10/10.
// The fps gate is shared frozen code, so the display-layer mapping is
// identical for v3 and v4.
//
// Data root: env FM3_DATA_ROOT (default: /root/fm3 if present, else the
// parent of the current package dir). Layout under the data root:
//   v4_backtest/inputs/okn/corpus8_2026-11-26/<stamp>.wave.json
//   v4_backtest/inputs/okn/device_takes_2026-11-25/<stamp>.wave.json
//   replay/out_step12/frames/<clip>.frames.json
//   v4_backtest/inputs/b2/<clip>.frames.json  (Round 4 eye-frontend series)
//   polanco_out_20261130/frames/POL_S1|S2.frames.json
// Results: one JSON per leg under env V4_EVAL_OUT_DIR
// (default: v4_eval_out in the test cwd) + printed per-item lines.
// v3-baseline reproduction is checked per leg AFTER the results are
// written, so a failed reproduction still leaves its numbers on disk.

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
  final env = Platform.environment['V4_EVAL_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'v4_eval_out';
}

void _writeLeg(String leg, Map<String, dynamic> doc) {
  Directory(_outDir).createSync(recursive: true);
  final f = File('$_outDir/$leg.json');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

Map<String, dynamic> _axisMap(AxisVerdict a) => {
      'tri': a.triState.name,
      'beats': a.beatCount,
      'beatsHigh': a.beatCountHigh,
      'dir': a.fastPhaseDirection,
      'slowV': a.slowPhaseVelocity,
      'sigma': a.noiseSigmaU,
      'validFrac': a.validFraction,
    };

String _triName(TriState t) => t == TriState.suspectedNystagmus
    ? 'suspectedNystagmus'
    : t == TriState.notSeen
        ? 'notSeen'
        : 'insufficientQuality';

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

List<FrameLandmarks> _loadFramesFile(String path) {
  final content = File(path).readAsStringSync();
  return framesFromJson(content);
}

List<FrameLandmarks> _loadWaveSeries(String path) {
  final doc = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final series = doc['series'] as List;
  return framesFromJson(jsonEncode(series));
}

Map<String, dynamic> _storedWave(String path) {
  final doc = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  return {
    'triRaw': doc['tri_raw'],
    'triDisplay': doc['tri_display'],
    'beatsH': doc['beats_h'],
    'beatsV': doc['beats_v'],
    'dirH': doc['dir_h_image'],
    'sigmaH': doc['sigma_u_h'],
    'frames': doc['frames'],
  };
}

String _oneLine(String id, Map<String, dynamic> rec) {
  final v3 = rec['v3'] as Map<String, dynamic>;
  final v4 = rec['v4'] as Map<String, dynamic>;
  String fmt(Map<String, dynamic> v) {
    final h = v['h'] as Map<String, dynamic>;
    final vv = v['v'] as Map<String, dynamic>;
    return '${v['combined']}/h${h['beats']}/${h['dir'] ?? '-'}'
        '/v${vv['beats']}/${vv['dir'] ?? '-'}';
  }

  return '$id v3=${fmt(v3)} v4=${fmt(v4)}';
}

// ---- frozen truth: step-12 clips, from validation/scores/metrics.json ----
// value: (category, freqHz, direction) ; category p=positive, n=negative,
// d=bad_quality; direction is the image-frame fast-phase direction.
// Generated mechanically from metrics.json; do not hand-edit.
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

// Non-OKN device baseline records (healthy / baseline takes).
const List<String> deviceNegStamps = [
  '1795568287901',
  '1795568478689',
  '1795586936950',
  '1795590948205',
  '1795590998805',
  '1795597703030',
];

bool _isSuspected(Map<String, dynamic> v) =>
    v['combined'] == 'suspectedNystagmus';

void main() {
  test('leg1 real OKN corpus', () {
    final dir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    final items = <Map<String, dynamic>>[];
    var v3Det = 0, v4Det = 0;
    for (final s in oknStamps) {
      final path = '$dir/$s.wave.json';
      final frames = _loadWaveSeries(path);
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final rec = {
        'id': s,
        'nFrames': frames.length,
        'stored': _storedWave(path),
        ..._bothMap(r3, r4),
      };
      if (_isSuspected(rec['v3'])) v3Det++;
      if (_isSuspected(rec['v4'])) v4Det++;
      items.add(rec);
      // ignore: avoid_print
      print('LEG1 ${_oneLine(s, rec)}');
    }
    final doc = {
      'leg': 'leg1_okn',
      'n': items.length,
      'v3Detected': v3Det,
      'v4Detected': v4Det,
      'v3BaselineExpected': 0,
      'items': items,
    };
    _writeLeg('leg1_okn', doc);
    // ignore: avoid_print
    print('LEG1_SUMMARY v3=$v3Det/10 v4=$v4Det/10 (v3 baseline 0/10)');
    expect(v3Det, 0, reason: 'v3 must reproduce frozen baseline 0/10 OKN');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg2 device healthy negatives', () {
    final corpusDir =
        '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    final deviceDir =
        '$_dataRoot/v4_backtest/inputs/okn/device_takes_2026-11-25';
    final items = <Map<String, dynamic>>[];
    var v3Fp = 0, v4Fp = 0;
    for (final s in deviceNegStamps) {
      // Prefer the device_takes copy; fall back to corpus8
      // (1795586936950 has no .wave.json in device_takes).
      final inDevice = File('$deviceDir/$s.wave.json').existsSync();
      final path = inDevice
          ? '$deviceDir/$s.wave.json'
          : '$corpusDir/$s.wave.json';
      final frames = _loadWaveSeries(path);
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final rec = {
        'id': s,
        'sourceFile': path,
        'nFrames': frames.length,
        'stored': _storedWave(path),
        ..._bothMap(r3, r4),
      };
      if (_isSuspected(rec['v3'])) v3Fp++;
      if (_isSuspected(rec['v4'])) v4Fp++;
      items.add(rec);
      // ignore: avoid_print
      print('LEG2 ${_oneLine(s, rec)}');
    }
    final doc = {
      'leg': 'leg2_device_negatives',
      'n': items.length,
      'checkedStamps': deviceNegStamps,
      'v3FalsePositives': v3Fp,
      'v4FalsePositives': v4Fp,
      'v3BaselineExpected': 0,
      'items': items,
    };
    _writeLeg('leg2_device_negatives', doc);
    // ignore: avoid_print
    print('LEG2_SUMMARY v3FP=$v3Fp/${items.length} v4FP=$v4Fp/${items.length}');
    expect(v3Fp, 0, reason: 'v3 must stay clean on device negatives');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg3 step12 end-to-end synthetic series', () {
    final dir = '$_dataRoot/replay/out_step12/frames';
    final items = <Map<String, dynamic>>[];
    final byFreq = <double, Map<String, int>>{};
    var v3Std = 0, v4Std = 0, v3StdTotal = 0;
    var v3DegNys = 0, v4DegNys = 0, v3DegNysTotal = 0;
    var v3NegFp = 0, v4NegFp = 0, v3NegTotal = 0;
    var v3DegFixFp = 0, v4DegFixFp = 0;
    var v3DirOk = 0, v4DirOk = 0;
    for (final id in step12Truth.keys) {
      final t = step12Truth[id]!;
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final rec = {
        'id': id,
        'category': t.$1,
        'freqHz': t.$2,
        'truthDir': t.$3,
        'nFrames': frames.length,
        ..._bothMap(r3, r4),
      };
      items.add(rec);
      // ignore: avoid_print
      print('LEG3 ${_oneLine(id, rec)}');
      if (t.$1 == 'p') {
        v3StdTotal++;
        byFreq.putIfAbsent(t.$2, () => {'total': 0, 'v3': 0, 'v4': 0});
        byFreq[t.$2]!['total'] = byFreq[t.$2]!['total']! + 1;
        if (_isSuspected(rec['v3'])) {
          v3Std++;
          byFreq[t.$2]!['v3'] = byFreq[t.$2]!['v3']! + 1;
          if ((rec['v3'] as Map)['h']['dir'] == t.$3) v3DirOk++;
        }
        if (_isSuspected(rec['v4'])) {
          v4Std++;
          byFreq[t.$2]!['v4'] = byFreq[t.$2]!['v4']! + 1;
          if ((rec['v4'] as Map)['h']['dir'] == t.$3) v4DirOk++;
        }
      } else if (t.$1 == 'n') {
        v3NegTotal++;
        if (_isSuspected(rec['v3'])) v3NegFp++;
        if (_isSuspected(rec['v4'])) v4NegFp++;
      } else {
        // bad_quality: kind nystagmus vs fixation split by freq>0
        if (t.$2 > 0) {
          v3DegNysTotal++;
          if (_isSuspected(rec['v3'])) v3DegNys++;
          if (_isSuspected(rec['v4'])) v4DegNys++;
        } else {
          if (_isSuspected(rec['v3'])) v3DegFixFp++;
          if (_isSuspected(rec['v4'])) v4DegFixFp++;
        }
      }
    }
    final doc = {
      'leg': 'leg3_step12',
      'n': items.length,
      'v3Standard': v3Std,
      'v4Standard': v4Std,
      'v3StandardTotal': v3StdTotal,
      'v3StandardByFreq': byFreq.map((k, v) =>
          MapEntry(k.toString(), {'detectedV3': v['v3'], 'detectedV4': v['v4'], 'total': v['total']})),
      'v3DirectionCorrect': v3DirOk,
      'v4DirectionCorrect': v4DirOk,
      'v3DegradedNys': v3DegNys,
      'v4DegradedNys': v4DegNys,
      'v3DegradedNysTotal': v3DegNysTotal,
      'v3NegativesFp': v3NegFp,
      'v4NegativesFp': v4NegFp,
      'v3NegativesTotal': v3NegTotal,
      'v3DegradedFixationFp': v3DegFixFp,
      'v4DegradedFixationFp': v4DegFixFp,
      'v3BaselineExpected': {
        'standard': 10,
        'standardTotal': 32,
        'degradedNysRaw': 3,
        'degradedNysTotal': 4,
        'negativesFp': 0,
        'direction': 10,
      },
      'items': items,
    };
    _writeLeg('leg3_step12', doc);
    // ignore: avoid_print
    print('LEG3_SUMMARY v3Std=$v3Std/32 v4Std=$v4Std/32 '
        'v3DegNys=$v3DegNys/4 v4DegNys=$v4DegNys/4 '
        'v3NegFp=$v3NegFp/9 v4NegFp=$v4NegFp/9 '
        'v3Dir=$v3DirOk/10 v4Dir=$v4DirOk/$v4Std');
    expect(v3Std, 10, reason: 'v3 must reproduce 10/32 standard');
    expect(v3DegNys, 3, reason: 'v3 detector-level degraded-nys raw is 3/4');
    expect(v3NegFp, 0, reason: 'v3 must stay clean on 9 negatives');
    expect(v3DirOk, 10, reason: 'v3 direction 10/10 among detected');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg4 polanco clinical segments', () {
    final candidates = [
      '$_dataRoot/polanco_out_20261130/frames',
      '$_dataRoot/v4_backtest/inputs/validation/polanco_2026-11-30/replay_out/frames',
      '$_dataRoot/validation/polanco_2026-11-30/replay_out/frames',
    ];
    String? dir;
    for (final c in candidates) {
      if (File('$c/POL_S1.frames.json').existsSync()) {
        dir = c;
        break;
      }
    }
    if (dir == null) {
      fail('Polanco frames not found under any candidate dir');
    }
    final items = <Map<String, dynamic>>[];
    for (final id in ['POL_S1', 'POL_S2']) {
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final rec = {
        'id': id,
        'framesDir': dir,
        'nFrames': frames.length,
        ..._bothMap(r3, r4),
      };
      items.add(rec);
      // ignore: avoid_print
      print('LEG4 ${_oneLine(id, rec)}');
    }
    final v3AllNotSeen = items.every(
        (it) => (it['v3'] as Map)['combined'] == 'notSeen');
    final v3AllZeroBeats = items.every((it) =>
        ((it['v3'] as Map)['h'] as Map)['beats'] == 0 &&
        ((it['v3'] as Map)['v'] as Map)['beats'] == 0);
    final doc = {
      'leg': 'leg4_polanco',
      'n': items.length,
      'v3AllNotSeen': v3AllNotSeen,
      'v3AllZeroBeats': v3AllZeroBeats,
      'v3BaselineExpected': {'tri': 'notSeen', 'beats': 0},
      'items': items,
    };
    _writeLeg('leg4_polanco', doc);
    // ignore: avoid_print
    print('LEG4_SUMMARY v3AllNotSeen=$v3AllNotSeen v3AllZeroBeats=$v3AllZeroBeats');
    expect(v3AllNotSeen, isTrue,
        reason: 'v3 must reproduce notSeen on both Polanco segments');
    expect(v3AllZeroBeats, isTrue,
        reason: 'v3 must reproduce 0 beats on both Polanco segments');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg5 round4 eye-frontend calibration series', () {
    final dir = '$_dataRoot/v4_backtest/inputs/b2';
    final items = <Map<String, dynamic>>[];
    var v3Std = 0, v4Std = 0, v3StdTotal = 0;
    var v3NegFp = 0, v4NegFp = 0, v3NegTotal = 0;
    var v3Deg = 0, v4Deg = 0, v3DegTotal = 0;
    var v3DirOk = 0, v4DirOk = 0;
    for (final id in step12Truth.keys) {
      final t = step12Truth[id]!;
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final rec = {
        'id': id,
        'category': t.$1,
        'freqHz': t.$2,
        'truthDir': t.$3,
        'nFrames': frames.length,
        ..._bothMap(r3, r4),
      };
      items.add(rec);
      // ignore: avoid_print
      print('LEG5 ${_oneLine(id, rec)}');
      if (t.$1 == 'p') {
        v3StdTotal++;
        if (_isSuspected(rec['v3'])) {
          v3Std++;
          if ((rec['v3'] as Map)['h']['dir'] == t.$3) v3DirOk++;
        }
        if (_isSuspected(rec['v4'])) {
          v4Std++;
          if ((rec['v4'] as Map)['h']['dir'] == t.$3) v4DirOk++;
        }
      } else if (t.$1 == 'n') {
        v3NegTotal++;
        if (_isSuspected(rec['v3'])) v3NegFp++;
        if (_isSuspected(rec['v4'])) v4NegFp++;
      } else {
        v3DegTotal++;
        if (_isSuspected(rec['v3'])) v3Deg++;
        if (_isSuspected(rec['v4'])) v4Deg++;
      }
    }
    final doc = {
      'leg': 'leg5_eye_frontend',
      'n': items.length,
      'v3Standard': v3Std,
      'v4Standard': v4Std,
      'v3StandardTotal': v3StdTotal,
      'v3DirectionCorrect': v3DirOk,
      'v4DirectionCorrect': v4DirOk,
      'v3NegativesFp': v3NegFp,
      'v4NegativesFp': v4NegFp,
      'v3NegativesTotal': v3NegTotal,
      'v3Degraded': v3Deg,
      'v4Degraded': v4Deg,
      'v3DegradedTotal': v3DegTotal,
      'v3BaselineExpected': {
        'standard': 0,
        'standardTotal': 32,
        'negativesFp': 0,
        'degraded': 0,
      },
      'items': items,
    };
    _writeLeg('leg5_eye_frontend', doc);
    // ignore: avoid_print
    print('LEG5_SUMMARY v3Std=$v3Std/32 v4Std=$v4Std/32 '
        'v3NegFp=$v3NegFp/9 v4NegFp=$v4NegFp/9 '
        'v3Deg=$v3Deg/7 v4Deg=$v4Deg/7');
    expect(v3Std, 0,
        reason: 'v3 must reproduce the frozen calibration 0/32 '
            '(Dart detector on the frontend series)');
    expect(v3NegFp, 0, reason: 'v3 must stay clean on 9 negatives');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg6 synthetic grid negatives and envelope regression', () {
    // Generator copied verbatim from test/audit_grid_test.dart
    // (commit d48aadb, audit round 2026-11-21) so inputs are identical.
    final rows = <Map<String, dynamic>>[];
    int envTotal = 0, envV3 = 0, envV4 = 0;
    int envDirTotalV3 = 0, envDirOkV3 = 0, envDirTotalV4 = 0, envDirOkV4 = 0;
    int dirTotalV3 = 0, dirOkV3 = 0, dirTotalV4 = 0, dirOkV4 = 0;
    int negTotal = 0, negFpV3 = 0, negFpV4 = 0;

    void runCell(String kind, double freq, double exc, int sign, String axis,
        double sigma, double fps, int seed, List<FrameLandmarks> frames,
        String? truthDir) {
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final a3 = axis == 'H' ? r3.horizontal : r3.vertical;
      final a4 = axis == 'H' ? r4.horizontal : r4.vertical;
      final det3 = a3.triState == TriState.suspectedNystagmus;
      final det4 = a4.triState == TriState.suspectedNystagmus;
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
        'v3tri': a3.triState.name,
        'v3combined': r3.combined.name,
        'v3beats': a3.beatCount,
        'v3dir': a3.fastPhaseDirection,
        'v4tri': a4.triState.name,
        'v4combined': r4.combined.name,
        'v4beats': a4.beatCount,
        'v4dir': a4.fastPhaseDirection,
      });
      if (kind == 'nys' && sigma <= 0.03 && freq >= 0.5 && freq <= 5.0 && exc >= 0.05) {
        envTotal++;
        if (det3) {
          envV3++;
          envDirTotalV3++;
          if (a3.fastPhaseDirection == truthDir) envDirOkV3++;
        }
        if (det4) {
          envV4++;
          envDirTotalV4++;
          if (a4.fastPhaseDirection == truthDir) envDirOkV4++;
        }
      }
      if (truthDir != null) {
        if (det3) {
          dirTotalV3++;
          if (a3.fastPhaseDirection == truthDir) dirOkV3++;
        }
        if (det4) {
          dirTotalV4++;
          if (a4.fastPhaseDirection == truthDir) dirOkV4++;
        }
      }
      if (kind.startsWith('neg_')) {
        negTotal++;
        if (r3.combined == TriState.suspectedNystagmus) negFpV3++;
        if (r4.combined == TriState.suspectedNystagmus) negFpV4++;
      }
    }

    // ---- main H grid ----
    for (final sigma in [0.01, 0.03, 0.10]) {
      for (final freq in [0.5, 1.0, 2.0, 3.0, 3.5, 4.0, 5.0, 6.0]) {
        for (final exc in [0.03, 0.05, 0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = _synth(
                dispH: _saw(freq, exc, sign), sigmaUnits: sigma);
            runCell('nys', freq, exc, sign, 'H', sigma, 20, 7, frames,
                sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    // ---- V subset ----
    for (final sigma in [0.01, 0.03]) {
      for (final freq in [1.0, 2.0, 3.5, 5.0]) {
        for (final exc in [0.05, 0.12]) {
          for (final sign in [1, -1]) {
            final frames = _synth(
                dispH: (_) => 0,
                dispV: _saw(freq, exc, sign),
                sigmaUnits: sigma);
            runCell('nysV', freq, exc, sign, 'V', sigma, 20, 7, frames,
                sign > 0 ? 'up' : 'down');
          }
        }
      }
    }
    // ---- fps30 subset ----
    for (final sigma in [0.01, 0.03]) {
      for (final freq in [3.0, 3.5, 4.0, 5.0, 6.0]) {
        for (final exc in [0.05, 0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = _synth(
                dispH: _saw(freq, exc, sign), sigmaUnits: sigma, fps: 30);
            runCell('nys30', freq, exc, sign, 'H', sigma, 30, 7, frames,
                sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    // ---- compressed subset (0.35x amplitude) ----
    for (final sigma in [0.03, 0.10]) {
      for (final freq in [1.0, 2.0, 3.5, 5.0]) {
        for (final drawn in [0.08, 0.12, 0.20]) {
          for (final sign in [1, -1]) {
            final frames = _synth(
                dispH: _saw(freq, drawn * 0.35, sign), sigmaUnits: sigma);
            runCell('nysComp', freq, drawn, sign, 'H', sigma, 20, 7,
                frames, sign > 0 ? 'left' : 'right');
          }
        }
      }
    }
    // ---- negatives ----
    final negDefs = <String, List<FrameLandmarks> Function(double, int)>{
      'fixation': (s, seed) => _synth(dispH: (_) => 0, sigmaUnits: s, seed: seed),
      'blinkHeavy': (s, seed) => _synth(
          dispH: (_) => 0, sigmaUnits: s, seed: seed, blinkRatePerSec: 0.8),
      'saccades': (s, seed) {
        final rnd = math.Random(seed);
        final steps = <(double, double)>[];
        var level = 0.0;
        for (var t = 1.5; t < 14; t += 1.5 + rnd.nextDouble()) {
          level = (rnd.nextDouble() - 0.5) * 0.3;
          steps.add((t, level));
        }
        return _synth(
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
      'pursuit03': (s, seed) => _synth(
          dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.3 * t),
          sigmaUnits: s,
          seed: seed),
      'pursuit06': (s, seed) => _synth(
          dispH: (t) => 0.10 * math.sin(2 * math.pi * 0.6 * t),
          sigmaUnits: s,
          seed: seed),
      'headSway': (s, seed) => _synth(
          dispH: (t) => 0.08 * math.sin(2 * math.pi * 0.15 * t),
          sigmaUnits: s,
          seed: seed),
      'headDrift': (s, seed) => _synth(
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

    final doc = {
      'leg': 'leg6_grid',
      'nCells': rows.length,
      'envelopeTotal': envTotal,
      'envelopeV3': envV3,
      'envelopeV4': envV4,
      'envelopeDirV3': '$envDirOkV3/$envDirTotalV3',
      'envelopeDirV4': '$envDirOkV4/$envDirTotalV4',
      'wholeGridDirV3': '$dirOkV3/$dirTotalV3',
      'wholeGridDirV4': '$dirOkV4/$dirTotalV4',
      'negativesTotal': negTotal,
      'negativesFpV3': negFpV3,
      'negativesFpV4': negFpV4,
      'v3BaselineExpected': {
        'envelope': 108,
        'envelopeTotal': 112,
        'envelopeDir': '108/108',
        'wholeGridDir': '256/259',
        'negativesFp': 0,
      },
      'rows': rows,
    };
    _writeLeg('leg6_grid', doc);
    // ignore: avoid_print
    print('LEG6_SUMMARY cells=${rows.length} '
        'env v3=$envV3/$envTotal v4=$envV4/$envTotal '
        'envDir v3=$envDirOkV3/$envDirTotalV3 v4=$envDirOkV4/$envDirTotalV4 '
        'wholeDir v3=$dirOkV3/$dirTotalV3 v4=$dirOkV4/$dirTotalV4 '
        'negFp v3=$negFpV3/$negTotal v4=$negFpV4/$negTotal');
    expect(rows.length, 442, reason: 'grid must have 442 cells');
    expect(envTotal, 112, reason: 'envelope subset must be 112 cells');
    expect(envV3, 108, reason: 'v3 must reproduce envelope 108/112');
    expect('$envDirOkV3/$envDirTotalV3', '108/108',
        reason: 'v3 must reproduce envelope direction 108/108');
    expect('$dirOkV3/$dirTotalV3', '256/259',
        reason: 'v3 must reproduce whole-grid direction 256/259');
    expect(negFpV3, 0, reason: 'v3 must reproduce 0/42 negatives');
  }, timeout: const Timeout(Duration(minutes: 30)));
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
