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
// Build33 pinned the attempt shut (kCxSessionEnabled false)
// and restored the build31 plugin chain wholesale. Build34
// superseded that pin: the switch is back on as a kill
// switch only, and qualification moved to the liveness gate
// (cxGateVerdict - pinned in build34_liveness_gate_test.dart).
// This file now pins the build34 semantics of the same
// surface it pinned for build33: the attempt gate, and the
// landing path the page can reach through it. The native
// session itself is not exercised off-device.
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/camerax_capture.dart';

void main() {
  group('build34 kill switch + attempt gate (was: build33 pin)', () {
    test('the switch is on - it is a fuse, not the qualification', () {
      expect(kCxSessionEnabled, isTrue);
    });

    test('the attempt gate is open on android', () {
      expect(cxSessionAttemptAllowed(isAndroid: true), isTrue);
    });

    test('the attempt gate stays shut off android', () {
      expect(cxSessionAttemptAllowed(isAndroid: false), isFalse);
    });

    test('an attempt alone lands nowhere: qualification decides', () {
      // The composition the record page lives by in build34:
      // it may ATTEMPT the session through the gate, but the
      // camerax chain is selected only when the liveness gate
      // qualifies the session (real frames inside the
      // window). An attempt whose frames never come - or a
      // platform that never attempts - lands on the plugin
      // path, and qc_diag names it honestly.
      for (final isAndroid in [true, false]) {
        final attempted = cxSessionAttemptAllowed(isAndroid: isAndroid);
        for (final qualified in [true, false]) {
          final landed = (attempted && qualified)
              ? capturePathFor(isAndroid: isAndroid, sessionStarted: true)
              : CapturePath.pluginFallback;
          if (isAndroid && qualified) {
            expect(landed, CapturePath.camerax,
                reason: 'android + qualified session is the native chain');
            expect(capturePathCode(landed), 'camerax');
          } else {
            expect(landed, CapturePath.pluginFallback,
                reason:
                    'isAndroid=$isAndroid qualified=$qualified must land on the plugin path');
            expect(capturePathCode(landed), 'plugin_fallback',
                reason: 'qc_diag must name the plugin chain honestly');
          }
        }
      }
    });
  });
}
