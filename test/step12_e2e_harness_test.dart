// Step 11/12 end-to-end scoring harness (2026-11-12).
//
// Reads per-clip iris series CSVs produced by the synthetic-validation
// pipeline (validation/gen/extract_series.py: mp4 -> route-A sampling
// -> MediaPipe Face Landmarker -> canthus-frame u series, columns
// tMs,lx,ly,rx,ry; empty fields = no mesh that frame), rebuilds
// FrameLandmarks on the same nominal geometry the v3 sweep uses
// (eye width 0.12, eye centres 0.36 / 0.66), and scores every clip with
// the app's CURRENT gated entry point, analyzeCapture (which internally
// calls analyzeIrisSeriesV3 with the frozen gate: validFps >= 20,
// sigmaHat <= 0.028 u). No lib/ code is modified and no threshold is
// touched; this file only reads CSVs and calls the current API.
//
// Input dir:  env E2E_SERIES_DIR, default ../validation/series
// Output dir: env E2E_SCORES_DIR, default ../validation/scores
// One <clip>.json per clip plus a combined scores.json.
//
// Run (VPS2): flutter test test/step12_e2e_harness_test.dart

import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:flutter_test/flutter_test.dart';

const double _eyeW = 0.12;
const double _lcx = 0.36, _rcx = 0.66, _cy = 0.50;

FrameLandmarks _frame(int tMs, double? lx, double? ly, double? rx,
    double? ry) {
  if (lx == null && rx == null) {
    // No mesh this frame: present in time, no geometry, zero
    // confidence - the detector skips it exactly like a dropped
    // live-stream frame.
    return FrameLandmarks(tMs: tMs, confidence: 0.0);
  }
  return FrameLandmarks(
    tMs: tMs,
    irisL: lx == null ? null : Pt(_lcx + lx * _eyeW, _cy + (ly ?? 0) * _eyeW),
    irisR: rx == null ? null : Pt(_rcx + rx * _eyeW, _cy + (ry ?? 0) * _eyeW),
    canthusLi: const Pt(_lcx - _eyeW / 2, _cy),
    canthusLo: const Pt(_lcx + _eyeW / 2, _cy),
    canthusRi: const Pt(_rcx - _eyeW / 2, _cy),
    canthusRo: const Pt(_rcx + _eyeW / 2, _cy),
    confidence: 1.0,
  );
}

List<FrameLandmarks> _readSeries(File f) {
  final lines = f.readAsLinesSync();
  final frames = <FrameLandmarks>[];
  for (final line in lines.skip(1)) {
    if (line.trim().isEmpty) continue;
    final c = line.split(',');
    double? v(int i) =>
        (i >= c.length || c[i].trim().isEmpty) ? null : double.parse(c[i]);
    frames.add(_frame(int.parse(c[0]), v(1), v(2), v(3), v(4)));
  }
  return frames;
}

void main() {
  test('step12 e2e: score synthetic-validation series with analyzeCapture',
      () {
    final seriesDir = Directory(
        Platform.environment['E2E_SERIES_DIR'] ?? '../validation/series');
    final scoresDir = Directory(
        Platform.environment['E2E_SCORES_DIR'] ?? '../validation/scores');
    expect(seriesDir.existsSync(), isTrue,
        reason: 'series dir not found: ${seriesDir.path}');
    scoresDir.createSync(recursive: true);
    final csvs = seriesDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.csv'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(csvs, isNotEmpty, reason: 'no series CSVs in ${seriesDir.path}');
    final all = <String, dynamic>{};
    for (final f in csvs) {
      final clip = f.uri.pathSegments.last.replaceAll('.csv', '');
      final frames = _readSeries(f);
      final a = analyzeCapture(frames);
      final score = <String, dynamic>{
        'clip_id': clip,
        'frame_count': a.frameCount,
        'fps_valid': double.parse(a.fps.toStringAsFixed(3)),
        'fps_raw': double.parse(a.rawFps.toStringAsFixed(3)),
        'sigma_u_h': a.sigmaAbstained
            ? null
            : double.parse(a.sigmaU.toStringAsFixed(5)),
        'sigma_abstained': a.sigmaAbstained,
        'gate_reason': a.gateReason,
        'tri_raw': a.result.combined.name,
        'tri_display': a.displayTri.name,
        'tri_h_raw': a.result.horizontal.triState.name,
        'tri_v_raw': a.result.vertical.triState.name,
        'beats_h': a.result.horizontal.beatCount,
        'beats_v': a.result.vertical.beatCount,
        'dir_h': a.result.horizontal.fastPhaseDirection,
        'dir_v': a.result.vertical.fastPhaseDirection,
        'slow_v_h': a.result.horizontal.slowPhaseVelocity,
        'valid_fraction_h':
            double.parse(a.validFractionH.toStringAsFixed(4)),
      };
      File('${scoresDir.path}/$clip.json')
          .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(score));
      all[clip] = score;
      // ignore: avoid_print
      print('SCORE $clip raw=${score['tri_raw']} display='
          '${score['tri_display']} gate=${score['gate_reason']} '
          'fps=${score['fps_valid']} sigma=${score['sigma_u_h']} '
          'beatsH=${score['beats_h']} dirH=${score['dir_h']}');
    }
    File('${scoresDir.path}/scores.json')
        .writeAsStringSync(const JsonEncoder.withIndent(' ').convert(all));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
