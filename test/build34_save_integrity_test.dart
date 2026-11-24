// Build34 (item 3): save integrity - an archive record must
// always have a real video behind it.
//
// Build32's phantom take landed in the archive with no video
// file at all, because nothing at stop time ever asserted the
// file existed. The stop path now judges the take by two
// facts (pure takeSaveVerdict, pinned below): is the video
// actually on disk, and did the store answer (the pending
// meta write is the witness). Both chains' counterexamples
// are named scenarios here, and the plugin chain's is also
// driven end-to-end through the real page: stop returns a
// file that does not exist, the copy fails, the store is
// healthy - the take must be declared failed, land NOTHING,
// and show the blocking take-failure page.

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('takeSaveVerdict (the two-fact judgement)', () {
    test('an intact video lands normally, whatever the store said', () {
      expect(
          takeSaveVerdict(videoIntact: true, storeHealthy: true),
          TakeSaveVerdict.intact);
      expect(
          takeSaveVerdict(videoIntact: true, storeHealthy: false),
          TakeSaveVerdict.intact,
          reason: 'the video question is settled; a store '
              'failure is the build24 retry channel, not this verdict');
    });

    test('counterexample, CameraX chain: stop ok, file missing, store healthy',
        () {
      // Build32's take exactly: the in-place file never
      // materialised while every meta write succeeded. The
      // chain produced nothing -> the take failed, and no
      // record may land.
      expect(
          takeSaveVerdict(videoIntact: false, storeHealthy: true),
          TakeSaveVerdict.takeFailed);
    });

    test('counterexample, CameraX chain: zero-byte file, store healthy', () {
      // A finalized-but-empty mp4 is not a video. The stop
      // path's probe folds exists+length into videoIntact, so
      // this is the same input as missing - and must read the
      // same way.
      expect(
          takeSaveVerdict(videoIntact: false, storeHealthy: true),
          TakeSaveVerdict.takeFailed);
    });

    test('counterexample, plugin chain: copy failed because the store is blocked',
        () {
      // The build24 failure injection: media/ is a regular
      // file, so the video copy AND the meta writes fail
      // together. Blaming the chain would delete a take the
      // user really recorded; the verdict keeps the build24
      // semantics (saved=false, draft retryable).
      expect(
          takeSaveVerdict(videoIntact: false, storeHealthy: false),
          TakeSaveVerdict.storeFailed);
    });

    test('plugin chain, healthy take: intact', () {
      expect(
          takeSaveVerdict(videoIntact: true, storeHealthy: true),
          TakeSaveVerdict.intact);
    });
  });

  group('plugin chain with no video at stop (page level)', () {
    TestWidgetsFlutterBinding.ensureInitialized();

    late Directory docsDir;
    late Directory mediaDir;

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b34_integrity_docs');
      mediaDir = Directory('${docsDir.path}/media/proto');
      CameraPlatform.instance =
          MissingVideoCameraPlatform('${docsDir.path}/missing.mp4');
      SharedPreferences.setMockInitialValues({});
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          const MethodChannel('plugins.flutter.io/path_provider'),
          (call) async => docsDir.path);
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
          const MethodChannel('plugins.flutter.io/path_provider'), null);
      messenger.setMockMethodCallHandler(
          const MethodChannel('dev.fluttercommunity.plus/sensors/method'),
          null);
      for (final name in [
        'dev.fluttercommunity.plus/sensors/gyroscope',
        'dev.fluttercommunity.plus/sensors/accelerometer',
      ]) {
        messenger.setMockStreamHandler(EventChannel(name), null);
      }
      if (await docsDir.exists()) await docsDir.delete(recursive: true);
    });

    testWidgets(
        'stop with no video file -> take-failure page, archive holds nothing',
        (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(_wrap(const RecordPage(mode: 'baseline')));
      await settleUntil(
          tester, () => find.textContaining('无摄像头预览').evaluate().isEmpty,
          what: 'camera ready (mock placeholder gone)');
      await tester.tap(find.text('开始'));
      await settleUntil(tester, () => find.text('停止').evaluate().isNotEmpty,
          what: 'recording state (stop button)');
      await tester.tap(find.text('停止'));
      // The blocking page is the take-failure page: its own
      // strings, no retry button (nothing exists to retry),
      // and the save-failure/saved titles are nowhere.
      await settleUntil(tester, () => find.text('录制失败').evaluate().isNotEmpty,
          what: 'blocking take-failure page');
      expect(find.text('这次没有录到视频，所以没有保存任何记录。请重新录制。'),
          findsWidgets);
      expect(find.text('重试保存'), findsNothing,
          reason: 'a failed take has no retry-save channel');
      expect(find.text('基线已保存'), findsNothing);
      // The archive holds NOTHING for this take: no meta on
      // disk, and the loaders agree.
      var metaCount = -1;
      var baselines = -1;
      await tester.runAsync(() async {
        metaCount = mediaDir.existsSync()
            ? mediaDir
                .listSync()
                .where((e) => e.path.endsWith('.meta.json'))
                .length
            : 0;
        baselines = (await loadBaselinesFrom(mediaDir)).length;
      });
      expect(metaCount, 0,
          reason: 'the pending/draft meta must be removed, not landed');
      expect(baselines, 0);
      // The forensic sidecars DO land (gyro with qc_diag,
      // wave) - the failure keeps its evidence even though
      // the record does not exist.
      var sidecars = 0;
      await tester.runAsync(() async {
        if (mediaDir.existsSync()) {
          sidecars = mediaDir
              .listSync()
              .where((e) =>
                  e.path.endsWith('.gyro.json') || e.path.endsWith('.wave.json'))
              .length;
        }
      });
      expect(sidecars, 2,
          reason: 'gyro + wave sidecars remain as the failure record');
    }, timeout: const Timeout(Duration(minutes: 5)));
  });
}

/// The build24 fake, except stopVideoRecording hands back a
/// path that does not exist - the plugin chain producing no
/// video while the store stays perfectly healthy.
class MissingVideoCameraPlatform extends CameraPlatform {
  MissingVideoCameraPlatform(this.videoFilePath);
  final String videoFilePath;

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
  Future<void> startVideoCapturing(VideoCaptureOptions options) async {}

  @override
  Future<XFile> stopVideoRecording(int cameraId) async => XFile(videoFilePath);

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
