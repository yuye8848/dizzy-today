// Build27 item 6 tests: the static emergency red-flag card.
//
// One shared RedFlagCard component, three mounts asserted: the
// first-entry notices (full form), the SOS safety page (full
// form), and the attack recording flow (compact form). The text
// is the settled first-generation warning verbatim - the zh
// strings are pinned exactly so a copy edit cannot slip through
// silently. Baseline recording keeps NO banner, as before.

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

const zhSeekCareBody =
    '本应用只做记录，不能诊断、不能治疗。如果头晕同时出现一侧肢体无力或麻木、说话不清、看东西重影、剧烈头痛、胸痛、晕倒，或者站不稳、走不了路，请立即拨打 120 或前往医院，不要只顾着录制。';
const zhRecordSeekCare = '出现肢体无力、说话不清、剧烈头痛、晕倒等情况？请立即拨打 120，不要只顾录制。';

class FakeCameraPlatform extends CameraPlatform {
  FakeCameraPlatform(this.videoFilePath);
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
  Future<XFile> stopVideoRecording(int cameraId) async =>
      XFile(videoFilePath);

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

void phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docsDir;

  setUp(() async {
    docsDir = await Directory.systemTemp.createTemp('b27_rf');
    final fakeVideo = File('${docsDir.path}/fake.mp4');
    await fakeVideo.writeAsBytes(List.filled(64, 7));
    CameraPlatform.instance = FakeCameraPlatform(fakeVideo.path);
    SharedPreferences.setMockInitialValues({});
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

  testWidgets('notices mount: full card with the settled warning text',
      (tester) async {
    phoneView(tester);
    await tester.pumpWidget(_wrap(Scaffold(
      body: Builder(builder: (ctx) => noticesBody(S.of(ctx))),
    )));
    await tester.pump();
    expect(find.byType(RedFlagCard), findsOneWidget);
    expect(find.text('请及时就医'), findsOneWidget);
    expect(find.text(zhSeekCareBody), findsOneWidget);
  });

  testWidgets('SOS page mount: full card beside the safety mechanism',
      (tester) async {
    phoneView(tester);
    await tester.pumpWidget(_wrap(const SosPage()));
    await tester.pump();
    expect(find.byType(RedFlagCard), findsOneWidget);
    expect(find.text(zhSeekCareBody), findsOneWidget);
    // Dispose the page so its countdown timer is cancelled.
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('attack recording mount: compact card with the short text',
      (tester) async {
    phoneView(tester);
    await tester.pumpWidget(_wrap(const RecordPage(mode: 'attack')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RedFlagCard), findsOneWidget);
    final card = tester.widget<RedFlagCard>(find.byType(RedFlagCard));
    expect(card.compact, isTrue);
    expect(find.text(zhRecordSeekCare), findsOneWidget);
  });

  testWidgets('baseline recording keeps no banner', (tester) async {
    phoneView(tester);
    await tester.pumpWidget(_wrap(const RecordPage(mode: 'baseline')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byType(RedFlagCard), findsNothing);
  });
}
