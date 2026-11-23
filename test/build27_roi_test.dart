// Build27 item 2 tests: the fixed eye-area ROI crop.
//
// The crop is the MEDIAN per-frame eye box, expanded around its
// centre. Pinned here: the geometry (incl. expansion + clamping),
// robustness against wild frames (median, not mean), and the two
// no-data roads - no frames at all, and frames without any eye
// points - both of which must yield null so the switch disables
// with an explanation instead of zooming somewhere invented.

import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/replay.dart';
import 'package:flutter_test/flutter_test.dart';

/// One frame whose six eye points span x 0.32-0.68, y 0.38-0.46
/// (plus an optional uniform shift).
FrameLandmarks strip(int t, {double dx = 0, double dy = 0}) => FrameLandmarks(
      tMs: t,
      canthusLi: Pt(0.32 + dx, 0.38 + dy),
      canthusLo: Pt(0.44 + dx, 0.46 + dy),
      canthusRi: Pt(0.56 + dx, 0.46 + dy),
      canthusRo: Pt(0.68 + dx, 0.38 + dy),
      irisL: Pt(0.40 + dx, 0.41 + dy),
      irisR: Pt(0.60 + dx, 0.41 + dy),
    );

void main() {
  group('eyeRoiRect with landmarks', () {
    test('median box expanded around its centre', () {
      final frames = [for (var i = 0; i < 5; i++) strip(i * 50)];
      final roi = eyeRoiRect(frames)!;
      // w 0.36 * 1.9 = 0.684 around cx 0.50 -> left 0.158
      expect(roi.left, closeTo(0.158, 1e-9));
      expect(roi.width, closeTo(0.684, 1e-9));
      // h 0.08 * 3.2 = 0.256 around cy 0.42 -> top 0.292
      expect(roi.top, closeTo(0.292, 1e-9));
      expect(roi.height, closeTo(0.256, 1e-9));
    });

    test('a wild frame cannot drag the median box', () {
      final frames = [
        for (var i = 0; i < 4; i++) strip(i * 50),
        strip(999, dx: -0.30, dy: -0.36), // tracking-loss garbage
        strip(1000),
      ];
      final roi = eyeRoiRect(frames)!;
      expect(roi.left, closeTo(0.158, 1e-9));
      expect(roi.top, closeTo(0.292, 1e-9));
    });

    test('expansion clamps inside the frame', () {
      // Eye strip near the top-left corner.
      final frames = [for (var i = 0; i < 3; i++) strip(i * 50, dx: -0.28, dy: -0.34)];
      final roi = eyeRoiRect(frames)!;
      expect(roi.left, greaterThanOrEqualTo(0));
      expect(roi.top, greaterThanOrEqualTo(0));
      expect(roi.left + roi.width, lessThanOrEqualTo(1.0 + 1e-9));
      expect(roi.top + roi.height, lessThanOrEqualTo(1.0 + 1e-9));
      // The eye strip itself (x 0.04-0.40, y 0.04-0.12) stays inside.
      expect(roi.left, lessThanOrEqualTo(0.04));
      expect(roi.top, lessThanOrEqualTo(0.04));
      expect(roi.left + roi.width, greaterThanOrEqualTo(0.40));
      expect(roi.top + roi.height, greaterThanOrEqualTo(0.12));
    });

    test('frames without points are skipped, not averaged in', () {
      final frames = [
        strip(0),
        const FrameLandmarks(tMs: 50), // blink: no points at all
        strip(100),
      ];
      final roi = eyeRoiRect(frames)!;
      expect(roi.left, closeTo(0.158, 1e-9));
    });
  });

  group('eyeRoiRect without landmarks', () {
    test('empty series -> null', () {
      expect(eyeRoiRect(const []), isNull);
    });
    test('frames but no eye points -> null', () {
      final frames = [
        const FrameLandmarks(tMs: 0, confidence: 0.9),
        const FrameLandmarks(tMs: 50, confidence: 0.9),
      ];
      expect(eyeRoiRect(frames), isNull);
    });
    test('degenerate zero-area box -> null', () {
      final frames = [
        for (var i = 0; i < 3; i++)
          const FrameLandmarks(tMs: 0, irisL: Pt(0.5, 0.4)),
      ];
      expect(eyeRoiRect(frames), isNull);
    });
  });
}
