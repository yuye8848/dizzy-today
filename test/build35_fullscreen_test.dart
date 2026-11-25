// Build35, item C: the detail player's dead top-right button.
//
// Device report (2026-11-25 09:08): on the record detail pages,
// the button at the video's top-right (dark circle, corners+dot
// icon) did nothing when tapped. Code adjudication: that button
// was the ROI zoom viewport's RESET-VIEW control (build29) -
// Icons.center_focus_strong over the zoom surface. It was never
// a fullscreen button (none existed); its handler DID fire, but
// resetting an already-home pan window is a semantic no-op with
// zero visible feedback, so on device it read as dead.
//
// Fix: a REAL fullscreen entry (Icons.fullscreen) at the top
// right of the player, pushing a fullscreen page that hosts the
// SAME VideoPlayerController - position and speed preserved by
// construction, no second controller - landscape + immersive,
// exited via its exit button or the system back; and the reset
// button moved to the top-left so the two never collide. These
// tests assert the tap visibly enters and exits fullscreen - a
// silent no-op fails them.

import 'dart:io';

import 'package:dizzy_today/head_pose_view.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_video_platform.dart';

void main() {
  late Directory docsDir;
  late File videoFile;
  late FakeVideoPlayerPlatform platform;
  const stamp = 515151;

  Widget wrap(Widget child) => MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        home: Scaffold(body: ListView(children: [child])),
      );

  setUp(() async {
    docsDir = await Directory.systemTemp.createTemp('b35_fs');
    final mediaDir = Directory('${docsDir.path}/media/proto');
    await mediaDir.create(recursive: true);
    videoFile = File('${mediaDir.path}/$stamp.mp4');
    await videoFile.writeAsBytes(List.filled(64, 7));
    platform = FakeVideoPlayerPlatform();
    VideoPlayerPlatform.instance = platform;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => docsDir.path);
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'), null);
    await docsDir.delete(recursive: true);
  });

  Future<void> pumpPlayer(WidgetTester tester) async {
    // The inline player is tall (portrait video at full width,
    // plus transport row and zoom tile): give the test a viewport
    // it actually fits, so taps land on screen.
    tester.view.physicalSize = const Size(800, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(wrap(
        VideoWithHeadPose(path: videoFile.path, stamp: stamp)));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('fullscreen button enters a real fullscreen page and the '
      'exit button returns to the same player', (tester) async {
    await pumpPlayer(tester);
    expect(find.byKey(fullscreenButtonKey), findsOneWidget);
    expect(platform.createCount, 1);

    // Move the playhead first (frame-step forward): the
    // fullscreen page must inherit THIS position.
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    expect(platform.calls.where((c) => c.startsWith('seek:')).length, 1);

    await tester.tap(find.byKey(fullscreenButtonKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(fullscreenPageKey), findsOneWidget,
        reason: 'tapping the button must visibly enter fullscreen');
    expect(find.byKey(fullscreenExitKey), findsOneWidget);
    expect(platform.createCount, 1,
        reason: 'fullscreen must host the same controller, never a second one');

    await tester.tap(find.byKey(fullscreenExitKey));
    await tester.pumpAndSettle(const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 30));
    expect(find.byKey(fullscreenPageKey), findsNothing);
    expect(find.byType(VideoWithHeadPose), findsOneWidget,
        reason: 'exit returns to the original detail player');

    // The original player is alive and still seeks - the round
    // trip neither disposed nor replaced it.
    await tester.tap(find.byIcon(Icons.skip_next));
    await tester.pump();
    expect(platform.calls.where((c) => c.startsWith('seek:')).length, 2);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('system back also leaves fullscreen', (tester) async {
    await pumpPlayer(tester);
    await tester.tap(find.byKey(fullscreenButtonKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byKey(fullscreenPageKey), findsOneWidget);
    // tester.pageBack() only taps a Material/Cupertino back
    // BUTTON in this Flutter version - the fullscreen page has
    // none (its exit is an icon button) - so the system back is
    // dispatched through the binding, as the OS would.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle(const Duration(milliseconds: 50),
        EnginePhase.sendSemanticsUpdate, const Duration(seconds: 30));
    expect(find.byKey(fullscreenPageKey), findsNothing);
    expect(find.byType(VideoWithHeadPose), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
