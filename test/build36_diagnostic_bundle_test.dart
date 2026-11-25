// Build36, item F: the diagnostic export ships as ONE zip,
// reconciled against the store.
//
// The defect (device, 2026-11-25): three diagnostic exports
// in a row arrived with exactly the same 10 files - the four
// OLDEST records' sidecars - while the two newest records'
// six sidecars never appeared. The app's collection was
// complete (fresh listing, no cap, no cache); the loss was in
// transport: the export shared every file loose, chat clients
// cap a message at ~10 attachments, and the collection's
// oldest-first path sort put the newest records' files past
// the cut. The fix: pack everything into a single zip (one
// attachment at any record count), and reconcile before
// packing - every record meta in the store implies its
// sidecars, and any that are absent are counted and named in
// the result and in a manifest inside the zip.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:dizzy_today/archive_guard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('buildDiagnosticBundleIn', () {
    late Directory root;
    late Directory docsDir;
    late Directory mediaDir;

    Future<void> seedRecord(int stamp, {bool gyro = true, bool wave = true}) async {
      await File('${mediaDir.path}/$stamp.meta.json')
          .writeAsString('{"stamp": $stamp}');
      if (gyro) {
        await File('${mediaDir.path}/$stamp.gyro.json')
            .writeAsString('{"stamp": $stamp, "qc_diag": {}}');
      }
      if (wave) {
        await File('${mediaDir.path}/$stamp.wave.json')
            .writeAsString('{"stamp": $stamp}');
      }
      // The video itself is never part of the diagnostic set.
      await File('${mediaDir.path}/$stamp.mp4')
          .writeAsBytes(List.filled(128, 9));
    }

    setUp(() async {
      root = await Directory.systemTemp.createTemp('b36_bundle');
      docsDir = Directory('${root.path}/docs');
      mediaDir = Directory('${root.path}/docs/media/proto');
      await mediaDir.create(recursive: true);
      for (final name in ['checkins.json', 'notes.json', 'dhi_results.json']) {
        await File('${docsDir.path}/$name').writeAsString('{}');
      }
    });

    tearDown(() async => root.delete(recursive: true));

    List<String> zipNames(File zip) {
      final decoded = ZipDecoder().decodeBytes(zip.readAsBytesSync());
      return [for (final f in decoded.files) f.name];
    }

    String manifestOf(File zip) {
      final decoded = ZipDecoder().decodeBytes(zip.readAsBytesSync());
      final m = decoded.files.firstWhere((f) => f.name == 'diagnostic_manifest.txt');
      return utf8.decode(m.content as List<int>);
    }

    test('complete fixture: every sidecar and root store is in '
        'the zip, nothing missing, no videos', () async {
      await seedRecord(880101);
      await seedRecord(880102);
      final r = await buildDiagnosticBundleIn(
          docsDir: docsDir,
          mediaDir: mediaDir,
          now: DateTime(2026, 11, 25, 17, 26, 30));
      expect(r.file.uri.pathSegments.last,
          'dizzy-diagnostics-20261125-172630.zip');
      expect(r.recordCount, 2);
      expect(r.expectedSidecars, 6);
      expect(r.missingCount, 0);
      expect(r.packedSidecars, 6);
      final names = zipNames(r.file);
      expect(
          names.toSet(),
          {
            '880101.meta.json', '880101.gyro.json', '880101.wave.json',
            '880102.meta.json', '880102.gyro.json', '880102.wave.json',
            'checkins.json', 'notes.json', 'dhi_results.json',
            'diagnostic_manifest.txt',
          },
          reason: 'one zip carries the whole set - the newest '
              'records included - and no .mp4 ever travels');
      final manifest = manifestOf(r.file);
      expect(manifest, contains('records_in_store: 2'));
      expect(manifest, contains('sidecars_missing: 0'));
    });

    test('one sidecar deleted: the reconciliation counts and '
        'names it instead of dropping it silently', () async {
      await seedRecord(880111);
      await seedRecord(880112, wave: false); // the missing one
      final r = await buildDiagnosticBundleIn(
          docsDir: docsDir, mediaDir: mediaDir);
      expect(r.recordCount, 2);
      expect(r.expectedSidecars, 6);
      expect(r.missingCount, 1);
      expect(r.missingSidecars, ['880112.wave.json']);
      expect(r.packedSidecars, 5);
      final names = zipNames(r.file);
      expect(names, isNot(contains('880112.wave.json')));
      expect(names, contains('880112.meta.json'));
      final manifest = manifestOf(r.file);
      expect(manifest, contains('sidecars_missing: 1'));
      expect(manifest, contains('missing: 880112.wave.json'),
          reason: 'the ledger travels inside the zip itself');
    });

    test('enumeration is complete at chat-cap-busting scale: '
        'six records (18 sidecars) all land in the one zip',
        () async {
      for (var i = 0; i < 6; i++) {
        await seedRecord(880120 + i);
      }
      final r = await buildDiagnosticBundleIn(
          docsDir: docsDir, mediaDir: mediaDir);
      expect(r.recordCount, 6);
      expect(r.missingCount, 0);
      // 18 sidecars + 3 root stores + the manifest.
      expect(zipNames(r.file).length, 22);
    });
  });
}
