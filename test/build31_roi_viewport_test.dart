// Build31 item 3: the zoom viewport's height. Device
// evidence (user, build30): with the eye zoom on, the video
// showed as a thin strip with only a sliver of the eye area -
// "the zoomed picture is not displayed on the screen". The
// build29 geometry was faithful; the problem is the WINDOW:
// eyeRoiRect's median box spans nearly collinear landmarks,
// so the crop is a few percent of the frame tall and most of
// it wide - an 8:1-or-worse display aspect, rendered at full
// width as a slit. zoomDisplayWindow grows the window
// vertically (centre and width kept, clamped in-frame) to a
// display aspect of at most 2:1, and the viewport adopts
// that aspect: never shorter than half its width, the whole
// eye region visible. Windows already usable (including the
// build29 test window) pass through byte-identical.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/head_pose_view.dart';
import 'package:dizzy_today/replay.dart';

void main() {
  group('zoomDisplayWindow', () {
    test('a window already under the cap passes through untouched', () {
      const w = (left: 0.10, top: 0.18, width: 0.80, height: 0.30);
      // Display aspect (0.80/0.30) * 0.5625 = 1.5 <= 2.0.
      expect(zoomDisplayWindow(w, 0.5625), w);
    });

    test('a slit window grows vertically around its centre', () {
      const w = (left: 0.10, top: 0.40, width: 0.75, height: 0.05);
      final z = zoomDisplayWindow(w, 0.5625);
      // Target height: 0.75 * 0.5625 / 2 = 0.2109375, centred
      // on 0.425 -> top 0.31953125. Width and left untouched.
      expect(z.left, 0.10);
      expect(z.width, 0.75);
      expect(z.height, closeTo(0.2109375, 1e-9));
      expect(z.top, closeTo(0.31953125, 1e-9));
      // The result's display aspect is exactly the cap.
      expect(z.width / z.height * 0.5625, closeTo(2.0, 1e-9));
    });

    test('expansion clamps inside the frame at both edges', () {
      const topSlit = (left: 0.10, top: 0.0, width: 0.80, height: 0.04);
      final zt = zoomDisplayWindow(topSlit, 0.5625);
      expect(zt.top, 0.0);
      expect(zt.height, closeTo(0.225, 1e-9));
      const bottomSlit = (left: 0.10, top: 0.96, width: 0.80, height: 0.04);
      final zb = zoomDisplayWindow(bottomSlit, 0.5625);
      expect(zb.top + zb.height, closeTo(1.0, 1e-9));
      expect(zb.height, closeTo(0.225, 1e-9));
    });

    test('an extreme window caps at the full frame height', () {
      const w = (left: 0.0, top: 0.40, width: 1.0, height: 0.10);
      final z = zoomDisplayWindow(w, 1.78, maxAspect: 1.5);
      expect(z.height, 1.0);
      expect(z.top, 0.0);
    });
  });

  group('RoiZoomViewport with a slit eye crop', () {
    // A realistic build30 eye crop: most of the width, a
    // twentieth of the height, mid-frame.
    const slit = (left: 0.10, top: 0.40, width: 0.75, height: 0.05);
    const videoKey = Key('video');

    Widget host() {
      return MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: RoiZoomViewport(
              displayAspect: 0.5625,
              initialWindow: slit,
              resetTooltip: 'Reset eye view',
              builder: (w, h) =>
                  Container(key: videoKey, color: Colors.red),
            ),
          ),
        ),
      );
    }

    testWidgets('the viewport is half as tall as wide, not a slit',
        (tester) async {
      await tester.pumpWidget(host());
      await tester.pump();
      final vpSize = tester.getSize(find.byType(RoiZoomViewport));
      expect(vpSize.width, 800);
      expect(vpSize.height, closeTo(400, 1e-6),
          reason: 'viewport adopts the expanded window aspect (2:1)');
      // The video is scaled from the expanded window: scaledW
      // = 800 / 0.75, and the window's expanded top maps to the
      // viewport origin.
      final video = tester.getSize(find.byKey(videoKey));
      expect(video.width, closeTo(800 / 0.75, 1e-6));
      final off = tester.getTopLeft(find.byKey(videoKey)) -
          tester.getTopLeft(find.byType(RoiZoomViewport));
      expect(off.dx, closeTo(-0.10 * 800 / 0.75, 1e-6));
      expect(off.dy, closeTo(-0.31953125 * (800 / 0.75) / 0.5625, 1e-6));
    });

    testWidgets('pan still works and reset returns to the expanded window',
        (tester) async {
      await tester.pumpWidget(host());
      await tester.pump();
      Offset off() => tester.getTopLeft(find.byKey(videoKey)) -
          tester.getTopLeft(find.byType(RoiZoomViewport));
      final before = off();
      await tester.dragFrom(const Offset(400, 200), const Offset(-80, -40));
      await tester.pump();
      expect(off(), isNot(equals(before)));
      await tester.tap(find.byIcon(Icons.center_focus_strong));
      await tester.pump();
      expect(off().dx, closeTo(before.dx, 1e-6));
      expect(off().dy, closeTo(before.dy, 1e-6));
    });
  });
}
