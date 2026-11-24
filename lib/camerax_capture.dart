// Native CameraX capture session (build32, item A).
//
// The record page's live chain used to be the camera plugin's
// startImageStream feeding QC + the iris recorder while
// startVideoRecording recorded. On the user's handset the
// stream starves the moment recording starts (build31 device
// evidence: preview verdicts fine, recording verdicts stuck at
// "detecting" - detector completions simply stop arriving,
// while the recorded mp4 analyses clean end-to-end). The
// native session (CxSession.kt) binds Preview + VideoCapture +
// ImageAnalysis into ONE CameraX session, so the analysis
// frames and the recording are scheduled together.
//
// This file is the Dart half: the wire protocol (frame events,
// session methods), the capture-path decision, and nothing
// else. Every channel call is best-effort - any failure reads
// as "session unavailable" and the record page falls back to
// the plugin path wholesale, so a recording can never be lost
// to the new path failing.

import 'dart:async';

import 'package:flutter/services.dart';

/// Build34: the CameraX session is ENABLED again - but the
/// switch no longer qualifies it. Build32 shipped this path
/// keyed on the bind result alone and the user's handset
/// answered with a "successful" bind that delivered a black
/// preview, no video file and zero analysis frames: a started
/// session is not a live pipeline (device evidence
/// 2026-11-24; the parent-side code audit of the same day is
/// in the project archive). Build33 pinned this switch shut
/// as the emergency rollback. Build34 restores it as what it
/// should always have been - a KILL SWITCH, not a
/// qualification: the record page may attempt the session
/// through [cxSessionAttemptAllowed], but the session owns
/// the page only after the liveness gate ([cxGateVerdict])
/// sees real frames flowing: >= [kCxQualifyFrames] frames
/// inside [kCxQualifyWindowMs] of the bind. Anything less and
/// the page tears the session down and runs the plugin chain,
/// invisibly to the user. Pin this shut again only as a
/// fuse; qualification lives in the gate, never here.
const bool kCxSessionEnabled = true;

/// Whether the record page may even attempt the native
/// session - the ONLY route to CameraX goes through this
/// gate. False on every platform while [kCxSessionEnabled]
/// is false, whatever the platform or the session state.
bool cxSessionAttemptAllowed({required bool isAndroid}) =>
    kCxSessionEnabled && isAndroid;

/// Which capture chain the record page is running. Written to
/// every recording's qc_diag as 'capture_path', so the next
/// live-QC report names its chain instead of guessing.
enum CapturePath { camerax, pluginFallback }

/// The fallback decision, pure and unit-tested: the native
/// session is Android-only, and it owns the page only when it
/// actually started. Build34 semantics: "started" means
/// QUALIFIED - the liveness gate below saw frames flowing.
/// A bind that merely returned ok never reaches this call
/// with sessionStarted true; the page qualifies first, then
/// asks. Anything else - iOS, a bind failure, a missing
/// preview view, a silent session - is the plugin path,
/// unchanged.
CapturePath capturePathFor({
  required bool isAndroid,
  required bool sessionStarted,
}) =>
    (isAndroid && sessionStarted)
        ? CapturePath.camerax
        : CapturePath.pluginFallback;

String capturePathCode(CapturePath p) => switch (p) {
      CapturePath.camerax => 'camerax',
      CapturePath.pluginFallback => 'plugin_fallback',
    };

/// Build34 (item 1): the liveness gate's terms. A bound
/// session must deliver at least this many analysis frames
/// within this many milliseconds of the bind before it may
/// own the record page. The native side throttles frames to
/// ~15 fps, so a live session crosses 3 frames in ~200 ms;
/// 3000 ms is generous headroom for a slow camera open, and
/// far too short for a user to notice the plugin preview
/// arriving instead when the session is dead.
const int kCxQualifyFrames = 3;
const int kCxQualifyWindowMs = 3000;

/// The liveness gate's verdict at one observation point,
/// pure so the boundary cases are unit-tested: [qualified]
/// only when enough frames arrived inside the window;
/// [failed] once the window has passed without them (the
/// page's qualification timer reaches the same conclusion on
/// its own when no further frame ever arrives); [pending]
/// while the window is still open.
enum CxGateState { pending, qualified, failed }

CxGateState cxGateVerdict({
  required int framesReceived,
  required int elapsedMs,
}) {
  if (framesReceived >= kCxQualifyFrames && elapsedMs <= kCxQualifyWindowMs) {
    return CxGateState.qualified;
  }
  if (elapsedMs > kCxQualifyWindowMs) return CxGateState.failed;
  return CxGateState.pending;
}

/// Build34 (item 2): which chain owns a take after a CameraX
/// recording-start attempt. A start that returned ok keeps
/// the take on the native chain; a start that returned false
/// or threw moves THIS take to the plugin chain (the page
/// tears the session down and records through the plugin) -
/// the take is never left running without a recorder behind
/// it, which is exactly how build32 produced a phantom
/// recording with no video file.
CapturePath takeChainAfterCxStart({required bool cxStartOk}) =>
    cxStartOk ? CapturePath.camerax : CapturePath.pluginFallback;

/// One analysis frame from the native session: NV21 bytes in
/// sensor orientation, with the platform-reported rotation
/// that makes them upright - the same shape the plugin's
/// CameraImage path produced after nv21FromYuv420, so both
/// chains feed the identical downstream pipeline.
class CxFrame {
  final Uint8List nv21;
  final int width;
  final int height;
  final int rotationDegrees;
  final int tsMs;
  const CxFrame({
    required this.nv21,
    required this.width,
    required this.height,
    required this.rotationDegrees,
    required this.tsMs,
  });

  /// Parse one EventChannel payload. Anything malformed reads
  /// as null (drop the frame) - a corrupt event must never
  /// reach the pipeline or crash the listener.
  static CxFrame? fromEvent(dynamic e) {
    if (e is! Map) return null;
    final bytes = e['nv21'];
    final w = e['width'];
    final h = e['height'];
    if (bytes is! Uint8List || w is! num || h is! num) return null;
    if (w <= 0 || h <= 0 || bytes.length < w * h * 3 ~/ 2) return null;
    return CxFrame(
      nv21: bytes,
      width: w.toInt(),
      height: h.toInt(),
      rotationDegrees: (e['rotation'] as num?)?.toInt() ?? 270,
      tsMs: (e['tsMs'] as num?)?.toInt() ?? 0,
    );
  }
}

/// The native Recorder's stop outcome (build34, item 4):
/// whether the Finalize event confirmed a complete file,
/// and the Finalize error string when it did not
/// ('record_error_<code>', 'finalize_timeout',
/// 'not_recording', ...). Build32's Dart side read only the
/// bool and threw the error away - one of the reasons its
/// failure could not describe itself. A channel-level
/// failure reads as ok=false with a null error.
class CxStopResult {
  final bool ok;
  final String? error;
  const CxStopResult({required this.ok, this.error});
}

/// Client for the native session. One instance per record
/// page; [startSession] is called once the platform view
/// exists (the native side binds its Preview to that view).
class CameraXCapture {
  static const MethodChannel _method =
      MethodChannel('dizzy_today/camerax');
  static const EventChannel _events =
      EventChannel('dizzy_today/camerax_frames');

  final StreamController<CxFrame> _frames =
      StreamController<CxFrame>.broadcast();
  StreamSubscription<dynamic>? _sub;
  bool _listening = false;

  Stream<CxFrame> get frames => _frames.stream;

  /// Bind the session (the platform view must already exist).
  /// True only when the native side confirms the bind.
  Future<bool> startSession() async {
    try {
      final r = await _method
          .invokeMethod<Map<dynamic, dynamic>>('startSession')
          .timeout(const Duration(seconds: 8));
      if (r?['ok'] != true) return false;
      _listen();
      return true;
    } catch (_) {
      return false;
    }
  }

  void _listen() {
    if (_listening) return;
    _listening = true;
    _sub = _events.receiveBroadcastStream().listen((e) {
      final f = CxFrame.fromEvent(e);
      if (f != null && !_frames.isClosed) _frames.add(f);
    }, onError: (_) {});
  }

  /// Start recording straight into [path] (the record store's
  /// own media file - no temp copy step on this path).
  Future<bool> startRecording(String path) async {
    try {
      return await _method
              .invokeMethod<bool>('startRecording', {'path': path}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Stop recording; ok only when the native side's Finalize
  /// event confirmed a complete file at the requested path.
  /// The Finalize error string rides along (item 4) - the
  /// caller lands it in qc_diag.
  Future<CxStopResult> stopRecording() async {
    try {
      final r = await _method
          .invokeMethod<Map<dynamic, dynamic>>('stopRecording')
          .timeout(const Duration(seconds: 10));
      return CxStopResult(
          ok: r?['ok'] == true, error: r?['error'] as String?);
    } catch (_) {
      return const CxStopResult(ok: false);
    }
  }

  /// The asynchronous camera-open error code the native side
  /// observed from CameraState (item 1's observer), or null
  /// when the camera reported no error - or the session is
  /// gone, in which case there is nothing to add to what the
  /// caller already harvested.
  Future<int?> cameraStateError() async {
    try {
      final r = await _method
          .invokeMethod<Map<dynamic, dynamic>>('sessionDiag')
          .timeout(const Duration(seconds: 3));
      return (r?['camera_error'] as num?)?.toInt();
    } catch (_) {
      return null;
    }
  }

  /// Best-effort exposure/focus hold (the CameraX counterpart
  /// of the plugin path's locked exposure + focus modes).
  Future<bool> lockCapture(bool locked) async {
    try {
      return await _method
              .invokeMethod<bool>('lockCapture', {'locked': locked}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> stopSession() async {
    try {
      await _method.invokeMethod<void>('stopSession');
    } catch (_) {}
  }

  void dispose() {
    _sub?.cancel();
    stopSession();
    if (!_frames.isClosed) _frames.close();
  }
}
