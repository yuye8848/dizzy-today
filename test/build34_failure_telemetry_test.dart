// Build34 (item 4): failure self-description.
//
// Build32's sidecar could not distinguish "start returned
// false" from "start ok, Finalize errored", and the
// asynchronous camera-open error had no name at all - the
// failure could not describe itself, so its mechanism stayed
// guesswork. Build34 lands the attempt's vital signs in
// qc_diag: cx_bind_ok, cx_first_frame_ms, cx_start_ok,
// cx_start_failed, cx_finalize_error, cx_camera_state_error.
// These tests pin the sidecar shape (land when reported,
// omitted when not) and the wire parsing that carries the
// two native values back (Finalize error, CameraState
// error). The native session itself is compile-verified in
// CI only; nothing here pretends otherwise.

import 'package:dizzy_today/camerax_capture.dart';
import 'package:dizzy_today/qc_logic.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('qc_diag build34 fields', () {
    test('all six land when reported', () {
      final d = QcDiagnostics()..reset(0);
      final j = d.toJson(1000,
          capturePath: 'plugin_fallback',
          cxBindOk: true,
          cxFirstFrameMs: 212,
          cxStartOk: false,
          cxStartFailed: true,
          cxFinalizeError: 'record_error_3',
          cxCameraStateError: 2);
      expect(j['cx_bind_ok'], isTrue);
      expect(j['cx_first_frame_ms'], 212);
      expect(j['cx_start_ok'], isFalse);
      expect(j['cx_start_failed'], isTrue);
      expect(j['cx_finalize_error'], 'record_error_3');
      expect(j['cx_camera_state_error'], 2);
      // The build32 fields keep their place alongside.
      expect(j['capture_path'], 'plugin_fallback');
    });

    test('omitted when the page has nothing to report', () {
      final d = QcDiagnostics()..reset(0);
      final j = d.toJson(1000);
      for (final k in [
        'cx_bind_ok',
        'cx_first_frame_ms',
        'cx_start_ok',
        'cx_start_failed',
        'cx_finalize_error',
        'cx_camera_state_error',
      ]) {
        expect(j.containsKey(k), isFalse, reason: '$k must be omitted');
      }
    });

    test('cx_start_failed is a flag: false is omitted, not landed', () {
      final d = QcDiagnostics()..reset(0);
      final j = d.toJson(1000, cxStartFailed: false, cxStartOk: true);
      expect(j.containsKey('cx_start_failed'), isFalse);
      expect(j['cx_start_ok'], isTrue,
          reason: 'a clean Cx start still reports itself');
    });

    test('a dead session reads exactly like build32 - but named', () {
      // The build32 take, re-read with build34 fields: bind
      // claimed ok, no first frame ever, start never ok.
      // Every value that exists lands; the absent ones
      // (finalize error - no recording ever started) stay
      // absent rather than being faked.
      final d = QcDiagnostics()..reset(0);
      final j = d.toJson(1000,
          capturePath: 'camerax',
          recAnalysisFrames: 0,
          recInferencesCompleted: 0,
          cxBindOk: true,
          cxStartOk: false);
      expect(j['cx_bind_ok'], isTrue);
      expect(j.containsKey('cx_first_frame_ms'), isFalse,
          reason: 'no frame arrived, so no offset exists');
      expect(j['cx_start_ok'], isFalse);
      expect(j.containsKey('cx_finalize_error'), isFalse);
    });
  });

  group('CameraXCapture wire parsing (item 4 values)', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('dizzy_today/camerax');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    tearDown(() {
      messenger.setMockMethodCallHandler(channel, null);
    });

    test('stopRecording carries the Finalize error back', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'stopRecording') {
          return {'ok': false, 'error': 'record_error_3'};
        }
        return null;
      });
      final r = await CameraXCapture().stopRecording();
      expect(r.ok, isFalse);
      expect(r.error, 'record_error_3');
    });

    test('stopRecording clean finalize: ok, no error', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'stopRecording') {
          return {'ok': true, 'error': null};
        }
        return null;
      });
      final r = await CameraXCapture().stopRecording();
      expect(r.ok, isTrue);
      expect(r.error, isNull);
    });

    test('stopRecording channel failure: not ok, error stays null',
        () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        throw PlatformException(code: 'dead', message: 'session gone');
      });
      final r = await CameraXCapture().stopRecording();
      expect(r.ok, isFalse);
      expect(r.error, isNull,
          reason: 'a channel failure must not invent a Finalize error');
    });

    test('cameraStateError reads the sessionDiag value', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'sessionDiag') return {'camera_error': 2};
        return null;
      });
      expect(await CameraXCapture().cameraStateError(), 2);
    });

    test('cameraStateError: no error reported, and channel gone', () async {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'sessionDiag') return {'camera_error': null};
        return null;
      });
      expect(await CameraXCapture().cameraStateError(), isNull);
      messenger.setMockMethodCallHandler(channel, null);
      expect(await CameraXCapture().cameraStateError(), isNull,
          reason: 'a missing session is a null, never a throw');
    });
  });
}
