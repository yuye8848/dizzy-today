// Build35, item B: the eye-keypoint / ROI persistence defect.
//
// Device evidence (2026-11-25, build34 diagnostic export): the
// 09:01 camerax-chain ATTACK record (stamp 1795568478689) holds a
// COMPLETE wave sidecar - 616/616 frames with all six eye points -
// yet its detail page read "No eye landmarks are stored for this
// recording, so zoom is unavailable". The 08:58 plugin-fallback
// baseline's zoom worked.
//
// Root cause (code-level, verified against the export): NOT the
// write side and NOT the recorder entry points. waveSidecar()
// serialises the FULL analysed frame series on every analysis
// path (live entries feed it only when route A did not run), and
// the exported attack sidecar proves the points are on disk.
// eyeRoiRect() over that series is non-null. The defect is on the
// READ side: VideoWithHeadPose._loadPose read the sidecars
// exactly ONCE at initState. The wave sidecar lands only when the
// (now background) analysis completes, minutes after the meta
// and gyro sidecar; a detail page opened in that window latched
// roi=null with no reload path, and the latch's text blamed the
// storage. The baseline escaped only because its page was first
// opened after its analysis had completed.
//
// Fix: the sidecar reading is one shared pure function
// (roiFromWaveSidecar); an ABSENT sidecar is reported as
// "analysing", never as landmark-less; and the player re-reads
// its sidecars when the detail page bumps reloadToken (a
// re-analysis finishing, or the background analysis completing
// under the open page).

import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/head_pose_view.dart';
import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/replay.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:video_player_platform_interface/video_player_platform_interface.dart';

import 'fake_video_platform.dart';

/// Frames with a full, stable eye geometry (both eyes' iris +
/// canthi), like a good real capture. The canthi sit a little
/// above / below the iris line, as on a real face - with every
/// point at one identical y the median eye box is degenerate
/// (zero height) and eyeRoiRect honestly returns null. The iris
/// also jitters by a hair between frames: validFps de-duplicates
/// bit-identical frames (the 2026-11-21 audit rule), so a
/// perfectly static synthetic series would read as ONE counted
/// frame and fps 0.
List<FrameLandmarks> _eyeFrames(int n) => [
      for (var i = 0; i < n; i++)
        FrameLandmarks(
          tMs: i * 50,
          irisL: Pt(0.36 + (i.isOdd ? 0.001 : 0.0), 0.42),
          irisR: Pt(0.64 + (i.isOdd ? 0.001 : 0.0), 0.42),
          canthusLi: const Pt(0.30, 0.405),
          canthusLo: const Pt(0.42, 0.435),
          canthusRi: const Pt(0.58, 0.435),
          canthusRo: const Pt(0.70, 0.405),
        ),
    ];

/// Frames with NO eye points at all (mesh never locked).
List<FrameLandmarks> _bareFrames(int n) => [
      for (var i = 0; i < n; i++) FrameLandmarks(tMs: i * 50),
    ];

Map<String, dynamic> _sidecarFor(List<FrameLandmarks> frames, String mode) {
  final a = analyzeCapture(frames,
      source: FrameSource.offlineFrames, captureQc: 'good');
  return waveSidecar(frames, a,
      mode: mode, extract: <String, dynamic>{'ok': true});
}

void main() {
  group('roiFromWaveSidecar (the shared sidecar reading)', () {
    test('attack-mode sidecar with eye points yields a crop', () {
      final r = roiFromWaveSidecar(_sidecarFor(_eyeFrames(40), 'attack'));
      expect(r.hasSeries, isTrue);
      expect(r.roi, isNotNull);
      expect(r.fps, isNotNull);
    });

    test('baseline-mode sidecar with eye points yields a crop', () {
      final r = roiFromWaveSidecar(_sidecarFor(_eyeFrames(40), 'baseline'));
      expect(r.hasSeries, isTrue);
      expect(r.roi, isNotNull);
    });

    test('sidecar whose frames carry no eye points yields no crop', () {
      final r = roiFromWaveSidecar(_sidecarFor(_bareFrames(40), 'attack'));
      expect(r.hasSeries, isTrue);
      expect(r.roi, isNull);
    });

    test('sidecar without a series is reported as series-less', () {
      final r = roiFromWaveSidecar(const {'fps': 20.0});
      expect(r.hasSeries, isFalse);
      expect(r.roi, isNull);
    });
  });

  group('player zoom latch', () {
    late Directory docsDir;
    late Directory mediaDir;
    late File videoFile;
    const stamp = 424242;
    late FakeVideoPlayerPlatform platform;

    Widget wrap(Widget child) => MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: S.localizationsDelegates,
          supportedLocales: S.supportedLocales,
          home: Scaffold(body: ListView(children: [child])),
        );

    setUp(() async {
      docsDir = await Directory.systemTemp.createTemp('b35_roi');
      mediaDir = Directory('${docsDir.path}/media/proto');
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

    Future<void> pumpPlayer(WidgetTester tester, int token) async {
      // Tall viewport: the player (portrait video at full width)
      // plus the zoom tile below it must be BUILT - a ListView
      // never builds children far below the fold, and the tile is
      // what these tests assert on.
      tester.view.physicalSize = const Size(800, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      // The player reads its sidecars from disk in initState
      // (method channel + dart:io). Fake-zone pumps never deliver
      // those completions in this harness - the widget must be
      // pumped inside runAsync with real time for the chain to
      // land (verified by a scratch bisect, 2026-11-25).
      await tester.runAsync(() async {
        await tester.pumpWidget(wrap(VideoWithHeadPose(
            path: videoFile.path, stamp: stamp, reloadToken: token)));
        await Future<void>.delayed(const Duration(milliseconds: 400));
        await tester.pump();
      });
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    // File writes awaited directly in a testWidgets body deadlock
    // in this harness (the fake zone only advances its event loop
    // on pump); runAsync runs them on the real event loop. Pure
    // dart:io only - no method channels inside.
    Future<void> writeSidecar(WidgetTester tester, String contents) =>
        tester.runAsync(() =>
            File('${mediaDir.path}/$stamp.wave.json')
                .writeAsString(contents));

    testWidgets(
        'opened while analysis is pending: zoom reads analysing, then '
        'becomes available when the sidecar lands and the token bumps',
        (tester) async {
      // No wave sidecar on disk: the record is still analysing.
      await pumpPlayer(tester, 0);
      final tile = find.byType(SwitchListTile);
      expect(tile, findsOneWidget);
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull,
          reason: 'no crop yet - the switch must stay disabled');
      expect(find.text('Analysing'), findsOneWidget,
          reason: 'an absent sidecar is pending, not landmark-less');
      expect(
          find.text(
              'No eye landmarks are stored for this recording, so zoom is unavailable'),
          findsNothing);

      // The background analysis lands the sidecar; the detail
      // page bumps the reload token.
      final sidecar = await computeSidecarJson();
      await writeSidecar(tester, sidecar);
      await pumpPlayer(tester, 1);
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNotNull,
          reason: 'the crop must become available without reopening the page');
      expect(find.text('Analysing'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
        'sidecar present but its frames carry no eye points: the honest '
        'unavailable reading stays', (tester) async {
      final a = analyzeCapture(_bareFrames(40),
          source: FrameSource.offlineFrames, captureQc: 'good');
      final j = waveSidecar(_bareFrames(40), a,
          mode: 'attack', extract: <String, dynamic>{'ok': true});
      await writeSidecar(tester, jsonEncode(j));
      await pumpPlayer(tester, 0);
      final tile = find.byType(SwitchListTile);
      expect(tester.widget<SwitchListTile>(tile).onChanged, isNull);
      expect(
          find.text(
              'No eye landmarks are stored for this recording, so zoom is unavailable'),
          findsOneWidget);
      expect(find.text('Analysing'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    });
  });
}

/// The attack-mode sidecar JSON for the widget test, built from
/// the same waveSidecar() the analysis writes.
Future<String> computeSidecarJson() async =>
    jsonEncode(_sidecarFor(_eyeFrames(40), 'attack'));
