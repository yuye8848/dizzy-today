// Build34 (item 1): the CameraX liveness gate.
//
// Build32's qualification signal was the bind result, and on
// the user's handset the bind "succeeded" while the session
// delivered a black preview, zero analysis frames and no
// video file at all. Build34 qualifies the session on frame
// flow alone: >= kCxQualifyFrames frames inside
// kCxQualifyWindowMs of the bind, judged by the pure
// cxGateVerdict. These tests pin the verdict's boundary
// cases; the page wiring (count frames off the EventChannel,
// tear down on the timer) is in main.dart and is exercised
// only on device - nothing here pretends otherwise.
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/camerax_capture.dart';

void main() {
  group('cxGateVerdict (liveness by frame flow)', () {
    test('no frames inside the window is still pending', () {
      expect(cxGateVerdict(framesReceived: 0, elapsedMs: 0),
          CxGateState.pending);
      expect(
          cxGateVerdict(framesReceived: 0, elapsedMs: kCxQualifyWindowMs),
          CxGateState.pending,
          reason: 'the window edge itself has not yet passed');
    });

    test('the window passing without enough frames is failed', () {
      expect(
          cxGateVerdict(framesReceived: 0, elapsedMs: kCxQualifyWindowMs + 1),
          CxGateState.failed);
      expect(
          cxGateVerdict(
              framesReceived: kCxQualifyFrames - 1,
              elapsedMs: kCxQualifyWindowMs + 1),
          CxGateState.failed,
          reason: 'one frame short is still a dead session');
    });

    test('enough frames inside the window qualifies', () {
      expect(cxGateVerdict(framesReceived: kCxQualifyFrames, elapsedMs: 200),
          CxGateState.qualified);
      expect(
          cxGateVerdict(
              framesReceived: kCxQualifyFrames, elapsedMs: kCxQualifyWindowMs),
          CxGateState.qualified,
          reason: 'the third frame on the window edge still counts');
      expect(
          cxGateVerdict(framesReceived: kCxQualifyFrames + 10, elapsedMs: 900),
          CxGateState.qualified);
    });

    test('frames that arrive only after the window do not qualify', () {
      // The build32 shape, one step later: a session that
      // eventually stirs must not retroactively own a page
      // that already fell back - the verdict at the late
      // observation point is failed, and the page's timer has
      // in any case torn the session down at the window edge.
      expect(
          cxGateVerdict(
              framesReceived: kCxQualifyFrames,
              elapsedMs: kCxQualifyWindowMs + 1),
          CxGateState.failed);
    });

    test('partial flow inside the window is pending, not qualified', () {
      expect(cxGateVerdict(framesReceived: 1, elapsedMs: 100),
          CxGateState.pending);
      expect(
          cxGateVerdict(framesReceived: kCxQualifyFrames - 1, elapsedMs: 2900),
          CxGateState.pending);
    });

    test('the terms are the shipped ones', () {
      // The native side forwards at ~15 fps: 3 frames is
      // ~200 ms of real flow, and 3000 ms is the whole
      // qualification budget the page waits before falling
      // back. Pinning the constants keeps a silent retune
      // from re-opening the build32 hole.
      expect(kCxQualifyFrames, 3);
      expect(kCxQualifyWindowMs, 3000);
    });
  });
}
