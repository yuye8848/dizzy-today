// FM3 replay pipeline, back half (Phase 2, 2026-11-22).
//
// Reads frame lists produced by replay/extract_frames.py (the app's
// .wave.json sidecar 'series' format), rebuilds FrameLandmarks with
// the app's OWN framesFromJson, and scores every clip with the app's
// OWN gated entry point analyzeCapture - under BOTH gate lines:
//   offline = FrameSource.offlineFrames (route-A production line,
//             sigma gate 0.09 u since build18)
//   live    = FrameSource.liveStream (the line the archived step-12
//             scores of 2026-11-12 were produced under, 0.028 u)
// No lib/ code is modified and no threshold is touched; this file
// only reads JSON and calls the current API.
//
// This file is NOT part of app-src. run_replay.sh copies it into a
// scratch copy of app-src under replay/.ws/ and runs it there, so the
// canonical repo is never modified.
//
// Input:  env REPLAY_MANIFEST - JSON file:
//           {"clips": [{"id": "...", "frames": "<path>.frames.json",
//                       "out": "<path>.result.json",
//                       "sidecar": "<path>.wave.json"}, ...]}
// Output: one <clip>.result.json per clip, one <clip>.wave.json
//         sidecar (app waveSidecar, offline source) per clip, and a
//         combined results.json next to the manifest.
//
// Run via replay/run_replay.sh (sets the env and the working copy).

import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> _score(CaptureAnalysis a) => <String, dynamic>{
      'sigma_u_h': a.sigmaAbstained
          ? null
          : double.parse(a.sigmaU.toStringAsFixed(5)),
      'sigma_u_v': a.sigmaVAbstained
          ? null
          : double.parse(a.sigmaUV.toStringAsFixed(5)),
      'sigma_abstained': a.sigmaAbstained,
      'sigma_v_abstained': a.sigmaVAbstained,
      'sigma_gate_value': (a.sigmaAbstained || a.sigmaVAbstained)
          ? null
          : double.parse(a.sigmaGateValueU.toStringAsFixed(5)),
      'valid_fps': double.parse(a.fps.toStringAsFixed(3)),
      'raw_fps': double.parse(a.rawFps.toStringAsFixed(3)),
      'gate_reason': a.gateReason,
      'sigma_gate': a.sigmaGateLineU,
      'tri_allowed': a.triAllowed,
      'tri_raw': a.result.combined.name,
      'tri_display': a.displayTri.name,
      'tri_h_raw': a.result.horizontal.triState.name,
      'tri_v_raw': a.result.vertical.triState.name,
      'beats_h': a.result.horizontal.beatCount,
      'beats_v': a.result.vertical.beatCount,
      'beat_count': a.beatCount,
      'dir_h_image': a.result.horizontal.fastPhaseDirection,
      'dir_v_image': a.result.vertical.fastPhaseDirection,
      'valid_fraction_h': double.parse(a.validFractionH.toStringAsFixed(4)),
      'frame_count': a.frameCount,
    };

void main() {
  test('replay: score extracted frame lists with analyzeCapture', () {
    final manifestPath = Platform.environment['REPLAY_MANIFEST'];
    expect(manifestPath, isNotNull,
        reason: 'REPLAY_MANIFEST env not set (run via run_replay.sh)');
    final manifest = jsonDecode(File(manifestPath!).readAsStringSync())
        as Map<String, dynamic>;
    final clips = (manifest['clips'] as List).cast<Map<String, dynamic>>();
    expect(clips, isNotEmpty, reason: 'manifest has no clips');
    final all = <String, dynamic>{};
    for (final c in clips) {
      final id = c['id'] as String;
      final framesJson = File(c['frames'] as String).readAsStringSync();
      final frames = framesFromJson(framesJson);
      // Duplicate-frame pairs, the app's own口径 (audit_diag_test):
      // consecutive frames with bit-identical landmark geometry.
      var dups = 0;
      for (var i = 1; i < frames.length; i++) {
        if (framesIdentical(frames[i], frames[i - 1])) dups++;
      }
      final aOff = analyzeCapture(frames, source: FrameSource.offlineFrames);
      final aLive = analyzeCapture(frames, source: FrameSource.liveStream);
      final result = <String, dynamic>{
        'clip_id': id,
        'frames_file': c['frames'],
        'dup_pairs': dups,
        'offline': _score(aOff),
        'live': _score(aLive),
      };
      File(c['out'] as String).writeAsStringSync(
          const JsonEncoder.withIndent(' ').convert(result));
      // Full app sidecar for the offline (route-A) analysis, with a
      // replay extract block so 'source' lands as offline_frames and
      // the provenance of the frames stays on the record.
      final sidecar = waveSidecar(
        frames,
        aOff,
        mode: 'replay',
        extract: <String, dynamic>{
          'ok': true,
          'tool': 'desktop_replay',
          'extracted_count': frames.length,
          'frames_used': frames.where((f) => f.confidence >= 0.5).length,
        },
      );
      File(c['sidecar'] as String).writeAsStringSync(
          const JsonEncoder.withIndent(' ').convert(sidecar));
      all[id] = result;
      // ignore: avoid_print
      print('REPLAY $id dup=$dups '
          'off[gate=${aOff.gateReason} tri=${aOff.displayTri.name} '
          'sigma=${aOff.sigmaAbstained ? null : aOff.sigmaU.toStringAsFixed(4)} '
          'fps=${aOff.fps.toStringAsFixed(2)} beats=${aOff.beatCount}] '
          'live[gate=${aLive.gateReason} tri=${aLive.displayTri.name}]');
    }
    final combined = File('${File(manifestPath).parent.path}/results.json');
    combined.writeAsStringSync(
        const JsonEncoder.withIndent(' ').convert(all));
  }, timeout: const Timeout(Duration(minutes: 30)));
}
