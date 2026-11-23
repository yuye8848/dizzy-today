// Build31 item 4: the standing diagnostic export. Through
// build30 the one-tap full export was reachable only from
// the archive plunge alarm's banner - a user whose app
// misbehaved had no way to send the evidence, and the
// build30 live-QC report ('face in frame, chip says no
// face') had to be diagnosed from screenshots instead of
// from the gyro sidecar's qc_diag block. Settings now has a
// permanent entry sharing ONLY the diagnostic set: every
// sidecar (.gyro.json / .wave.json / .meta.json) + the root
// JSON stores, collected by the same code as the full
// export, filtered by isDiagnosticFileName. Videos are
// excluded by construction - pinned below against a real
// directory tree containing an mp4.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:dizzy_today/archive_guard.dart';
import 'package:dizzy_today/l10n/app_localizations.dart';
import 'package:dizzy_today/main.dart';

void main() {
  group('isDiagnosticFileName', () {
    test('sidecars and root stores are in', () {
      for (final n in [
        '1763888400000.gyro.json',
        '1763888400000.wave.json',
        '1763888400000.meta.json',
        'checkins.json',
        'notes.json',
        'dhi_results.json',
      ]) {
        expect(isDiagnosticFileName(n), isTrue, reason: n);
      }
    });

    test('videos and everything else are out', () {
      for (final n in [
        '1763888400000.mp4',
        'unrelated.json',
        'foo.gyro.json.bak',
        'gyro.json',
        'mycheckins.json',
      ]) {
        expect(isDiagnosticFileName(n), isFalse, reason: n);
      }
    });
  });

  group('collectDiagnosticFilesIn', () {
    test('keeps the full sidecar set, drops the mp4', () async {
      final root = await Directory.systemTemp.createTemp('diag_export');
      addTearDown(() => root.delete(recursive: true));
      final docs = Directory('${root.path}/docs');
      final media = Directory('${root.path}/media');
      await docs.create();
      await media.create();
      Future<void> put(Directory d, String name) =>
          File('${d.path}/$name').writeAsString('{}');
      await put(docs, 'checkins.json');
      await put(docs, 'notes.json');
      await put(docs, 'dhi_results.json');
      await put(docs, 'unrelated.json');
      await put(media, '111.mp4');
      await put(media, '111.gyro.json');
      await put(media, '111.wave.json');
      await put(media, '111.meta.json');
      await put(media, '222.mp4');
      await put(media, '222.gyro.json');
      await put(media, 'stray.txt');

      final files =
          await collectDiagnosticFilesIn(docsDir: docs, mediaDir: media);
      final names = files.map((f) => f.uri.pathSegments.last).toSet();
      expect(names, {
        'checkins.json',
        'notes.json',
        'dhi_results.json',
        '111.gyro.json',
        '111.wave.json',
        '111.meta.json',
        '222.gyro.json',
      });
      expect(names.any((n) => n.endsWith('.mp4')), isFalse,
          reason: 'no video ever rides the diagnostic export');
    });
  });

  group('settings entry', () {
    testWidgets('the diagnostic export entry stands in settings',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: S.localizationsDelegates,
        supportedLocales: S.supportedLocales,
        locale: const Locale('en'),
        home: const SettingsPage(),
      ));
      await tester.pump();
      await tester.scrollUntilVisible(
          find.text('Export diagnostic data'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pump();
      expect(find.text('Export diagnostic data'), findsOneWidget);
      // Tapping it reaches the collect/share path. The
      // collection is real dart:io work, which the widget
      // test's fake-async zone cannot complete - runAsync
      // lets it finish: it fails honestly (no platform dirs,
      // no share plugin) and lands on the standard snackbar.
      // The assertion is that the entry is wired and failure
      // is surfaced, never silent.
      await tester.tap(find.text('Export diagnostic data'));
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text("Sharing isn't available right now."),
          findsOneWidget);
    });
  });
}
