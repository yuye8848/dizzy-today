// Build29 item 2: the zoomed view must be pannable (device
// evidence 2026-11-23: "when zoomed I cannot swipe to look
// around") without breaking the page's own scrolling, and one
// tap must return to the eye crop.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/head_pose_view.dart';
import 'package:dizzy_today/replay.dart';

void main() {
  group('shiftedRoiWindow', () {
    const w = (left: 0.10, top: 0.18, width: 0.80, height: 0.30);

    test('moves by the delta and keeps its size', () {
      final r = shiftedRoiWindow(w, 0.05, 0.10);
      expect(r.left, closeTo(0.15, 1e-9));
      expect(r.top, closeTo(0.28, 1e-9));
      expect(r.width, 0.80);
      expect(r.height, 0.30);
    });

    test('clamps at all four frame edges', () {
      expect(shiftedRoiWindow(w, -1.0, 0).left, 0.0);
      expect(shiftedRoiWindow(w, 0, -1.0).top, 0.0);
      expect(shiftedRoiWindow(w, 1.0, 0).left, closeTo(0.20, 1e-9));
      expect(shiftedRoiWindow(w, 0, 1.0).top, closeTo(0.70, 1e-9));
    });

    test('a full-span window cannot move on that axis', () {
      const full = (left: 0.0, top: 0.0, width: 1.0, height: 1.0);
      final r = shiftedRoiWindow(full, 0.4, -0.4);
      expect(r.left, 0.0);
      expect(r.top, 0.0);
    });
  });

  group('RoiZoomViewport', () {
    const window = (left: 0.10, top: 0.18, width: 0.80, height: 0.30);
    const videoKey = Key('video');

    Widget host({bool inList = false}) {
      final viewport = RoiZoomViewport(
        displayAspect: 0.5625,
        initialWindow: window,
        resetTooltip: 'Reset eye view',
        builder: (w, h) => Container(key: videoKey, color: Colors.red),
      );
      return MaterialApp(
        home: Scaffold(
          body: inList
              ? ListView(children: [
                  viewport,
                  Container(key: const Key('below'), height: 2000),
                ])
              : Align(alignment: Alignment.topLeft, child: viewport),
        ),
      );
    }

    Offset videoOffset(WidgetTester tester) =>
        tester.getTopLeft(find.byKey(videoKey)) -
        tester.getTopLeft(find.byType(RoiZoomViewport));

    testWidgets('opens on the eye window, sized in display space',
        (tester) async {
      await tester.pumpWidget(host());
      await tester.pump();
      // scaledW = 800/0.8 (test surface is 800 wide), scaledH =
      // scaledW / 0.5625; window origin maps to (-0.10, -0.18) of
      // the scaled frame.
      final size = tester.getSize(find.byKey(videoKey));
      expect(size.width, closeTo(1000, 1e-6));
      expect(size.height, closeTo(1000 / 0.5625, 1e-6));
      final off = videoOffset(tester);
      expect(off.dx, closeTo(-100, 1e-6));
      expect(off.dy, closeTo(-0.18 * 1000 / 0.5625, 1e-6));
      final vpSize = tester.getSize(find.byType(RoiZoomViewport));
      expect(vpSize.height, closeTo(0.30 * 1000 / 0.5625, 1e-6));
    });

    testWidgets('dragging pans the window, clamped at the frame edge',
        (tester) async {
      await tester.pumpWidget(host());
      await tester.pump();
      final before = videoOffset(tester);
      // Drag from a point inside the visible viewport (the video
      // box's own centre sits below the clip region).
      await tester.dragFrom(const Offset(400, 200), const Offset(-60, 0));
      await tester.pump();
      final after = videoOffset(tester);
      expect(after.dx, lessThan(before.dx - 30),
          reason: 'content follows the finger left');
      expect(after.dy, closeTo(before.dy, 1e-6));
      // A huge drag lands exactly on the clamp: window.left =
      // 1 - 0.8 = 0.2 -> offsetX = -0.2 * scaledW.
      await tester.dragFrom(const Offset(400, 200), const Offset(-5000, 0));
      await tester.pump();
      final clamped = videoOffset(tester);
      expect(clamped.dx, closeTo(-200, 1e-6));
    });

    testWidgets('the reset button returns to the eye crop', (tester) async {
      await tester.pumpWidget(host());
      await tester.pump();
      final before = videoOffset(tester);
      await tester.dragFrom(const Offset(400, 200), const Offset(-120, -120));
      await tester.pump();
      expect(videoOffset(tester), isNot(equals(before)));
      await tester.tap(find.byIcon(Icons.center_focus_strong));
      await tester.pump();
      final restored = videoOffset(tester);
      expect(restored.dx, closeTo(before.dx, 1e-6));
      expect(restored.dy, closeTo(before.dy, 1e-6));
    });

    testWidgets('drag on the video pans; drag below scrolls the page',
        (tester) async {
      await tester.pumpWidget(host(inList: true));
      await tester.pump();
      final belowBefore = tester.getTopLeft(find.byKey(const Key('below')));
      // Drag starting on the video (well inside its viewport):
      // the page must NOT scroll.
      await tester.dragFrom(const Offset(400, 200), const Offset(0, -200));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(const Key('below'))),
          equals(belowBefore),
          reason: 'video drags belong to the pan, not the page');
      // Drag starting below the video (its visible strip under
      // the 533-high viewport): the page scrolls.
      await tester.dragFrom(const Offset(400, 570), const Offset(0, -200));
      await tester.pump();
      expect(tester.getTopLeft(find.byKey(const Key('below'))).dy,
          lessThan(belowBefore.dy),
          reason: 'page drags still scroll');
    });
  });
}
