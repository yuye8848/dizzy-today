// Build29 item 1: the storage -> display geometry conversion the
// ROI zoom stands on. Device evidence 2026-11-23 (build28): with
// the eye zoom on, the window showed the chin/neck - build27 laid
// the crop out in the mp4's STORAGE aspect (1280x720) while the
// landmarks live in the upright DISPLAY frame (720x1280). These
// tests pin the conversion for the real size/rotation
// combinations front-camera recordings actually carry, so the
// landing is arithmetic, not eyeballing.
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/replay.dart';

void main() {
  group('videoDisplaySize', () {
    test('portrait front-cam: 1280x720 storage + 90 deg -> 720x1280', () {
      final d = videoDisplaySize(
          storageWidth: 1280, storageHeight: 720, rotationCorrection: 90);
      expect(d.width, 720);
      expect(d.height, 1280);
      expect(d.aspect, closeTo(0.5625, 1e-9));
    });

    test('1280x720 + 270 deg swaps the same way', () {
      final d = videoDisplaySize(
          storageWidth: 1280, storageHeight: 720, rotationCorrection: 270);
      expect(d.width, 720);
      expect(d.height, 1280);
      expect(d.aspect, closeTo(0.5625, 1e-9));
    });

    test('negative rotation is normalized (-90 == 270)', () {
      final d = videoDisplaySize(
          storageWidth: 1280, storageHeight: 720, rotationCorrection: -90);
      expect(d.width, 720);
      expect(d.height, 1280);
    });

    test('1920x1080 + 90 -> 1080x1920', () {
      final d = videoDisplaySize(
          storageWidth: 1920, storageHeight: 1080, rotationCorrection: 90);
      expect(d.width, 1080);
      expect(d.height, 1920);
      expect(d.aspect, closeTo(0.5625, 1e-9));
    });

    test('rotation 0 and 180 leave the coded size untouched', () {
      for (final rot in [0, 180]) {
        final d = videoDisplaySize(
            storageWidth: 1280, storageHeight: 720, rotationCorrection: rot);
        expect(d.width, 1280, reason: 'rot $rot');
        expect(d.height, 720, reason: 'rot $rot');
        expect(d.aspect, closeTo(16 / 9, 1e-9), reason: 'rot $rot');
      }
    });

    test('an already-upright coded size passes through', () {
      final d = videoDisplaySize(
          storageWidth: 720, storageHeight: 1280, rotationCorrection: 0);
      expect(d.width, 720);
      expect(d.height, 1280);
      expect(d.aspect, closeTo(0.5625, 1e-9));
    });

    test('uninitialized size falls back to aspect 1.0, never NaN', () {
      final d = videoDisplaySize(
          storageWidth: 0, storageHeight: 0, rotationCorrection: 90);
      expect(d.aspect, 1.0);
    });
  });

  group('roiZoomLayout', () {
    // A realistic eye window in display fractions (both eyes with
    // brow context, upper-middle of a portrait frame).
    const window = (left: 0.10, top: 0.18, width: 0.80, height: 0.30);

    test('window edges map exactly onto the viewport', () {
      final l = roiZoomLayout(
          viewportWidth: 360, displayAspect: 0.5625, window: window);
      expect(l.scaledWidth, closeTo(450, 1e-9));
      expect(l.scaledHeight, closeTo(800, 1e-9));
      // Left/top edges at the viewport origin, right edge at the
      // viewport width, bottom edge at the viewport height.
      expect(window.left * l.scaledWidth + l.offsetX, closeTo(0, 1e-9));
      expect((window.left + window.width) * l.scaledWidth + l.offsetX,
          closeTo(360, 1e-9));
      expect(window.top * l.scaledHeight + l.offsetY, closeTo(0, 1e-9));
      expect((window.top + window.height) * l.scaledHeight + l.offsetY,
          closeTo(l.viewportHeight, 1e-9));
      expect(l.viewportHeight, closeTo(240, 1e-9));
    });

    test('the scaled frame keeps the DISPLAY aspect by construction', () {
      final l = roiZoomLayout(
          viewportWidth: 300, displayAspect: 0.5625, window: window);
      expect(l.scaledWidth / l.scaledHeight, closeTo(0.5625, 1e-9));
    });

    test('regression: storage aspect shrinks the height by (16/9)^2', () {
      // The build27 bug in one number: laying the same window out
      // at the storage aspect (16/9) instead of the display aspect
      // (9/16) makes the scaled frame ~3.16x too short, so a
      // window aimed at the eyes (top 0.18 of the frame) renders
      // content from far below them.
      final good = roiZoomLayout(
          viewportWidth: 360, displayAspect: 9 / 16, window: window);
      final buggy = roiZoomLayout(
          viewportWidth: 360, displayAspect: 16 / 9, window: window);
      expect(good.scaledHeight / buggy.scaledHeight,
          closeTo((16 / 9) * (16 / 9), 0.01));
    });

    test('edge mapping holds across size/rotation combinations', () {
      final combos = <(double, double, int)>[
        (1280, 720, 90),
        (1280, 720, 270),
        (1920, 1080, 90),
        (1280, 720, 0),
        (720, 1280, 0),
      ];
      for (final (sw, sh, rot) in combos) {
        final d = videoDisplaySize(
            storageWidth: sw, storageHeight: sh, rotationCorrection: rot);
        final l = roiZoomLayout(
            viewportWidth: 320, displayAspect: d.aspect, window: window);
        expect((window.left + window.width) * l.scaledWidth + l.offsetX,
            closeTo(320, 1e-6),
            reason: '$sw x $sh rot $rot');
        expect((window.top + window.height) * l.scaledHeight + l.offsetY,
            closeTo(l.viewportHeight, 1e-6),
            reason: '$sw x $sh rot $rot');
        expect(l.scaledWidth / l.scaledHeight, closeTo(d.aspect, 1e-9),
            reason: '$sw x $sh rot $rot');
      }
    });
  });
}
