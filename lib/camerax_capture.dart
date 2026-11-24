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

/// Build33: the CameraX session is DISABLED by hard switch.
///
/// Device evidence (2026-11-24, build32 on the user's handset):
/// the session reported a successful bind - so the build32
/// watchdog, which only watched the start signal, never fell
/// back - yet the preview stayed black, the Recorder produced
/// no file at all and zero analysis frames arrived. A started
/// session is not a live pipeline, and a watchdog keyed on the
/// start signal cannot tell the difference. Until the session
/// can be re-qualified against a liveness signal (frames
/// actually flowing, a finalized recording file), the record
/// page must never select it. [cxSessionAttemptAllowed] is
/// the single gate the page consults and it is pinned shut
/// here; the session code stays in the tree for that future
/// re-qualification, unreachable from the record page.
const bool kCxSessionEnabled = false;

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
/// actually started. Anything else - iOS, a bind failure, a
/// missing preview view - is the plugin path, unchanged.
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

  /// Stop recording; true only when the native side's Finalize
  /// event confirmed a complete file at the requested path.
  Future<bool> stopRecording() async {
    try {
      final r = await _method
          .invokeMethod<Map<dynamic, dynamic>>('stopRecording')
          .timeout(const Duration(seconds: 10));
      return r?['ok'] == true;
    } catch (_) {
      return false;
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
