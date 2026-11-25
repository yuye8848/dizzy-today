// Build25 regression tests: "view in archive" black screen.
//
// build24 (item F) added a 去档案查看 button to both completion
// pages. Its handler popped with popUntil(isFirst) - but every
// parent in the record chain pops ITSELF when its pushed child
// completes (RecordPage after the done/backfill page, BackfillPage
// after SavedPage). The sweep removed those parents first; their
// pending continuations then popped once more and ate the
// HomeShell root route, leaving an empty Navigator: black screen,
// first hit on a real device 2026-11-22 within minutes of the
// build24 install.
//
// build24's save-chain E2E drove RecordPage inside a bare
// MaterialApp (no shell, no chain above it), so the shape that
// broke was never in the harness. These tests build the REAL
// stack: HomeShell as root, RecordPage pushed onto it, completion
// page on top - then tap the button and assert the shell survives
// on the archive tab.

import 'dart:io';

import 'package:camera_platform_interface/camera_platform_interface.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'build24_save_chain_test.dart' show FakeCameraPlatform;

/// Same settle loop as the build24 harness: alternate fake-zone
/// pumps with real-async windows until [cond] holds.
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

void phoneView(WidgetTester tester) {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.reset);
}

Widget shellApp() => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      navigatorObservers: [archiveRouteObserver],
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      home: const HomeShell(),
    );

/// The end state every completion-page exit must reach: the shell
/// alive as the ONLY route (nothing left to pop), showing [tab].
void expectShellAlive(WidgetTester tester, {required int tab}) {
  expect(find.byType(HomeShell), findsOneWidget,
      reason: 'the shell route must survive - an empty navigator '
          'is the black screen');
  final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
  expect(bar.selectedIndex, tab);
  final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
  expect(nav.canPop(), isFalse,
      reason: 'exactly one route (the shell) may remain');
  expect(find.byType(RecordPage), findsNothing);
  expect(find.byType(BaselineDonePage), findsNothing);
  expect(find.byType(BackfillPage), findsNothing);
  expect(find.byType(SavedPage), findsNothing);
}

/// Let every route transition run to completion (fake time for
/// the animations, real-async windows for IO) so end-state
/// assertions read the SETTLED tree, not a mid-exit frame. Ends
/// with pure fake pumps: a self-pop continuation can fire inside
/// the last real-async window and start one more transition,
/// which only fake frames can drain before teardown.
Future<void> flushTransitions(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 400));
    await tester
        .runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
  }
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 400));
  }
}

/// True once every page of the record chain has unmounted.
bool chainGone() =>
    find.byType(RecordPage).evaluate().isEmpty &&
    find.byType(BaselineDonePage).evaluate().isEmpty &&
    find.byType(BackfillPage).evaluate().isEmpty &&
    find.byType(SavedPage).evaluate().isEmpty;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory docsDir;
  late File fakeVideo;

  setUp(() async {
    docsDir = await Directory.systemTemp.createTemp('b25_docs');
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
    // MissingPluginException mid-test. Answer it with null.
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

  /// Push RecordPage onto the shell exactly like every real entry
  /// point does, then drive it to its completion page.
  Future<void> driveToDonePage(WidgetTester tester,
      {required bool baseline}) async {
    phoneView(tester);
    await tester.pumpWidget(shellApp());
    await settleUntil(tester, () => find.byType(HomePage).evaluate().isNotEmpty,
        what: 'home tab');
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    nav.push(MaterialPageRoute<void>(
        builder: (_) => RecordPage(mode: baseline ? 'baseline' : 'attack')));
    // Positive form: RecordPage must be BUILT and its no-camera
    // placeholder gone - a bare "placeholder absent" check passes
    // vacuously before the pushed page's first frame.
    await settleUntil(
        tester,
        () =>
            find.byType(RecordPage).evaluate().isNotEmpty &&
            find.textContaining('无摄像头预览').evaluate().isEmpty,
        what: 'camera ready (record page built, mock placeholder gone)');
    await tester.tap(find.text('开始'));
    await settleUntil(tester, () => find.text('停止').evaluate().isNotEmpty,
        what: 'recording state (stop button)');
    await tester.tap(find.text('停止'));
    if (baseline) {
      await settleUntil(
          tester, () => find.text('基线已保存').evaluate().isNotEmpty,
          what: 'baseline done page');
    } else {
      await settleUntil(
          tester, () => find.text('存入档案').evaluate().isNotEmpty,
          what: 'backfill page');
      await tester.tap(find.text('存入档案'));
      await settleUntil(
          tester, () => find.text('已保存到档案').evaluate().isNotEmpty,
          what: 'saved page');
      await tester.scrollUntilVisible(find.text('去档案查看'), 300,
          scrollable: find
              .descendant(
                  of: find.byType(SavedPage), matching: find.byType(Scrollable))
              .first);
    }
  }

  testWidgets('build25 baseline: 去档案查看 lands on archive tab, shell alive',
      (tester) async {
    await driveToDonePage(tester, baseline: true);
    await tester.tap(find.text('去档案查看'));
    await settleUntil(
        tester,
        () =>
            find.byType(ArchivePage).evaluate().isNotEmpty && chainGone(),
        what: 'archive tab after view-in-archive, chain unwound');
    await flushTransitions(tester);
    expectShellAlive(tester, tab: 1);
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('build25 attack: 去档案查看 lands on archive tab, shell alive',
      (tester) async {
    await driveToDonePage(tester, baseline: false);
    // Build35: the SavedPage's analysing card makes the page a
    // few pixels taller - after driveToDonePage's scroll the
    // button's centre can sit just below the fold (observed
    // 807.5 in an 800-high viewport), where a tap cannot hit it.
    // Scroll it fully into view first, as a user's extra flick
    // would.
    await tester.ensureVisible(find.text('去档案查看'));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('去档案查看'));
    await settleUntil(
        tester,
        () =>
            find.byType(ArchivePage).evaluate().isNotEmpty && chainGone(),
        what: 'archive tab after view-in-archive, chain unwound');
    await flushTransitions(tester);
    expectShellAlive(tester, tab: 1);
  }, timeout: const Timeout(Duration(minutes: 5)));

  // Control: the long-standing 完成 cascade must keep working -
  // each parent pops itself exactly once and the shell stays put
  // on the tab the user started from.
  testWidgets('build25 baseline: 完成 still unwinds the chain to the shell',
      (tester) async {
    await driveToDonePage(tester, baseline: true);
    await tester.tap(find.descendant(
        of: find.byType(BaselineDonePage), matching: find.text('完成')));
    await settleUntil(tester, chainGone, what: 'chain unwound after done');
    await flushTransitions(tester);
    expectShellAlive(tester, tab: 0);
  }, timeout: const Timeout(Duration(minutes: 5)));

  testWidgets('build25 attack: 完成 still unwinds the chain to the shell',
      (tester) async {
    await driveToDonePage(tester, baseline: false);
    await tester.scrollUntilVisible(find.text('完成'), 300,
        scrollable: find
            .descendant(
                of: find.byType(SavedPage), matching: find.byType(Scrollable))
            .first);
    await tester.tap(find.descendant(
        of: find.byType(SavedPage), matching: find.text('完成')));
    await settleUntil(tester, chainGone, what: 'chain unwound after done');
    await flushTransitions(tester);
    expectShellAlive(tester, tab: 0);
  }, timeout: const Timeout(Duration(minutes: 5)));
}
