// Offline v3-vs-v4-vs-v4.1d detector comparison (v4 iteration, Step 3d).
// v4.1d variants: v41off (all toggles off == v4 code paths), v41b1b2
// (+B1+B2fix+conc hard gate), v41full (+A2fix).
// Step 3 (v4.1) numbers are frozen in v4_1_jsons/ + v4_1_backtest_2026-12-01.md;
// Step 3b (v4.1b) numbers are frozen in v4_1b_jsons/ +
// v4_1b_backtest_2026-12-02.md; Step 3c (v4.1c) numbers are frozen in
// v4_1c_jsons/ + v4_1c_backtest_2026-12-02.md; this file was extended in
// place for Step 3d (arms unchanged: v41off / v41b1b2 / v41full).
// The v4.1b/v4.1c comparison columns take the frozen v4_1b_jsons/ and
// v4_1c_jsons/ values — v4.1b/v4.1c code is NOT re-run.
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
import 'package:dizzy_today/iris_waveform_v4_1.dart';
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

Map<String, dynamic> _v41ResultMap(WaveformResultV41 r) => {
      'combined': _triName(r.combined),
      'h': _axisMap(r.horizontal),
      'v': _axisMap(r.vertical),
      'chH': r.channelH,
      'chV': r.channelV,
    };

/// Runs the three v4.1d ablation arms on the same frames.
Map<String, Map<String, dynamic>> _runV41(List<FrameLandmarks> frames) {
  const cfgs = {
    'v41off': V41Config.v4Equivalent,
    'v41b1b2': V41Config.b1b2Only,
    'v41full': V41Config.full,
  };
  final out = <String, Map<String, dynamic>>{};
  cfgs.forEach((name, cfg) {
    out[name] = _v41ResultMap(analyzeIrisSeriesV41(frames, cfg));
  });
  return out;
}

/// Same, capturing irisV41Debug lines into [lines].
Map<String, Map<String, dynamic>> _runV41Debug(
    List<FrameLandmarks> frames, List<String> lines) {
  final saved = irisV41Debug;
  irisV41Debug = (line) => lines.add(line);
  try {
    return _runV41(frames);
  } finally {
    irisV41Debug = saved;
  }
}

Map<String, dynamic> _allMap(dynamic v3, dynamic v4,
        Map<String, Map<String, dynamic>> v41) =>
    {..._bothMap(v3, v4), ...v41};

/// v41off must reproduce v4 exactly (same code paths): combined verdict,
/// per-axis tri/beats/dir.
bool _v41OffEqualsV4(
    Map<String, dynamic> v4m, Map<String, dynamic> offm) {
  if (v4m['combined'] != offm['combined']) return false;
  for (final ax in ['h', 'v']) {
    final a = v4m[ax] as Map<String, dynamic>;
    final b = offm[ax] as Map<String, dynamic>;
    if (a['tri'] != b['tri'] ||
        a['beats'] != b['beats'] ||
        a['dir'] != b['dir']) return false;
  }
  return true;
}

const List<String> _variants = [
  'v3',
  'v4',
  'v41off',
  'v41b1b2',
  'v41full',
];

/// Counts, per variant, the items whose variant map satisfies [pred].
Map<String, int> _countByVariant(List<Map<String, dynamic>> items,
    bool Function(Map<String, dynamic>) pred) {
  final out = <String, int>{};
  for (final v in _variants) {
    out[v] =
        items.where((rec) => pred(rec[v] as Map<String, dynamic>)).length;
  }
  return out;
}

/// Items where v41off (all toggles off) differs from v4. Must be 0.
int _equivMismatches(List<Map<String, dynamic>> items) {
  var n = 0;
  for (final rec in items) {
    if (!_v41OffEqualsV4(rec['v4'] as Map<String, dynamic>,
        rec['v41off'] as Map<String, dynamic>)) {
      n++;
    }
  }
  return n;
}

/// Direction-correct counts per variant among detected standard items
/// (H-axis direction must equal the item's truthDir).
Map<String, int> _dirOkByVariant(List<Map<String, dynamic>> items) {
  final out = <String, int>{};
  for (final v in _variants) {
    var n = 0;
    for (final rec in items) {
      final vm = rec[v] as Map<String, dynamic>;
      if (vm['combined'] == 'suspectedNystagmus' &&
          (vm['h'] as Map)['dir'] == rec['truthDir']) n++;
    }
    out[v] = n;
  }
  return out;
}

/// Standard-positive detections per frequency for one variant.
Map<String, int> _countStdByFreq(
    List<Map<String, dynamic>> items, String variant) {
  final out = <String, int>{};
  for (final rec in items) {
    if (rec['category'] != 'p') continue;
    final key = (rec['freqHz'] as double).toString();
    out.putIfAbsent(key, () => 0);
    if ((rec[variant] as Map)['combined'] == 'suspectedNystagmus') {
      out[key] = out[key]! + 1;
    }
  }
  return out;
}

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
      final dbg = <String>[];
      final r41 = _runV41Debug(frames, dbg);
      final rec = {
        'id': s,
        'nFrames': frames.length,
        'stored': _storedWave(path),
        'debug41': dbg,
        ..._allMap(r3, r4, r41),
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
      'detectedByVariant': _countByVariant(items, _isSuspected),
      'v41OffVsV4Mismatches': _equivMismatches(items),
      'v3BaselineExpected': 0,
      'items': items,
    };
    _writeLeg('leg1_okn', doc);
    // ignore: avoid_print
    print('LEG1_SUMMARY v3=$v3Det/10 v4=$v4Det/10 '
        'byVariant=${_countByVariant(items, _isSuspected)} '
        'equivMismatch=${_equivMismatches(items)} (v3 baseline 0/10)');
    expect(v3Det, 0, reason: 'v3 must reproduce frozen baseline 0/10 OKN');
    expect(_equivMismatches(items), 0,
        reason: 'v41off must reproduce v4 exactly on OKN');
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
      final r41 = _runV41(frames);
      final rec = {
        'id': s,
        'sourceFile': path,
        'nFrames': frames.length,
        'stored': _storedWave(path),
        ..._allMap(r3, r4, r41),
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
      'falsePositivesByVariant': _countByVariant(items, _isSuspected),
      'v41OffVsV4Mismatches': _equivMismatches(items),
      'v3BaselineExpected': 0,
      'items': items,
    };
    _writeLeg('leg2_device_negatives', doc);
    // ignore: avoid_print
    print('LEG2_SUMMARY v3FP=$v3Fp/${items.length} v4FP=$v4Fp/${items.length} '
        'byVariant=${_countByVariant(items, _isSuspected)} '
        'equivMismatch=${_equivMismatches(items)}');
    expect(v3Fp, 0, reason: 'v3 must stay clean on device negatives');
    expect(_equivMismatches(items), 0,
        reason: 'v41off must reproduce v4 exactly on device negatives');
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
      final r41 = _runV41(frames);
      final rec = {
        'id': id,
        'category': t.$1,
        'freqHz': t.$2,
        'truthDir': t.$3,
        'nFrames': frames.length,
        ..._allMap(r3, r4, r41),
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
      'standardByVariant':
          _countByVariant(items.where((r) => r['category'] == 'p').toList(), _isSuspected),
      'negFpByVariant':
          _countByVariant(items.where((r) => r['category'] == 'n').toList(), _isSuspected),
      'degNysByVariant': _countByVariant(
          items.where((r) => r['category'] == 'd' && (r['freqHz'] as double) > 0).toList(),
          _isSuspected),
      'degFixFpByVariant': _countByVariant(
          items.where((r) => r['category'] == 'd' && (r['freqHz'] as double) == 0).toList(),
          _isSuspected),
      'dirOkByVariant': _dirOkByVariant(
          items.where((r) => r['category'] == 'p').toList()),
      'v41OffVsV4Mismatches': _equivMismatches(items),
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
        'v3Dir=$v3DirOk/10 v4Dir=$v4DirOk/$v4Std '
        'equivMismatch=${_equivMismatches(items)}');
    expect(v3Std, 10, reason: 'v3 must reproduce 10/32 standard');
    expect(v3DegNys, 3, reason: 'v3 detector-level degraded-nys raw is 3/4');
    expect(v3NegFp, 0, reason: 'v3 must stay clean on 9 negatives');
    expect(v3DirOk, 10, reason: 'v3 direction 10/10 among detected');
    expect(_equivMismatches(items), 0,
        reason: 'v41off must reproduce v4 exactly on step-12');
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
      final dbg = <String>[];
      final r41 = _runV41Debug(frames, dbg);
      final rec = {
        'id': id,
        'framesDir': dir,
        'nFrames': frames.length,
        'debug41': dbg,
        ..._allMap(r3, r4, r41),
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
      'detectedByVariant': _countByVariant(items, _isSuspected),
      'v41OffVsV4Mismatches': _equivMismatches(items),
      'v3BaselineExpected': {'tri': 'notSeen', 'beats': 0},
      'items': items,
    };
    _writeLeg('leg4_polanco', doc);
    // ignore: avoid_print
    print('LEG4_SUMMARY v3AllNotSeen=$v3AllNotSeen v3AllZeroBeats=$v3AllZeroBeats '
        'byVariant=${_countByVariant(items, _isSuspected)} '
        'equivMismatch=${_equivMismatches(items)}');
    expect(v3AllNotSeen, isTrue,
        reason: 'v3 must reproduce notSeen on both Polanco segments');
    expect(v3AllZeroBeats, isTrue,
        reason: 'v3 must reproduce 0 beats on both Polanco segments');
    expect(_equivMismatches(items), 0,
        reason: 'v41off must reproduce v4 exactly on Polanco');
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
      final r41 = _runV41(frames);
      final rec = {
        'id': id,
        'category': t.$1,
        'freqHz': t.$2,
        'truthDir': t.$3,
        'nFrames': frames.length,
        ..._allMap(r3, r4, r41),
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
      'standardByVariant':
          _countByVariant(items.where((r) => r['category'] == 'p').toList(), _isSuspected),
      'standardByFreqV41Full': _countStdByFreq(
          items, 'v41full'),
      'negFpByVariant':
          _countByVariant(items.where((r) => r['category'] == 'n').toList(), _isSuspected),
      'degByVariant':
          _countByVariant(items.where((r) => r['category'] == 'd').toList(), _isSuspected),
      'dirOkByVariant': _dirOkByVariant(
          items.where((r) => r['category'] == 'p').toList()),
      'v41OffVsV4Mismatches': _equivMismatches(items),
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
        'v3Deg=$v3Deg/7 v4Deg=$v4Deg/7 '
        'equivMismatch=${_equivMismatches(items)}');
    expect(v3Std, 0,
        reason: 'v3 must reproduce the frozen calibration 0/32 '
            '(Dart detector on the frontend series)');
    expect(v3NegFp, 0, reason: 'v3 must stay clean on 9 negatives');
    expect(_equivMismatches(items), 0,
        reason: 'v41off must reproduce v4 exactly on the frontend series');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg6 synthetic grid negatives and envelope regression', () {
    // Generator copied verbatim from test/audit_grid_test.dart
    // (commit d48aadb, audit round 2026-11-21) so inputs are identical.
    final rows = <Map<String, dynamic>>[];
    int envTotal = 0;
    // Per-variant tallies (keys: v3, v4, v41off, v41b1b2, v41full).
    final envDet = <String, int>{for (final v in _variants) v: 0};
    final envDirOk = <String, int>{for (final v in _variants) v: 0};
    final envDirTot = <String, int>{for (final v in _variants) v: 0};
    final dirOk = <String, int>{for (final v in _variants) v: 0};
    final dirTot = <String, int>{for (final v in _variants) v: 0};
    final negFp = <String, int>{for (final v in _variants) v: 0};
    // Negative kind -> {'total': n, 'fp': {variant: n}}.
    final negByType = <String, Map<String, dynamic>>{};
    int negTotal = 0;
    int equivMismatch = 0;
    // Envelope detection by frequency (nys kind only), per variant.
    final envByFreq = <String, Map<String, int>>{};

    void runCell(String kind, double freq, double exc, int sign, String axis,
        double sigma, double fps, int seed, List<FrameLandmarks> frames,
        String? truthDir) {
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final r41 = _runV41(frames);
      final axisMaps = <String, Map<String, dynamic>>{
        'v3': _axisMap(axis == 'H' ? r3.horizontal : r3.vertical),
        'v4': _axisMap(axis == 'H' ? r4.horizontal : r4.vertical),
        for (final e in r41.entries)
          e.key: e.value[axis == 'H' ? 'h' : 'v'] as Map<String, dynamic>,
      };
      final combinedMaps = <String, String>{
        'v3': r3.combined.name,
        'v4': r4.combined.name,
        for (final e in r41.entries) e.key: e.value['combined'] as String,
      };
      final row = <String, dynamic>{
        'kind': kind,
        'freq': freq,
        'exc': exc,
        'sign': sign,
        'axis': axis,
        'sigma': sigma,
        'fps': fps,
        'seed': seed,
        'truthDir': truthDir,
      };
      for (final v in _variants) {
        final am = axisMaps[v]!;
        row['${v}tri'] = am['tri'];
        row['${v}combined'] = combinedMaps[v];
        row['${v}beats'] = am['beats'];
        row['${v}dir'] = am['dir'];
      }
      // v4.1d triggering channel on the analysed axis.
      row['v41fullCh'] = axis == 'H'
          ? (r41['v41full']!['chH'] as String)
          : (r41['v41full']!['chV'] as String);
      row['v41b1b2Ch'] = axis == 'H'
          ? (r41['v41b1b2']!['chH'] as String)
          : (r41['v41b1b2']!['chV'] as String);
      // Negative cells: keep the v4.1d debug lines (A1/A2/B/fallback) so
      // any new false positive can be traced to its triggering channel
      // and failed guardrail without re-running the grid. (The v4.1b
      // B_v41 sineBlock lines are gone: the sine block was replaced by
      // the conc hard gate in v4.1c. The A1 line now also records
      // highNoiseGate: under the v4.1d gate a segment may show
      // suspectedA1=true yet produce no A1 verdict — the gate suppresses
      // it and routing falls through to Channel B.)
      if (kind.startsWith('neg_')) {
        final dbgLines = <String>[];
        _runV41Debug(frames, dbgLines);
        row['debug41'] = dbgLines;
      }
      rows.add(row);
      // v41off must reproduce v4 exactly on this cell.
      if (!_v41OffEqualsV4(
          {'combined': combinedMaps['v4'], 'h': _axisMap(r4.horizontal), 'v': _axisMap(r4.vertical)},
          {'combined': combinedMaps['v41off'], 'h': r41['v41off']!['h'], 'v': r41['v41off']!['v']})) {
        equivMismatch++;
      }
      final isEnv = kind == 'nys' &&
          sigma <= 0.03 &&
          freq >= 0.5 &&
          freq <= 5.0 &&
          exc >= 0.05;
      if (isEnv) {
        envTotal++;
        envByFreq.putIfAbsent(freq.toString(),
            () => {for (final v in _variants) v: 0}..['total'] = 0);
        envByFreq[freq.toString()]!['total'] =
            envByFreq[freq.toString()]!['total']! + 1;
      }
      for (final v in _variants) {
        final det = axisMaps[v]!['tri'] == 'suspectedNystagmus';
        if (isEnv && det) {
          envDet[v] = envDet[v]! + 1;
          envByFreq[freq.toString()]![v] =
              envByFreq[freq.toString()]![v]! + 1;
          envDirTot[v] = envDirTot[v]! + 1;
          if (axisMaps[v]!['dir'] == truthDir) envDirOk[v] = envDirOk[v]! + 1;
        }
        if (truthDir != null && det) {
          dirTot[v] = dirTot[v]! + 1;
          if (axisMaps[v]!['dir'] == truthDir) dirOk[v] = dirOk[v]! + 1;
        }
      }
      if (kind.startsWith('neg_')) {
        negTotal++;
        negByType.putIfAbsent(kind, () => {
              'total': 0,
              'fp': {for (final v in _variants) v: 0},
            });
        negByType[kind]!['total'] = (negByType[kind]!['total'] as int) + 1;
        for (final v in _variants) {
          if (combinedMaps[v] == 'suspectedNystagmus') {
            negFp[v] = negFp[v]! + 1;
            final fp = negByType[kind]!['fp'] as Map<String, int>;
            fp[v] = fp[v]! + 1;
          }
        }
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
      'envelopeByVariant': envDet,
      'envelopeByFreq': envByFreq,
      'envelopeDirOkByVariant': envDirOk,
      'envelopeDirTotByVariant': envDirTot,
      'wholeGridDirOkByVariant': dirOk,
      'wholeGridDirTotByVariant': dirTot,
      'negativesTotal': negTotal,
      'negativesFpByVariant': negFp,
      'negativesByType': negByType,
      'v41OffVsV4Mismatches': equivMismatch,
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
        'envByVariant=$envDet/$envTotal '
        'envDirOk=$envDirOk envDirTot=$envDirTot '
        'wholeDirOk=$dirOk wholeDirTot=$dirTot '
        'negFp=$negFp/$negTotal equivMismatch=$equivMismatch');
    expect(rows.length, 442, reason: 'grid must have 442 cells');
    expect(envTotal, 112, reason: 'envelope subset must be 112 cells');
    expect(envDet['v3'], 108, reason: 'v3 must reproduce envelope 108/112');
    expect('${envDirOk['v3']}/${envDirTot['v3']}', '108/108',
        reason: 'v3 must reproduce envelope direction 108/108');
    expect('${dirOk['v3']}/${dirTot['v3']}', '256/259',
        reason: 'v3 must reproduce whole-grid direction 256/259');
    expect(negFp['v3'], 0, reason: 'v3 must reproduce 0/42 negatives');
    expect(equivMismatch, 0,
        reason: 'v41off must reproduce v4 exactly on the grid');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('leg7 clinical public videos, detector level', () {
    // Detector level ONLY (frames as extracted by the replay pipeline).
    // Display-layer gates (insufficientData / lowFps) are capture-layer and
    // are NOT part of this comparison. Truth: target jerk nystagmus = the
    // 11 Tier A CR clips + RN01 + RN02 (13); off-target = RN03-RN06
    // (pendular x2, square-wave jerks, convergence-retraction).
    // CR-01 / CR-17 are NOT run (BMJ (c) exclusion, per the round-1 report).
    const moran = {
      'RN01_DownbeatNys_MORAN': ('target', 'down'),
      'RN02_VestibularNysFrenzelFace_MORAN': ('target', ''),
      'RN03_SpasmusNutans_MORAN': ('offtarget', ''),
      'RN04_CongenitalNys_MORAN': ('offtarget', ''),
      'RN05_SquareWaveJerks_MORAN': ('offtarget', ''),
      'RN06_ConvergenceRetractionNys_MORAN': ('offtarget', ''),
    };
    const tierA = [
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
    final items = <Map<String, dynamic>>[];
    for (final e in moran.entries) {
      final path =
          '$_dataRoot/realnys_out_20261130/frames/${e.key}.frames.json';
      final frames = _loadFramesFile(path);
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final dbg = <String>[];
      final r41 = _runV41Debug(frames, dbg);
      items.add({
        'id': e.key,
        'group': 'moran',
        'truth': e.value.$1,
        'truthDir': e.value.$2,
        'nFrames': frames.length,
        'debug41': dbg,
        ..._allMap(r3, r4, r41),
      });
      // ignore: avoid_print
      print('LEG7 ${_oneLine(e.key, items.last)}');
    }
    for (final id in tierA) {
      final path = '$_dataRoot/clinical_run/out/frames/$id.frames.json';
      final frames = _loadFramesFile(path);
      final r3 = analyzeIrisSeriesV3(frames);
      final r4 = analyzeIrisSeriesV4(frames);
      final dbg = <String>[];
      final r41 = _runV41Debug(frames, dbg);
      items.add({
        'id': id,
        'group': 'tierA',
        'truth': 'target',
        'truthDir': '',
        'nFrames': frames.length,
        'debug41': dbg,
        ..._allMap(r3, r4, r41),
      });
      // ignore: avoid_print
      print('LEG7 ${_oneLine(id, items.last)}');
    }
    final targetItems =
        items.where((r) => r['truth'] == 'target').toList();
    final doc = {
      'leg': 'leg7_clinical',
      'n': items.length,
      'nTarget': targetItems.length,
      'detectedTargetByVariant':
          _countByVariant(targetItems, _isSuspected),
      'detectedAllByVariant': _countByVariant(items, _isSuspected),
      'v41OffVsV4Mismatches': _equivMismatches(items),
      'v3BaselineNote':
          'display-layer frozen baseline is 0/13 suspected (capture-layer '
          'gates); detector-level v3 numbers here are the comparison base, '
          'not the frozen display numbers',
      'items': items,
    };
    _writeLeg('leg7_clinical', doc);
    // ignore: avoid_print
    print('LEG7_SUMMARY n=${items.length} target=${targetItems.length} '
        'detTarget=${_countByVariant(targetItems, _isSuspected)} '
        'detAll=${_countByVariant(items, _isSuspected)} '
        'equivMismatch=${_equivMismatches(items)}');
    expect(items.length, 17, reason: '6 Moran + 11 Tier A clips');
    expect(_equivMismatches(items), 0,
        reason: 'v41off must reproduce v4 exactly on clinical videos');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('b1 spot check: Channel B on f2p0 with Channel A skipped', () {
    // Verifies B1 preserves f2p0's true lag-10 peak and B2 fixes the r2x
    // false drop (acf[18]=0.039 at 2*lagStar vs acf[20]=0.248 at 2*bestLag).
    // Channel A would pass first on this item, so skipA forces the B path.
    final dir = '$_dataRoot/v4_backtest/inputs/b2';
    final frames =
        _loadFramesFile('$dir/pos_f2p0_ri_s20_a100.frames.json');
    final dbg = <String>[];
    final saved = irisV41Debug;
    irisV41Debug = (line) => dbg.add(line);
    late WaveformResultV41 rSkip;
    late WaveformResultV41 rFull;
    try {
      rSkip = analyzeIrisSeriesV41(
          frames, const V41Config(skipA: true));
      rFull = analyzeIrisSeriesV41(frames, V41Config.full);
    } finally {
      irisV41Debug = saved;
    }
    final doc = {
      'leg': 'b1_spot_f2p0',
      'id': 'pos_f2p0_ri_s20_a100',
      'nFrames': frames.length,
      'skipA': {
        'combined': _triName(rSkip.combined),
        'h': _axisMap(rSkip.horizontal),
        'v': _axisMap(rSkip.vertical),
        'chH': rSkip.channelH,
        'chV': rSkip.channelV,
      },
      'full': {
        'combined': _triName(rFull.combined),
        'h': _axisMap(rFull.horizontal),
        'v': _axisMap(rFull.vertical),
        'chH': rFull.channelH,
        'chV': rFull.channelV,
      },
      'debug41': dbg,
    };
    _writeLeg('b1_spot_f2p0', doc);
    // ignore: avoid_print
    print('B1_SPOT f2p0 skipA combined=${_triName(rSkip.combined)} '
        'h=${_axisMap(rSkip.horizontal)} chH=${rSkip.channelH}');
    // ignore: avoid_print
    print('B1_SPOT f2p0 full combined=${_triName(rFull.combined)} '
        'chH=${rFull.channelH}');
    for (final line in dbg) {
      // ignore: avoid_print
      print('B1_SPOT_DBG $line');
    }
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
