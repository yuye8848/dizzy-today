// Audit round 2026-11-21: targeted diagnostics - fps/dup accounting
// on the archived bad_lowfps series and channel traces for the
// regression cells (kept as regression evidence).
import 'dart:io';

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/iris_waveform_v3.dart';
import 'package:flutter_test/flutter_test.dart';

import 'audit_repro_test.dart' as repro;

void main() {
  test('diag bad_lowfps_nys fps accounting', () {
    const eyeW = 0.12, lcx = 0.36, rcx = 0.66, cy = 0.50;
    final dir = Platform.environment['E2E_SERIES_DIR']!;
    final lines =
        File('$dir/bad_lowfps_nys.csv').readAsLinesSync().skip(1);
    final frames = <FrameLandmarks>[];
    for (final line in lines) {
      if (line.trim().isEmpty) continue;
      final c = line.split(',');
      double? v(int i) =>
          (i >= c.length || c[i].trim().isEmpty) ? null : double.parse(c[i]);
      final lx = v(1), ly = v(2), rx = v(3), ry = v(4);
      if (lx == null && rx == null) {
        frames.add(FrameLandmarks(tMs: int.parse(c[0]), confidence: 0.0));
      } else {
        frames.add(FrameLandmarks(
          tMs: int.parse(c[0]),
          irisL: lx == null ? null : Pt(lcx + lx * eyeW, cy + (ly ?? 0) * eyeW),
          irisR: rx == null ? null : Pt(rcx + rx * eyeW, cy + (ry ?? 0) * eyeW),
          canthusLi: const Pt(lcx - eyeW / 2, cy),
          canthusLo: const Pt(lcx + eyeW / 2, cy),
          canthusRi: const Pt(rcx - eyeW / 2, cy),
          canthusRo: const Pt(rcx + eyeW / 2, cy),
          confidence: 1.0,
        ));
      }
    }
    var dups = 0;
    for (var i = 1; i < frames.length; i++) {
      if (framesIdentical(frames[i], frames[i - 1])) dups++;
    }
    final a = analyzeCapture(frames);
    // ignore: avoid_print
    print('DIAG lowfps frames=${frames.length} dupPairs=$dups '
        'validFps=${a.fps.toStringAsFixed(2)} rawFps=${a.rawFps.toStringAsFixed(2)} '
        'sigma=${a.sigmaU.toStringAsFixed(4)} gate=${a.gateReason} '
        'tri=${a.result.combined.name} validFrac=${a.validFractionH}');
  });

  test('diag R2 regression: 2 Hz exc 0.05 sigma 0.03', () {
    final lines = <String>[];
    irisV3Debug = lines.add;
    final frames =
        repro.synth(dispH: repro.saw(2, 0.05, 1), sigmaUnits: 0.03);
    final r = analyzeIrisSeriesV3(frames);
    irisV3Debug = null;
    // ignore: avoid_print
    print('DIAG R2 tri=${r.horizontal.triState.name} '
        'beats=${r.horizontal.beatCount} debug=[${lines.join(' ; ')}]');
  });

  test('diag R5 dup beats: 2 Hz exc 0.08 sigma 0.02 dup40', () {
    final lines = <String>[];
    irisV3Debug = lines.add;
    final frames = repro.synth(
        dispH: repro.saw(2, 0.08, 1), sigmaUnits: 0.02, dupRate: 0.4);
    final r = analyzeIrisSeriesV3(frames);
    irisV3Debug = null;
    // ignore: avoid_print
    print('DIAG R5 tri=${r.horizontal.triState.name} '
        'beats=${r.horizontal.beatCount} debug=[${lines.join(' ; ')}]');
  });
}
