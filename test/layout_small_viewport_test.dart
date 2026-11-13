// Small-viewport layout gate (build17, 2026-11-13).
//
// The audit test (audit_layout_test.dart) only RECORDS overflows;
// this test ASSERTS: the five main tab pages (home / archive /
// notes / learn / settings) must render with ZERO overflow errors
// at small viewports. Background: build16's home page overflowed
// by 69 px on the user's phone (941x2048 px) - in release builds
// that silently clips content (the SOS row sat in the clipped
// zone).
//
// Sizes:
//   A 360x640 dp - the classic small Android viewport, direct.
//   B the user's phone: 941x2048 physical px at its density
//     (~2.614 dpr) = 360x783.6 dp logical, same aspect ratio.
// Conditions otherwise match the audit: zh locale, 1.5x text
// scaler, flutter_test Ahem font (overflow amounts indicative).
// Store loads fail in the test environment (no path_provider
// plugin), so pages render their fresh-install states - exactly
// the state the user screenshotted.
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _OverflowCollector {
  final overflows = <String>[];
  FlutterExceptionHandler? _prev;

  void install() {
    _prev = FlutterError.onError;
    FlutterError.onError = (details) {
      final msg = details.exceptionAsString();
      if (msg.contains('overflowed by')) {
        overflows.add(msg.split('\n').first);
      }
      // Non-overflow errors are drained via takeException below.
    };
  }

  void drain(WidgetTester tester) {
    dynamic ex;
    do {
      ex = tester.takeException();
      if (ex == null) break;
      final msg = ex.toString();
      if (msg.contains('overflowed by')) {
        overflows.add(msg.split('\n').first);
      }
    } while (true);
  }

  void restore() => FlutterError.onError = _prev;
}

Widget _wrapPage(Widget page) => MaterialApp(
      locale: const Locale('zh'),
      localizationsDelegates: S.localizationsDelegates,
      supportedLocales: S.supportedLocales,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF3C5488)),
        textTheme: const TextTheme(bodyLarge: TextStyle(fontSize: 18)),
      ),
      builder: (context, c) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: c!,
      ),
      home: page,
    );

Future<void> _expectNoOverflow(
  WidgetTester tester,
  String name,
  Widget page, {
  required Size physicalSize,
  required double dpr,
}) async {
  tester.view.physicalSize = physicalSize;
  tester.view.devicePixelRatio = dpr;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  localeNotifier.value = const Locale('zh');
  final col = _OverflowCollector();
  col.install();
  try {
    await tester.pumpWidget(_wrapPage(page));
    for (var i = 0; i < 16; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    col.drain(tester);
    // Scroll through whatever scrolls, checking at every offset.
    final scrollables = find.byType(Scrollable);
    if (scrollables.evaluate().isNotEmpty) {
      for (var i = 0; i < 10; i++) {
        try {
          await tester.drag(scrollables.first, const Offset(0, -420));
        } catch (_) {
          break;
        }
        await tester.pump(const Duration(milliseconds: 50));
        col.drain(tester);
      }
    }
  } finally {
    col.restore();
  }
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(milliseconds: 100));
  expect(col.overflows, isEmpty,
      reason: '$name overflowed at $physicalSize @ $dpr: ${col.overflows}');
}

void main() {
  const sizes = <(String, Size, double)>[
    ('360x640dp', Size(360, 640), 1.0),
    ('941x2048px-aspect', Size(941, 2048), 941 / 360),
  ];
  final pages = <(String, Widget Function())>[
    ('home', () => const HomePage()),
    ('archive', () => const ArchivePage()),
    ('notes', () => const NotesPage()),
    ('learn', () => const LearnPage()),
    ('settings', () => const SettingsPage()),
  ];
  for (final (sizeName, size, dpr) in sizes) {
    for (final (pageName, makePage) in pages) {
      testWidgets('no overflow: $pageName @ $sizeName', (tester) async {
        await _expectNoOverflow(tester, pageName, makePage(),
            physicalSize: size, dpr: dpr);
      });
    }
  }
}
