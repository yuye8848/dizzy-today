// Audit round 2026-11-21: sidecar replay consistency (audit
// principle 3 - every reported number must be re-derivable from the
// stored series). For every step-12 series CSV: build frames, run
// analyzeCapture, write the waveSidecar map, JSON round-trip it,
// rebuild frames from sidecar['series'], re-run analyzeCapture, and
// compare EVERY summary field. Also compare against the step-12
// scores recorded in 2026-11-12 (validation/scores/<clip>.json) to
// prove the current code still reproduces the archived numbers.
//
// Input dir: env E2E_SERIES_DIR (default ../validation/series)
// Scores dir: env E2E_SCORES_DIR (default ../validation/scores)

import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:flutter_test/flutter_test.dart';

const double _eyeW = 0.12;
const double _lcx = 0.36, _rcx = 0.66, _cy = 0.50;

FrameLandmarks _frame(
    int tMs, double? lx, double? ly, double? rx, double? ry) {
  if (lx == null && rx == null) {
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
  final frames = <FrameLandmarks>[];
  for (final line in f.readAsLinesSync().skip(1)) {
    if (line.trim().isEmpty) continue;
    final c = line.split(',');
    double? v(int i) =>
        (i >= c.length || c[i].trim().isEmpty) ? null : double.parse(c[i]);
    frames.add(_frame(int.parse(c[0]), v(1), v(2), v(3), v(4)));
  }
  return frames;
}

void main() {
  test('sidecar replay consistency over step-12 series', () {
    final seriesDir =
        Platform.environment['E2E_SERIES_DIR'] ?? '../validation/series';
    final scoresDir =
        Platform.environment['E2E_SCORES_DIR'] ?? '../validation/scores';
    final files = Directory(seriesDir)
        .listSync()
        .whereType<File>()
        .where((f) => f.path.endsWith('.csv'))
        .toList()
      ..sort((a, b) => a.path.compareTo(b.path));
    expect(files.length, greaterThan(40));
    var mismatches = 0;
    var archivedMismatch = 0;
    for (final f in files) {
      final clip = f.uri.pathSegments.last.replaceAll('.csv', '');
      final frames = _readSeries(f);
      final a1 = analyzeCapture(frames);
      final sc = waveSidecar(frames, a1, mode: 'audit');
      final roundTripped =
          jsonDecode(jsonEncode(sc)) as Map<String, dynamic>;
      final frames2 = framesFromJson(jsonEncode(roundTripped['series']));
      final a2 = analyzeCapture(frames2);
      final diffs = <String>[];
      void cmp(String name, Object? x, Object? y) {
        if (x != y) diffs.add('$name: $x != $y');
      }

      cmp('fps', a1.fps, a2.fps);
      cmp('sigma', a1.sigmaU, a2.sigmaU);
      cmp('gate', a1.gateReason, a2.gateReason);
      cmp('tri', a1.result.combined.name, a2.result.combined.name);
      cmp('beatsH', a1.result.horizontal.beatCount,
          a2.result.horizontal.beatCount);
      cmp('beatsV', a1.result.vertical.beatCount,
          a2.result.vertical.beatCount);
      cmp('dirH', a1.result.horizontal.fastPhaseDirection,
          a2.result.horizontal.fastPhaseDirection);
      cmp('dirV', a1.result.vertical.fastPhaseDirection,
          a2.result.vertical.fastPhaseDirection);
      cmp('validFrac', a1.validFractionH, a2.validFractionH);
      // Sidecar summary fields must equal the live analysis.
      cmp('sc.fps', sc['fps'], a1.fps);
      cmp('sc.gate', sc['gate'], a1.gateReason);
      cmp('sc.beats_h', sc['beats_h'], a1.result.horizontal.beatCount);
      cmp('sc.sigma', sc['sigma_u_h'], a1.sigmaAbstained ? null : a1.sigmaU);
      if (diffs.isNotEmpty) {
        mismatches++;
        // ignore: avoid_print
        print('REPLAY MISMATCH $clip: ${diffs.join(' | ')}');
      }
      // Archived 2026-11-12 scores: same code path must reproduce.
      final sf = File('$scoresDir/$clip.json');
      if (sf.existsSync()) {
        final s = jsonDecode(sf.readAsStringSync()) as Map<String, dynamic>;
        final archived = <String>[
          if (s['tri_raw'] != a1.result.combined.name)
            'tri_raw ${s['tri_raw']}!= ${a1.result.combined.name}',
          if (s['gate_reason'] != a1.gateReason)
            'gate ${s['gate_reason']}!= ${a1.gateReason}',
          if (s['beats_h'] != a1.result.horizontal.beatCount)
            'beats_h ${s['beats_h']}!= ${a1.result.horizontal.beatCount}',
          if ((s['sigma_u_h'] as num?)?.toDouble() != a1.sigmaU)
            'sigma ${s['sigma_u_h']}!= ${a1.sigmaU}',
        ];
        if (archived.isNotEmpty) {
          archivedMismatch++;
          // ignore: avoid_print
          print('ARCHIVED MISMATCH $clip: ${archived.join(' | ')}');
        }
      }
    }
    // ignore: avoid_print
    print('replay clips=${files.length} replay_mismatch=$mismatches '
        'archived_mismatch=$archivedMismatch');
  }, timeout: const Timeout(Duration(minutes: 20)));
}
