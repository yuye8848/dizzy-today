// Build24 save-chain tests (items A/B/C/D/E/F).
//
// The page-flow gap the 2026-11-22 audit named: the store had
// round-trip tests, but NOTHING drove RecordPage start -> stop ->
// save -> archive query, so a page-level save regression could
// (and nearly did) ship silently. These tests drive the real page
// with a fake CameraPlatform and a mocked path_provider rooted in
// a temp directory, and assert against the real store loaders.
//
// Real file IO does not complete inside the fake-async zone, so
// the flows alternate tester.pump (fake timers / rendering) with
// tester.runAsync windows (real IO) via settleUntil/readDisk.

import 'dart:async';
import 'dart:io';

import 'package:camera/camera.dart';
import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dizzy_today/archive_guard.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class FakeCameraPlatform extends CameraPlatform {
  FakeCameraPlatform(this.videoFilePath);
  final String videoFilePath;

  // Never-closing, never-emitting streams: CameraController takes
  // .first on some of these, so a Stream.empty() (which closes
  // immediately) kills initialization with "Bad state: No element".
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

Widget _wrap(Widget page, {bool observers = false}) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      navigatorObservers:
          observers ? [archiveRouteObserver] : const <NavigatorObserver>[],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      home: page,
    );

/// Alternate fake-zone pumps (timers, frames) with real-async
/// windows (file IO) until [cond] holds. On timeout the visible
/// texts are dumped into the failure message - a stuck flow must
/// say WHERE it stuck.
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

Future<T> readDisk<T>(WidgetTester tester, Future<T> Function() fn) async {
  late T out;
  await tester.runAsync(() async {
    out = await fn();
  });
  return out;
}

/// Build35 (item A): the analysis no longer finishes inside the
/// stop call - the record lands 'pending' and the serial
/// background job flips it to 'done' when its disk chain lands.
/// Poll the disk (real-async reads between fake pumps) until
/// every loaded record reads 'done'; the assertions that follow
/// keep their build24 strength, they just wait for the new
/// contract's completion event instead of the old inline one.
Future<void> settleUntilDone(
    WidgetTester tester, Future<List<StoredAttack>> Function() load,
    {int tries = 200, String what = 'background analysis done'}) async {
  for (var i = 0; i < tries; i++) {
    final rows = await readDisk(tester, load);
    if (rows.isNotEmpty &&
        rows.every((r) => r.analysisState == 'done')) {
      return;
    }
    await tester.pump(const Duration(milliseconds: 50));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
  }
  fail('settleUntilDone timed out waiting for: $what');
}

/// Phone-shaped logical surface (360x800, like the layout audit).
void phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

/// The record page shows the no-camera placeholder until the (fake)
/// camera finishes initializing; tapping start before that hits the
/// cameraOff guard and nothing records.
Future<void> waitCamReady(WidgetTester tester) => settleUntil(
    tester, () => find.textContaining('无摄像头预览').evaluate().isEmpty,
    what: 'camera ready (mock placeholder gone)');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docsDir;
  late Directory mediaDir;
  late File fakeVideo;

  setUp(() async {
    docsDir = await Directory.systemTemp.createTemp('b24_docs');
    mediaDir = Directory('${docsDir.path}/media/proto');
    fakeVideo = File('${docsDir.path}/fake.mp4');
    await fakeVideo.writeAsBytes(List.filled(64, 7));
    CameraPlatform.instance = FakeCameraPlatform(fakeVideo.path);
    SharedPreferences.setMockInitialValues({});
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('plugins.flutter.io/path_provider'),
            (call) async => docsDir.path);
    // RecordPage.dispose closes the ML Kit face detector; with no
    // plugin on the other end that surfaces as an unhandled
    // MissingPluginException that can land in a LATER test.
    // Answer it with null (the build25 harness carries the same
    // mock for the same reason; production also guards the close
    // since build35).
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
            const MethodChannel('google_mlkit_face_detector'),
            (call) async => null);
    // Build34: the stop path now lets an in-flight start
    // settle before judging the take (_settleStartThenStop),
    // which moves the start sequence's sensor subscription
    // into the fake zone - where sensors_plus' unawaited
    // sampling-period call (no host implementation in tests)
    // would land as an unhandled MissingPluginException.
    // Mock the sensors channels; no assertion changes.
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
        const MethodChannel('plugins.flutter.io/path_provider'), null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('google_mlkit_face_detector'), null);
    messenger.setMockMethodCallHandler(
        const MethodChannel('dev.fluttercommunity.plus/sensors/method'), null);
    for (final name in [
      'dev.fluttercommunity.plus/sensors/gyroscope',
      'dev.fluttercommunity.plus/sensors/accelerometer',
    ]) {
      messenger.setMockStreamHandler(EventChannel(name), null);
    }
    if (await docsDir.exists()) await docsDir.delete(recursive: true);
  });

  Future<void> driveRecording(WidgetTester tester,
      {required bool baseline}) async {
    phoneView(tester);
    await tester.pumpWidget(
        _wrap(RecordPage(mode: baseline ? 'baseline' : 'attack')));
    await waitCamReady(tester);
    await tester.tap(find.text('开始'));
    // Item F: the draft meta must exist while still recording.
    await settleUntil(
        tester,
        () =>
            mediaDir.existsSync() &&
            mediaDir
                .listSync()
                .any((e) => e.path.endsWith('.meta.json')),
        what: 'recording draft meta on disk');
    final drafts = await readDisk(
        tester,
        () => baseline
            ? loadBaselinesFrom(mediaDir)
            : loadAttacksFrom(mediaDir));
    expect(drafts, hasLength(1),
        reason: 'exactly one draft while recording');
    expect(drafts.single.analysisState, 'recording');
    expect(drafts.single.isUnfinished, isTrue);
    // Recording actually starts (button flips to stop).
    await settleUntil(tester, () => find.text('停止').evaluate().isNotEmpty,
        what: 'recording state (stop button)');
    await tester.tap(find.text('停止'));
  }

  testWidgets('build24 e2e baseline: start -> draft -> stop -> saved -> archive',
      (tester) async {
    await driveRecording(tester, baseline: true);
    await settleUntil(tester, () => find.text('基线已保存').evaluate().isNotEmpty,
        what: 'baseline done page (saved)');
    expect(find.text('去档案查看'), findsOneWidget);
    // Build35: the done page opens in its analysing state; the
    // background job flips the disk record to 'done' on its own
    // schedule - wait for that flip before reading the disk.
    await settleUntilDone(tester, () => loadBaselinesFrom(mediaDir),
        what: 'baseline background job');
    final baselines = await readDisk(tester, () => loadBaselinesFrom(mediaDir));
    expect(baselines, hasLength(1));
    expect(baselines.single.mode, 'baseline');
    expect(baselines.single.analysisState, 'done');
    final attacks = await readDisk(tester, () => loadAttacksFrom(mediaDir));
    expect(attacks, isEmpty);
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('build24 e2e attack: start -> draft -> stop -> backfill -> saved',
      (tester) async {
    await driveRecording(tester, baseline: false);
    await settleUntil(tester, () => find.text('存入档案').evaluate().isNotEmpty,
        what: 'backfill page');
    // The record is already indexed before the backfill save, and
    // in the ATTACK loader only. Its analysis state is NOT pinned
    // here: since build35 the backfill page opens while the
    // background analysis is still running ('pending'), and the
    // job's disk merge - not the backfill draft - is what settles
    // it to 'done' (asserted after the save below).
    var attacks = await readDisk(tester, () => loadAttacksFrom(mediaDir));
    expect(attacks, hasLength(1));
    expect(await readDisk(tester, () => loadBaselinesFrom(mediaDir)), isEmpty);
    await tester.tap(find.text('存入档案'));
    await settleUntil(tester, () => find.text('已保存到档案').evaluate().isNotEmpty,
        what: 'saved page');
    // The completion page is a ListView: the archive button sits
    // below the fold until scrolled into the built range.
    await tester.scrollUntilVisible(find.text('去档案查看'), 300,
        scrollable: find.byType(Scrollable).first);
    expect(find.text('去档案查看'), findsOneWidget);
    // The backfill save must not clobber the background job's
    // done summary, nor the job the backfill fields: once the job
    // lands, the record is done AND still the backfilled one.
    await settleUntilDone(tester, () => loadAttacksFrom(mediaDir),
        what: 'attack background job after backfill save');
    attacks = await readDisk(tester, () => loadAttacksFrom(mediaDir));
    expect(attacks, hasLength(1));
    expect(attacks.single.analysisState, 'done');
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets(
      'build24 failure injection: blocked store -> blocking failure page -> retry saves',
      (tester) async {
    // Block the store: media/ exists as a regular FILE, so every
    // saveMeta fails while the rest of the flow runs normally.
    // (Real IO inside a testWidgets body must go through runAsync:
    // a bare await on a file future deadlocks in the fake zone.)
    await tester
        .runAsync(() => File('${docsDir.path}/media').writeAsString('blocked'));
    phoneView(tester);
    await tester.pumpWidget(_wrap(const RecordPage(mode: 'baseline')));
    await waitCamReady(tester);
    await tester.tap(find.text('开始'));
    await settleUntil(tester, () => find.text('停止').evaluate().isNotEmpty,
        what: 'recording state (stop button)');
    await tester.tap(find.text('停止'));
    await settleUntil(tester, () => find.text('重试保存').evaluate().isNotEmpty,
        what: 'blocking save-failure page');
    // The failure state is the page, not fine print under a green
    // title: the saved title must be NOWHERE on it.
    expect(find.text('保存失败'), findsWidgets);
    expect(find.text('基线已保存'), findsNothing);
    // Unblock and retry: the in-memory draft lands and the page
    // flips to the saved presentation.
    await tester.runAsync(() => File('${docsDir.path}/media').delete());
    await tester.tap(find.text('重试保存'));
    await settleUntil(tester, () => find.text('基线已保存').evaluate().isNotEmpty,
        what: 'saved page after retry');
    // Build35: the retried take's analysis runs in the background
    // like any other - wait for its flip before reading the disk.
    await settleUntilDone(tester, () => loadBaselinesFrom(mediaDir),
        what: 'retried take background job');
    final baselines = await readDisk(tester, () => loadBaselinesFrom(mediaDir));
    expect(baselines, hasLength(1));
    expect(baselines.single.analysisState, 'done');
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets(
      'build24 archive: pending reads 分析中, unfinished reads 未完成, return refreshes (items A/B)',
      (tester) async {
    StoredAttack rec(int stamp, String mode, Map<String, dynamic> wave,
            {int severity = 0}) =>
        StoredAttack(
          stamp: stamp,
          startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
          recordedSeconds: 20,
          mode: mode,
          recorderKey: 'self',
          severity: severity,
          qcCode: 'good',
          waveSummary: wave,
        );
    final t0 = DateTime.now().millisecondsSinceEpoch;
    await tester.runAsync(() async {
      await mediaDir.create(recursive: true);
      await saveMetaTo(mediaDir,
          rec(t0 - 3000, 'attack', const {'analysis_state': 'pending'}));
      await saveMetaTo(
          mediaDir,
          rec(t0 - 2000, 'attack', const {
            'analysis_state': 'done',
            'tri_display': 'notSeen',
          }));
      await saveMetaTo(mediaDir,
          rec(t0 - 1000, 'baseline', const {'analysis_state': 'recording'}));
    });

    phoneView(tester);
    await tester.pumpWidget(_wrap(const ArchivePage(), observers: true));
    await settleUntil(tester, () => find.text('分析中').evaluate().isNotEmpty,
        what: 'pending attack chip');
    expect(find.textContaining('未完成'), findsOneWidget,
        reason: 'baseline card labels the unfinished take');
    expect(find.text('5/5'), findsNothing);

    // Item B: a record that lands while the user is elsewhere must
    // appear when they come back - push a page over the archive
    // and pop it (didPopNext), no tab switch involved.
    await tester.runAsync(() => saveMetaTo(
        mediaDir,
        rec(t0, 'attack', const {
          'analysis_state': 'done',
          'tri_display': 'suspectedNystagmus',
        }, severity: 5)));
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('elsewhere'))));
    await settleUntil(tester, () => find.text('elsewhere').evaluate().isNotEmpty,
        what: 'pushed page');
    nav.pop();
    await settleUntil(tester, () => find.text('5/5').evaluate().isNotEmpty,
        what: 'new record after return (didPopNext reload)');
  }, timeout: const Timeout(Duration(minutes: 5)));

  group('archive guard (items C/D)', () {
    test('isPlunge truth table', () {
      expect(isPlunge(0, 0), isFalse);
      expect(isPlunge(5, 5), isFalse);
      expect(isPlunge(5, 3), isFalse); // -40%: not a plunge
      expect(isPlunge(5, 2), isTrue); // -60%
      expect(isPlunge(5, 0), isTrue); // wiped
      expect(isPlunge(1, 0), isTrue);
      expect(isPlunge(2, 1), isFalse); // exactly -50% is not >50%
    });

    test('backupRecordsIn copies index + sidecars, never videos, prunes to 3',
        () async {
      final docs = await Directory.systemTemp.createTemp('b24_bak');
      addTearDown(() => docs.delete(recursive: true));
      final media = Directory('${docs.path}/media/proto');
      await media.create(recursive: true);
      await File('${docs.path}/checkins.json').writeAsString('{}');
      await File('${media.path}/100.meta.json').writeAsString('{}');
      await File('${media.path}/100.gyro.json').writeAsString('{}');
      await File('${media.path}/100.wave.json').writeAsString('{}');
      await File('${media.path}/100.mp4').writeAsBytes([1, 2, 3]);
      Directory? last;
      for (var i = 0; i < 4; i++) {
        last = await backupRecordsIn(
            docsDir: docs,
            mediaDir: media,
            build: 24,
            now: DateTime(2026, 11, 22, 10, 0, i));
      }
      expect(last, isNotNull);
      final names = last!
          .listSync(recursive: true)
          .map((e) => e.path.split('/').last)
          .toList();
      expect(names, containsAll(['checkins.json', '100.meta.json', '100.gyro.json', '100.wave.json']));
      expect(names, isNot(contains('100.mp4')),
          reason: 'backups carry no video (item D spec)');
      final gens = Directory('${docs.path}/backups')
          .listSync()
          .whereType<Directory>()
          .length;
      expect(gens, 3, reason: 'only the newest 3 generations are kept');
    });

    test('runArchiveGuardIn: fresh sets baseline silently; upgrade backs up; plunge latches',
        () async {
      final docs = await Directory.systemTemp.createTemp('b24_guard');
      addTearDown(() => docs.delete(recursive: true));
      final media = Directory('${docs.path}/media/proto');
      await media.create(recursive: true);
      Future<void> seed(int n) async {
        for (final e in media.listSync()) {
          await e.delete();
        }
        for (var i = 0; i < n; i++) {
          await File('${media.path}/${1000 + i}.meta.json')
              .writeAsString('{}');
        }
      }

      SharedPreferences.setMockInitialValues({});
      var prefs = await SharedPreferences.getInstance();
      await seed(4);
      await runArchiveGuardIn(
          docsDir: docs, mediaDir: media, prefs: prefs, build: 24);
      expect(prefs.getInt('guard_last_count'), 4);
      expect(prefs.getString('guard_alarm_json'), isNull,
          reason: 'first run never alarms - no trustworthy before');
      expect(Directory('${docs.path}/backups').listSync(), isNotEmpty,
          reason: 'pre-existing archive is snapshotted on first guard run');

      // Same build, records plunge 4 -> 0: alarm latches.
      await seed(0);
      await runArchiveGuardIn(
          docsDir: docs, mediaDir: media, prefs: prefs, build: 24);
      final alarm = PlungeAlarm.fromJsonString(prefs.getString('guard_alarm_json'));
      expect(alarm, isNotNull);
      expect(alarm!.oldCount, 4);
      expect(alarm.newCount, 0);

      // Version change with a healthy archive: backup, no new alarm
      // overwrite, sentinel follows the build.
      await dismissPlungeAlarm();
      prefs = await SharedPreferences.getInstance();
      await seed(3);
      await runArchiveGuardIn(
          docsDir: docs, mediaDir: media, prefs: prefs, build: 25);
      expect(prefs.getInt('guard_last_build'), 25);
      expect(prefs.getInt('guard_last_count'), 3);
      expect(prefs.getString('guard_alarm_json'), isNull);
    });
  });
}
