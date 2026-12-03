// Closing promotion regression (2026-12-03): v4.1d integrated into the
// production entry point analyzeCapture.
//
// WHAT IT PROVES: the INTEGRATED mainline path (analyzeCapture -> v4.1d,
// after the Phase 2 wiring) reproduces the Step 3d independent-experiment
// numbers EXACTLY, and the negative control group stays strictly 0/66.
// Assertions are on the RAW detector result (a.result == tri_raw), which
// is source-independent; the display mapping (displayTri / gateReason) is
// recorded per item as informational tallies, NOT asserted against v3
// (the detector changed by design; display follows raw through the
// unchanged gate tree).
//
// FROZEN EXPECTATIONS (Step 3d, v4_1d_jsons/leg*.json, v41full arm):
//   leg1 OKN 4/10, direction 4/4 consistent (anatomical, Step 4 mapping)
//   leg2 device negatives 0/6 FP
//   leg3 step-12 standard 11/32, direction 10/11, negatives 0/9 FP
//   leg4 Polanco 1/2 (POL_S1 H 51 beats right)
//   leg5 eye-frontend standard 17/32, direction 17/17, negatives 0/9 FP
//   leg6 grid envelope 111/112, direction 111/111, whole-grid 281/282,
//     negatives 0/42 FP, 442 cells
//   leg7 clinical targets 0/13 detected (v4.1d detector level)
//   NEGATIVE AGGREGATE 0/66 = 42 grid + 9 eye-frontend + 9 step-12 + 6 device
//
// GENERATORS / TRUTH MAPS copied verbatim from
// test/iris_v4_1_offline_eval_test.dart (which copied the grid generator
// from test/audit_grid_test.dart, commit d48aadb) so inputs are identical.
// Data root: env FM3_DATA_ROOT (default /root/fm3 if present).
// Results: one JSON per leg under env V4_CLOSING_OUT_DIR
// (default: closing_promotion_out in the test cwd) + printed SUMMARY lines.
// A failed assertion still leaves its leg JSON on disk (written first).

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:flutter_test/flutter_test.dart';

String get _dataRoot {
  final env = Platform.environment['FM3_DATA_ROOT'];
  if (env != null && env.isNotEmpty) return env;
  if (Directory('/root/fm3/v4_backtest').existsSync()) return '/root/fm3';
  return Directory.current.parent.path;
}

String get _outDir {
  final env = Platform.environment['V4_CLOSING_OUT_DIR'];
  return (env != null && env.isNotEmpty) ? env : 'closing_promotion_out';
}

void _writeLeg(String leg, Map<String, dynamic> doc) {
  Directory(_outDir).createSync(recursive: true);
  final f = File('$_outDir/$leg.json');
  f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(doc));
  // ignore: avoid_print
  print('WROTE ${f.path}');
}

List<FrameLandmarks> _loadFramesFile(String path) {
  final content = File(path).readAsStringSync();
  return framesFromJson(content);
}

List<FrameLandmarks> _loadWaveSeries(String path) {
  final doc = jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
  final series = doc['series'] as List;
  return framesFromJson(jsonEncode(series));
}

/// One integrated analyzeCapture run. Archived/offline frame lists are
/// labelled FrameSource.offlineFrames (Step 4 display-closure convention);
/// the raw detector result is source-independent.
Map<String, dynamic> _runCapture(String id, List<FrameLandmarks> frames) {
  final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
  Map<String, dynamic> axisMap(AxisVerdict v) => {
        'tri': v.triState.name,
        'beats': v.beatCount,
        'beatsHigh': v.beatCountHigh,
        'dir': v.fastPhaseDirection,
        'slowV': v.slowPhaseVelocity,
        'sigma': v.noiseSigmaU,
        'validFrac': v.validFraction,
      };
  return {
    'id': id,
    'nFrames': frames.length,
    'rawCombined': a.result.combined.name,
    'rawH': axisMap(a.result.horizontal),
    'rawV': axisMap(a.result.vertical),
    'displayTri': a.displayTri.name,
    'gateReason': a.gateReason,
    'fps': a.fps,
    'sigmaH': a.sigmaU,
    'sigmaV': a.sigmaUV,
  };
}

bool _isSuspected(Map<String, dynamic> rec) =>
    rec['rawCombined'] == 'suspectedNystagmus';

// ---- frozen truth: step-12 clips, from validation/scores/metrics.json ----
// value: (category, freqHz, direction); category p=positive, n=negative,
// d=bad_quality; direction is the image-frame fast-phase direction.
// Copied verbatim from test/iris_v4_1_offline_eval_test.dart.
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

const List<String> deviceNegStamps = [
  '1795568287901',
  '1795568478689',
  '1795586936950',
  '1795590948205',
  '1795590998805',
  '1795597703030',
];

// OKN anatomical fast-phase truth (Step 4, build28 mirror applied to the
// frozen recording-order sheet): stamp -> expected ANATOMICAL direction.
const Map<String, String> oknAnatomicalTruth = {
  '1795597736118': 'left',
  '1795694105582': 'left',
  '1795695071496': 'left',
  '1795695339969': 'right',
};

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

void main() {
  test('promo leg1 real OKN corpus via integrated analyzeCapture', () {
    final dir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    final items = <Map<String, dynamic>>[];
    var det = 0;
    var dirOk = 0;
    for (final s in oknStamps) {
      final frames = _loadWaveSeries('$dir/$s.wave.json');
      final rec = _runCapture(s, frames);
      if (_isSuspected(rec)) {
        det++;
        final anat = anatomicalFastPhaseDirection(
            (rec['rawH'] as Map)['dir'] as String?,
            horizontal: true);
        if (anat == oknAnatomicalTruth[s]) dirOk++;
      }
      items.add(rec);
      // ignore: avoid_print
      print('PROMO-LEG1 $s raw=${rec['rawCombined']} '
          'h${(rec['rawH'] as Map)['beats']}/${(rec['rawH'] as Map)['dir']} '
          'display=${rec['displayTri']} gate=${rec['gateReason']}');
    }
    final doc = {
      'leg': 'promo_leg1_okn',
      'n': items.length,
      'rawDetected': det,
      'rawDirectionConsistent': dirOk,
      'displayDetected':
          items.where((r) => r['displayTri'] == 'suspectedNystagmus').length,
      'frozenExpected': {'detected': 4, 'directionConsistent': 4},
      'items': items,
    };
    _writeLeg('promo_leg1_okn', doc);
    // ignore: avoid_print
    print('PROMO-LEG1_SUMMARY rawDetected=$det/10 dirOk=$dirOk/4 '
        'displayDetected=${doc['displayDetected']}');
    expect(det, 4, reason: 'integrated path must reproduce frozen v4.1d 4/10 OKN');
    expect(dirOk, 4, reason: 'OKN direction must stay 4/4 consistent (anatomical)');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo leg2 device healthy negatives via integrated analyzeCapture', () {
    final corpusDir = '$_dataRoot/v4_backtest/inputs/okn/corpus8_2026-11-26';
    final deviceDir = '$_dataRoot/v4_backtest/inputs/okn/device_takes_2026-11-25';
    final items = <Map<String, dynamic>>[];
    var rawFp = 0;
    var displayFp = 0;
    for (final s in deviceNegStamps) {
      final inDevice = File('$deviceDir/$s.wave.json').existsSync();
      final path = inDevice ? '$deviceDir/$s.wave.json' : '$corpusDir/$s.wave.json';
      final frames = _loadWaveSeries(path);
      final rec = _runCapture(s, frames);
      if (_isSuspected(rec)) rawFp++;
      if (rec['displayTri'] == 'suspectedNystagmus') displayFp++;
      items.add(rec);
      // ignore: avoid_print
      print('PROMO-LEG2 $s raw=${rec['rawCombined']} display=${rec['displayTri']}');
    }
    final doc = {
      'leg': 'promo_leg2_device_negatives',
      'n': items.length,
      'rawFalsePositives': rawFp,
      'displayFalsePositives': displayFp,
      'frozenExpected': {'falsePositives': 0},
      'items': items,
    };
    _writeLeg('promo_leg2_device_negatives', doc);
    // ignore: avoid_print
    print('PROMO-LEG2_SUMMARY rawFp=$rawFp/6 displayFp=$displayFp/6');
    expect(rawFp, 0, reason: 'device negatives must stay 0/6 (raw)');
    expect(displayFp, 0, reason: 'device negatives must stay 0/6 (display)');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo leg3 step12 via integrated analyzeCapture', () {
    final dir = '$_dataRoot/replay/out_step12/frames';
    final items = <Map<String, dynamic>>[];
    var std = 0, stdTotal = 0, dirOk = 0, negFp = 0, negTotal = 0;
    var degNys = 0, degNysTotal = 0;
    for (final id in step12Truth.keys) {
      final t = step12Truth[id]!;
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final rec = _runCapture(id, frames);
      rec['category'] = t.$1;
      rec['freqHz'] = t.$2;
      rec['truthDir'] = t.$3;
      items.add(rec);
      if (t.$1 == 'p') {
        stdTotal++;
        if (_isSuspected(rec)) {
          std++;
          if ((rec['rawH'] as Map)['dir'] == t.$3) dirOk++;
        }
      } else if (t.$1 == 'n') {
        negTotal++;
        if (_isSuspected(rec)) negFp++;
      } else if (t.$2 > 0) {
        degNysTotal++;
        if (_isSuspected(rec)) degNys++;
      }
      // ignore: avoid_print
      print('PROMO-LEG3 $id raw=${rec['rawCombined']} '
          'h${(rec['rawH'] as Map)['beats']}/${(rec['rawH'] as Map)['dir']} '
          'display=${rec['displayTri']} gate=${rec['gateReason']}');
    }
    final doc = {
      'leg': 'promo_leg3_step12',
      'n': items.length,
      'rawStandard': std,
      'rawStandardTotal': stdTotal,
      'rawDirectionCorrect': dirOk,
      'rawNegativesFp': negFp,
      'rawNegativesTotal': negTotal,
      'rawDegradedNys': degNys,
      'rawDegradedNysTotal': degNysTotal,
      'displaySuspected':
          items.where((r) => r['displayTri'] == 'suspectedNystagmus').length,
      'frozenExpected': {
        'standard': 11,
        'direction': 10,
        'negativesFp': 0,
        'degradedNys': 2,
      },
      'items': items,
    };
    _writeLeg('promo_leg3_step12', doc);
    // ignore: avoid_print
    print('PROMO-LEG3_SUMMARY rawStd=$std/32 dirOk=$dirOk negFp=$negFp/9 '
        'degNys=$degNys/4 displaySuspected=${doc['displaySuspected']}');
    expect(std, 11, reason: 'integrated path must reproduce frozen v4.1d 11/32 step-12');
    expect(dirOk, 10, reason: 'step-12 direction must stay 10/11');
    expect(negFp, 0, reason: 'step-12 negatives must stay 0/9');
    expect(degNys, 2, reason: 'degraded-nys raw must stay 2/4');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo leg4 polanco via integrated analyzeCapture', () {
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
    if (dir == null) fail('Polanco frames not found under any candidate dir');
    final items = <Map<String, dynamic>>[];
    var det = 0;
    for (final id in ['POL_S1', 'POL_S2']) {
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final rec = _runCapture(id, frames);
      if (_isSuspected(rec)) det++;
      items.add(rec);
      // ignore: avoid_print
      print('PROMO-LEG4 $id raw=${rec['rawCombined']} '
          'h${(rec['rawH'] as Map)['beats']}/${(rec['rawH'] as Map)['dir']} '
          'display=${rec['displayTri']} gate=${rec['gateReason']}');
    }
    final doc = {
      'leg': 'promo_leg4_polanco',
      'n': items.length,
      'rawDetected': det,
      'displayDetected':
          items.where((r) => r['displayTri'] == 'suspectedNystagmus').length,
      'frozenExpected': {'detected': 1},
      'items': items,
    };
    _writeLeg('promo_leg4_polanco', doc);
    // ignore: avoid_print
    print('PROMO-LEG4_SUMMARY rawDetected=$det/2 '
        'displayDetected=${doc['displayDetected']}');
    expect(det, 1, reason: 'integrated path must reproduce frozen v4.1d 1/2 Polanco');
    expect((items[0]['rawH'] as Map)['beats'], 51,
        reason: 'POL_S1 must stay H 51 beats');
    expect((items[0]['rawH'] as Map)['dir'], 'right',
        reason: 'POL_S1 must stay image-right');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo leg5 eye-frontend series via integrated analyzeCapture', () {
    final dir = '$_dataRoot/v4_backtest/inputs/b2';
    final items = <Map<String, dynamic>>[];
    var std = 0, stdTotal = 0, dirOk = 0, negFp = 0, negTotal = 0;
    for (final id in step12Truth.keys) {
      final t = step12Truth[id]!;
      final frames = _loadFramesFile('$dir/$id.frames.json');
      final rec = _runCapture(id, frames);
      rec['category'] = t.$1;
      rec['freqHz'] = t.$2;
      rec['truthDir'] = t.$3;
      items.add(rec);
      if (t.$1 == 'p') {
        stdTotal++;
        if (_isSuspected(rec)) {
          std++;
          if ((rec['rawH'] as Map)['dir'] == t.$3) dirOk++;
        }
      } else if (t.$1 == 'n') {
        negTotal++;
        if (_isSuspected(rec)) negFp++;
      }
    }
    final doc = {
      'leg': 'promo_leg5_eye_frontend',
      'n': items.length,
      'rawStandard': std,
      'rawStandardTotal': stdTotal,
      'rawDirectionCorrect': dirOk,
      'rawNegativesFp': negFp,
      'rawNegativesTotal': negTotal,
      'displaySuspected':
          items.where((r) => r['displayTri'] == 'suspectedNystagmus').length,
      'frozenExpected': {'standard': 17, 'direction': 17, 'negativesFp': 0},
      'items': items,
    };
    _writeLeg('promo_leg5_eye_frontend', doc);
    // ignore: avoid_print
    print('PROMO-LEG5_SUMMARY rawStd=$std/32 dirOk=$dirOk negFp=$negFp/9 '
        'displaySuspected=${doc['displaySuspected']}');
    expect(std, 17, reason: 'integrated path must reproduce frozen v4.1d 17/32 eye-frontend');
    expect(dirOk, 17, reason: 'eye-frontend direction must stay 17/17');
    expect(negFp, 0, reason: 'eye-frontend negatives must stay 0/9');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo leg6 synthetic grid via integrated analyzeCapture', () {
    // Grid loop copied verbatim from test/iris_v4_1_offline_eval_test.dart
    // leg6 (generator from test/audit_grid_test.dart, commit d48aadb),
    // with analyzeCapture in place of the direct detector calls.
    final rows = <Map<String, dynamic>>[];
    var envTotal = 0, envDet = 0, envDirOk = 0, envDirTot = 0;
    var dirOk = 0, dirTot = 0, negFp = 0, negTotal = 0;

    void runCell(String kind, double freq, double exc, int sign, String axis,
        double sigma, double fps, int seed, List<FrameLandmarks> frames,
        String? truthDir) {
      final a = analyzeCapture(frames, source: FrameSource.offlineFrames);
      final am = axis == 'H' ? a.result.horizontal : a.result.vertical;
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
        'rawCombined': a.result.combined.name,
        'rawTri': am.triState.name,
        'rawBeats': am.beatCount,
        'rawDir': am.fastPhaseDirection,
        'displayTri': a.displayTri.name,
        'gateReason': a.gateReason,
      };
      rows.add(row);
      final isEnv = kind == 'nys' &&
          sigma <= 0.03 &&
          freq >= 0.5 &&
          freq <= 5.0 &&
          exc >= 0.05;
      if (isEnv) envTotal++;
      final det = am.triState == TriState.suspectedNystagmus;
      if (isEnv && det) {
        envDet++;
        envDirTot++;
        if (am.fastPhaseDirection == truthDir) envDirOk++;
      }
      if (truthDir != null && det) {
        dirTot++;
        if (am.fastPhaseDirection == truthDir) dirOk++;
      }
      if (kind.startsWith('neg_')) {
        negTotal++;
        if (a.result.combined == TriState.suspectedNystagmus) negFp++;
      }
    }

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
      'leg': 'promo_leg6_grid',
      'nCells': rows.length,
      'envelopeTotal': envTotal,
      'rawEnvelopeDetected': envDet,
      'rawEnvelopeDirOk': envDirOk,
      'rawEnvelopeDirTot': envDirTot,
      'rawWholeGridDirOk': dirOk,
      'rawWholeGridDirTot': dirTot,
      'rawNegativesFp': negFp,
      'rawNegativesTotal': negTotal,
      'frozenExpected': {
        'cells': 442,
        'envelope': 111,
        'envelopeTotal': 112,
        'envelopeDir': '111/111',
        'wholeGridDir': '281/282',
        'negativesFp': 0,
      },
      'rows': rows,
    };
    _writeLeg('promo_leg6_grid', doc);
    // ignore: avoid_print
    print('PROMO-LEG6_SUMMARY cells=${rows.length} env=$envDet/$envTotal '
        'envDir=$envDirOk/$envDirTot wholeDir=$dirOk/$dirTot '
        'negFp=$negFp/$negTotal');
    expect(rows.length, 442, reason: 'grid must have 442 cells');
    expect(envTotal, 112, reason: 'envelope subset must be 112 cells');
    expect(envDet, 111, reason: 'integrated path must reproduce frozen v4.1d envelope 111/112');
    expect('$envDirOk/$envDirTot', '111/111',
        reason: 'envelope direction must stay 111/111');
    expect('$dirOk/$dirTot', '281/282',
        reason: 'whole-grid direction must stay 281/282');
    expect(negFp, 0, reason: 'grid negatives must stay 0/42');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo leg7 clinical videos via integrated analyzeCapture', () {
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
      final frames = _loadFramesFile(
          '$_dataRoot/realnys_out_20261130/frames/${e.key}.frames.json');
      final rec = _runCapture(e.key, frames);
      rec['group'] = 'moran';
      rec['truth'] = e.value.$1;
      rec['truthDir'] = e.value.$2;
      items.add(rec);
      // ignore: avoid_print
      print('PROMO-LEG7 ${e.key} raw=${rec['rawCombined']} '
          'display=${rec['displayTri']} gate=${rec['gateReason']}');
    }
    for (final id in tierA) {
      final frames =
          _loadFramesFile('$_dataRoot/clinical_run/out/frames/$id.frames.json');
      final rec = _runCapture(id, frames);
      rec['group'] = 'tierA';
      rec['truth'] = 'target';
      rec['truthDir'] = '';
      items.add(rec);
      // ignore: avoid_print
      print('PROMO-LEG7 $id raw=${rec['rawCombined']} '
          'display=${rec['displayTri']} gate=${rec['gateReason']}');
    }
    final targetItems = items.where((r) => r['truth'] == 'target').toList();
    final offTargetItems =
        items.where((r) => r['truth'] == 'offtarget').toList();
    final doc = {
      'leg': 'promo_leg7_clinical',
      'n': items.length,
      'nTarget': targetItems.length,
      'rawDetectedTarget':
          targetItems.where((r) => _isSuspected(r)).length,
      'rawDetectedAll': items.where((r) => _isSuspected(r)).length,
      'rawDetectedOffTarget':
          offTargetItems.where((r) => _isSuspected(r)).length,
      'displayDetectedTarget': targetItems
          .where((r) => r['displayTri'] == 'suspectedNystagmus')
          .length,
      'frozenExpected': {'detectedTarget': 0, 'detectedAll': 0},
      'items': items,
    };
    _writeLeg('promo_leg7_clinical', doc);
    // ignore: avoid_print
    print('PROMO-LEG7_SUMMARY n=${items.length} target=${targetItems.length} '
        'rawDetTarget=${doc['rawDetectedTarget']} '
        'rawDetAll=${doc['rawDetectedAll']} '
        'displayDetTarget=${doc['displayDetectedTarget']}');
    expect(items.length, 17, reason: '6 Moran + 11 Tier A clips');
    expect(doc['rawDetectedTarget'], 0,
        reason: 'v4.1d detector level on clinical targets stays 0/13');
    expect(doc['rawDetectedAll'], 0,
        reason: 'no clinical item may be raw-suspected under v4.1d');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo a6 close-up reproduction via integrated analyzeCapture', () {
    // Step 2 A6 frames (sprint_step2_out/frames) through the integrated
    // path: CR-02 A6 must reproduce H 8 beats right; CR-18 A2 must
    // reproduce V 8 beats up (its direction-consistent detection).
    final cases = {
      'CR-02.A6_pad2_c_c05.frames.json': ('H', 8, 'right'),
      'CR-18.A2_pad2_c_c02.frames.json': ('V', 8, 'up'),
    };
    final items = <Map<String, dynamic>>[];
    for (final e in cases.entries) {
      final frames = _loadFramesFile(
          '$_dataRoot/sprint_step2_out/frames/${e.key}');
      final rec = _runCapture(e.key, frames);
      final axis = e.value.$1 == 'H' ? rec['rawH'] as Map : rec['rawV'] as Map;
      items.add(rec);
      // ignore: avoid_print
      print('PROMO-A6 ${e.key} raw=${rec['rawCombined']} '
          '${e.value.$1}${axis['beats']}/${axis['dir']} '
          'display=${rec['displayTri']} gate=${rec['gateReason']}');
      expect(rec['rawCombined'], 'suspectedNystagmus',
          reason: '${e.key} must stay suspected through integrated analyzeCapture');
      expect(axis['beats'], e.value.$2,
          reason: '${e.key} must stay ${e.value.$2} beats on ${e.value.$1}');
      expect(axis['dir'], e.value.$3,
          reason: '${e.key} must stay ${e.value.$3} on ${e.value.$1}');
    }
    _writeLeg('promo_a6_reproduction', {
      'leg': 'promo_a6_reproduction',
      'n': items.length,
      'items': items,
    });
    // ignore: avoid_print
    print('PROMO-A6_SUMMARY reproduced=${items.length}/2');
  }, timeout: const Timeout(Duration(minutes: 30)));

  test('promo aggregate negative gate 0-66', () {
    int readFp(String leg) {
      final f = File('$_outDir/$leg.json');
      expect(f.existsSync(), isTrue, reason: 'leg JSON $leg must exist; run the leg tests first');
      final doc = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return (doc['rawNegativesFp'] as int?) ??
          (doc['rawFalsePositives'] as int?) ??
          0;
    }

    final gridFp = readFp('promo_leg6_grid');
    final eyeFp = readFp('promo_leg5_eye_frontend');
    final step12Fp = readFp('promo_leg3_step12');
    final deviceFp = readFp('promo_leg2_device_negatives');
    final total = gridFp + eyeFp + step12Fp + deviceFp;
    final doc = {
      'leg': 'promo_negative_aggregate_0_66',
      'gridNegativesFp': gridFp,
      'eyeFrontendNegativesFp': eyeFp,
      'step12NegativesFp': step12Fp,
      'deviceNegativesFp': deviceFp,
      'totalFalsePositives': total,
      'totalNegatives': 66,
      'frozenExpected': {'totalFalsePositives': 0},
    };
    _writeLeg('promo_negative_aggregate_0_66', doc);
    // ignore: avoid_print
    print('PROMO-NEG66_SUMMARY grid=$gridFp/42 eye=$eyeFp/9 '
        'step12=$step12Fp/9 device=$deviceFp/6 TOTAL=$total/66');
    expect(total, 0, reason: 'negative control group must stay strictly 0/66');
  }, timeout: const Timeout(Duration(minutes: 30)));
}
