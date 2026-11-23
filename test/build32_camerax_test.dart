// Build32 item A: the native CameraX capture session.
//
// Device evidence (build31, user handset): the camera plugin's
// image stream starves the moment video recording starts -
// preview verdicts fine, recording verdicts stuck at
// "detecting" for whole takes, while the recorded mp4 analysed
// clean end-to-end. The structural answer is a hand-rolled
// CameraX session (CxSession.kt) binding Preview +
// VideoCapture + ImageAnalysis into ONE session, feeding the
// same Dart pipeline through NV21 frame events.
//
// What is pinned here is everything testable off-device: the
// frame-event wire protocol, the capture-path fallback
// decision, the qc_diag chain accounting (capture_path +
// recording-window delivery counts - the numbers the next
// live-QC report is settled by), and the iris recorder's
// chain-blind NV21 entry. The native session itself is
// compile-verified in CI and device-verified by the user; it
// is NOT exercised here and nothing here pretends otherwise.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/camerax_capture.dart';
import 'package:dizzy_today/iris_recorder.dart';
import 'package:dizzy_today/qc_logic.dart';

Uint8List _nv21(int w, int h) => Uint8List(w * h * 3 ~/ 2);

void main() {
  group('CxFrame.fromEvent (wire protocol)', () {
    test('a well-formed payload parses whole', () {
      final f = CxFrame.fromEvent({
        'nv21': _nv21(640, 480),
        'width': 640,
        'height': 480,
        'rotation': 270,
        'tsMs': 123456,
      });
      expect(f, isNotNull);
      expect(f!.width, 640);
      expect(f.height, 480);
      expect(f.rotationDegrees, 270);
      expect(f.tsMs, 123456);
      expect(f.nv21.length, 640 * 480 * 3 ~/ 2);
    });

    test('rotation defaults to the front-camera portrait value', () {
      final f = CxFrame.fromEvent(
          {'nv21': _nv21(4, 4), 'width': 4, 'height': 4});
      expect(f!.rotationDegrees, 270);
      expect(f.tsMs, 0);
    });

    test('malformed payloads drop, never throw', () {
      expect(CxFrame.fromEvent(null), isNull);
      expect(CxFrame.fromEvent('frame'), isNull);
      expect(CxFrame.fromEvent({'width': 4, 'height': 4}), isNull,
          reason: 'no bytes');
      expect(
          CxFrame.fromEvent(
              {'nv21': 'not-bytes', 'width': 4, 'height': 4}),
          isNull);
      expect(
          CxFrame.fromEvent(
              {'nv21': _nv21(4, 4), 'width': 0, 'height': 4}),
          isNull,
          reason: 'degenerate dimensions');
      expect(
          CxFrame.fromEvent(
              {'nv21': Uint8List(8), 'width': 640, 'height': 480}),
          isNull,
          reason: 'a truncated buffer must not reach the pipeline');
    });
  });

  group('capture path decision (fallback discipline)', () {
    test('android + a started session is the camerax chain', () {
      expect(
          capturePathFor(isAndroid: true, sessionStarted: true),
          CapturePath.camerax);
    });

    test('android + a failed session falls back to the plugin', () {
      expect(
          capturePathFor(isAndroid: true, sessionStarted: false),
          CapturePath.pluginFallback);
    });

    test('non-android is always the plugin chain', () {
      expect(
          capturePathFor(isAndroid: false, sessionStarted: true),
          CapturePath.pluginFallback);
      expect(
          capturePathFor(isAndroid: false, sessionStarted: false),
          CapturePath.pluginFallback);
    });

    test('sidecar codes are stable strings', () {
      expect(capturePathCode(CapturePath.camerax), 'camerax');
      expect(
          capturePathCode(CapturePath.pluginFallback), 'plugin_fallback');
    });
  });

  group('qc_diag chain accounting', () {
    test('chain + recording-window counts land when reported', () {
      final d = QcDiagnostics()..reset(0);
      final j = d.toJson(1000,
          capturePath: 'camerax',
          recAnalysisFrames: 412,
          recInferencesCompleted: 37);
      expect(j['capture_path'], 'camerax');
      expect(j['rec_analysis_frames'], 412);
      expect(j['rec_inferences_completed'], 37);
    });

    test('omitted chain data stays omitted (older call sites)', () {
      final d = QcDiagnostics()..reset(0);
      final j = d.toJson(1000);
      expect(j.containsKey('capture_path'), isFalse);
      expect(j.containsKey('rec_analysis_frames'), isFalse);
      expect(j.containsKey('rec_inferences_completed'), isFalse);
    });
  });

  group('IrisRecorder NV21 entry (chain-blind)', () {
    test('frames fed as NV21 count as received while collecting', () {
      final rec = IrisRecorder();
      rec.begin();
      rec.onNv21Frame(_nv21(4, 4), 4, 4, 270);
      rec.onNv21Frame(_nv21(4, 4), 4, 4, 270);
      rec.onNv21Frame(_nv21(4, 4), 4, 4, 270);
      expect(rec.stats['received'], 3,
          reason: 'the sidecar received counter is chain-blind');
      rec.end();
      rec.onNv21Frame(_nv21(4, 4), 4, 4, 270);
      expect(rec.stats['received'], 3,
          reason: 'nothing counts after the take ends');
      rec.dispose();
    });
  });
}
