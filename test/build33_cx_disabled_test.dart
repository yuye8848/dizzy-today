// Build33: emergency rollback of the recording capture path.
//
// Device evidence (2026-11-24, build32 on the user's handset):
// the CameraX session reported a successful bind - so the
// build32 watchdog, which only watched the start signal,
// never fell back - yet the preview stayed black, the
// Recorder produced no video file at all and zero analysis
// frames arrived. The take came back with 0 frames and no
// verdict: a started session is not a live pipeline.
//
// The rollback restores the build31 plugin chain wholesale
// (CameraController + startVideoRecording + startImageStream
// guidance). The CxSession code stays in the tree but the
// record page's single gate to it, cxSessionAttemptAllowed,
// is pinned shut by the kCxSessionEnabled hard switch. What
// is pinned here is exactly that gate and its consequence for
// the path the page can land on; the native session itself
// is not exercised (it is unreachable, which is the point).
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/camerax_capture.dart';

void main() {
  group('build33 hard switch (CameraX unreachable)', () {
    test('the switch itself is off', () {
      expect(kCxSessionEnabled, isFalse);
    });

    test('the attempt gate is shut on android', () {
      expect(cxSessionAttemptAllowed(isAndroid: true), isFalse);
    });

    test('the attempt gate is shut off android', () {
      expect(cxSessionAttemptAllowed(isAndroid: false), isFalse);
    });

    test('with the gate shut the page can only land on the plugin path',
        () {
      // The composition the record page lives by: it attempts
      // the native session only through the gate; with no
      // attempt, no session can start, and the path stays the
      // field's initial pluginFallback - even a hypothetical
      // "started" session cannot be selected, because the
      // selection is never reached.
      for (final isAndroid in [true, false]) {
        final landed = cxSessionAttemptAllowed(isAndroid: isAndroid)
            ? capturePathFor(isAndroid: isAndroid, sessionStarted: true)
            : CapturePath.pluginFallback;
        expect(landed, CapturePath.pluginFallback,
            reason: 'isAndroid=$isAndroid must land on the plugin path');
        expect(capturePathCode(landed), 'plugin_fallback',
            reason: 'qc_diag must name the plugin chain honestly');
      }
    });
  });
}
