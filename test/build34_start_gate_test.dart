// Build34 (item 2): the recording-start hard gate.
//
// Build32's phantom take was born here: the CameraX start
// returned false, the page nulled the video path and carried
// on "recording" - timer running, gaze script playing, no
// recorder behind any of it. Build34 makes a failed start a
// decision, not a slide:
//   * a failed Cx start flips the take to the plugin chain
//     (pure decision: takeChainAfterCxStart, pinned below);
//   * a take whose video starts on NEITHER chain is aborted
//     on the spot - draft meta deleted, recording state left,
//     blocking dialog shown (page-level test below, plugin
//     chain: its start is injected as failing).
// The Cx chain itself needs the native session and is not
// exercised off-device; nothing here pretends otherwise.

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dizzy_today/camerax_capture.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// A camera platform whose video start always fails - the
/// plugin-chain half of the build32 phantom, injected.
class StartFailingCameraPlatform extends CameraPlatform {
  static Stream<T> _silent<T>() => StreamController<T>().stream;

  @override
  Future<List<CameraDescription>> availableCameras() async => const [
        CameraDescription(
            name: 'fake-front',
            lensDirection: CameraLensDirection.front,
            sensorOrientation: 270),
      ];

  @override
  Future<int> createCameraWithSettings(
          CameraDescription description, MediaSettings mediaSettings) async =>
      0;

  @override
  Future<void> initializeCamera(int cameraId,
      {ImageFormatGroup imageFormatGroup = ImageFormatGroup.unknown}) async {}

  @override
  Stream<CameraInitializedEvent> onCameraInitialized(int cameraId) =>
      Stream.value(CameraInitializedEvent(
          cameraId, 1280, 720, ExposureMode.auto, false, FocusMode.auto, false));

  @override
  Stream<CameraErrorEvent> onCameraError(int cameraId) => _silent();

  @override
  Stream<CameraClosingEvent> onCameraClosing(int cameraId) => _silent();

  @override
  Stream<DeviceOrientationChangedEvent> onDeviceOrientationChanged() =>
      _silent();

  @override
  Stream<VideoRecordedEvent> onVideoRecordedEvent(int cameraId) => _silent();

  @override
  Future<void> lockCaptureOrientation(
      int cameraId, DeviceOrientation orientation) async {}

  @override
  Future<void> unlockCaptureOrientation(int cameraId) async {}

  @override
  Future<void> prepareForVideoRecording() async {}

  @override
  Future<void> startVideoCapturing(VideoCaptureOptions options) async =>
      throw CameraException('injected', 'video start failed');

  @override
  Future<XFile> stopVideoRecording(int cameraId) async =>
      XFile('/nonexistent/never-recorded.mp4');

  @override
  Stream<CameraImageData> onStreamedFrameAvailable(int cameraId,
          {CameraImageStreamOptions? options}) =>
      _silent();

  @override
  Future<void> setExposureMode(int cameraId, ExposureMode mode) async {}

  @override
  Future<void> setFocusMode(int cameraId, FocusMode mode) async {}

  @override
  Future<void> dispose(int cameraId) async {}

  @override
  bool supportsImageStreaming() => true;

  @override
  Widget buildPreview(int cameraId) => const SizedBox.expand();
}

Widget _wrap(Widget page) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      home: page,
    );

/// Alternate fake-zone pumps with real-async windows until
/// [cond] holds (the build24 harness pattern: real IO does
/// not complete inside the fake-async zone).
Future<void> settleUntil(WidgetTester tester, bool Function() cond,
    {int tries = 200, String what = 'condition'}) async {
  for (var i = 0; i < tries; i++) {
    if (cond()) return;
    await tester.pump(const Duration(milliseconds: 50));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  }
  final texts = find
      .byType(Text)
      .evaluate()
      .map((e) => (e.widget as Text).data ?? '')
      .where((t) => t.isNotEmpty)
      .take(30)
      .join(' | ');
  fail('settleUntil timed out waiting for: $what\nvisible texts: $texts');
}

void main() {
  group('takeChainAfterCxStart (the flip decision)', () {
    test('a start that returned ok keeps the take on the native chain', () {
      expect(takeChainAfterCxStart(cxStartOk: true), CapturePath.camerax);
      expect(capturePathCode(takeChainAfterCxStart(cxStartOk: true)),
          'camerax');
    });

    test('a failed start moves the take to the plugin chain', () {
      // The build32 slide, inverted: false is a decision with
      // a destination, not a null path and a running timer.
      expect(takeChainAfterCxStart(cxStartOk: false),
          CapturePath.pluginFallback);
      expect(capturePathCode(takeChainAfterCxStart(cxStartOk: false)),
          'plugin_fallback');
    });
  });

  group('plugin start failure (page level)', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    late Directory docsDir;
    late Directory mediaDir;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b34_start_docs');
      mediaDir = Directory('${docsDir.path}/media/proto');
      CameraPlatform.instance = StartFailingCameraPlatform();
      SharedPreferences.setMockInitialValues({});
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'),
              (call) async => docsDir.path);
      // The sensors channels have no test implementation; the
      // sampling-period call inside _startCapture would land
      // as an unhandled MissingPluginException in the fake
      // zone. Mock the method channel and both event channels
      // (a never-emitting stream is all the page needs).
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
          (call) async => null);
      for (final name in [
        'dev.fluttercommunity.plus/sensors/gyroscope',
        'dev.fluttercommunity.plus/sensors/accelerometer',
      ]) {
        messenger.setMockStreamHandler(
            EventChannel(name),
            MockStreamHandler.inline(
                onListen: (args, events) {}, onCancel: (args) {}));
      }
    });

    tearDown(() async {
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
          null);
      for (final name in [
        'dev.fluttercommunity.plus/sensors/gyroscope',
        'dev.fluttercommunity.plus/sensors/accelerometer',
      ]) {
        messenger.setMockStreamHandler(EventChannel(name), null);
      }
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
              const MethodChannel('plugins.flutter.io/path_provider'), null);
      if (await docsDir.exists()) await docsDir.delete(recursive: true);
    });

    testWidgets(
        'video start fails -> blocking dialog, draft deleted, page reset',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_wrap(const RecordPage(mode: 'baseline')));
      await settleUntil(
          tester, () => find.textContaining('无摄像头预览').evaluate().isEmpty,
          what: 'camera ready (mock placeholder gone)');
      await tester.tap(find.text('开始'));
      // The hard gate fires: a blocking dialog names the
      // failure instead of the page sitting in "recording".
      await settleUntil(tester, () => find.text('录制失败').evaluate().isNotEmpty,
          what: 'blocking start-failure dialog');
      expect(find.text('这次没有录到视频，所以没有保存任何记录。请重新录制。'),
          findsOneWidget);
      // The take is NOT running behind the dialog.
      expect(find.text('停止'), findsNothing);
      // Dismiss; the page is back at its pre-record state and
      // the start-of-take draft meta is gone - the archive
      // holds nothing for this take.
      await tester.tap(find.text('完成'));
      await settleUntil(tester, () => find.text('开始').evaluate().isNotEmpty,
          what: 'start button back after dismiss');
      var metaCount = -1;
      await tester.runAsync(() async {
        metaCount = mediaDir.existsSync()
            ? mediaDir
                .listSync()
                .where((e) => e.path.endsWith('.meta.json'))
                .length
            : 0;
      });
      expect(metaCount, 0,
          reason: 'a video-less take leaves no draft in the archive');
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}
