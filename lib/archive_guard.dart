// Archive resilience guard (build24, items C + D).
//
// Born from the 2026-11-22 incident: every pre-build23 record
// vanished between two installs and the app presented the empty
// archive in silence - the user discovered the loss by accident.
// The audit proved the app itself has no deletion mechanism (the
// wipe was install-side), so this guard cannot prevent an
// uninstall from taking the documents directory with it. What it
// DOES guarantee:
//   * a version change snapshots the record index + sidecars
//     (JSON only, no videos) into backups/, keeping 3 generations;
//   * a record-count plunge versus the previous launch is never
//     silent: it is latched as an alarm the archive page renders
//     with a one-tap export of everything that remains.
// The sentinel lives in SharedPreferences (build + count from the
// previous launch); the alarm is a stored JSON object that stays
// until the user dismisses it.

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'build_info.dart';
import 'record_store.dart';

const _kLastBuild = 'guard_last_build';
const _kLastCount = 'guard_last_count';
const _kAlarm = 'guard_alarm_json';

class PlungeAlarm {
  final int oldCount;
  final int newCount;
  final int atMs;
  const PlungeAlarm(
      {required this.oldCount, required this.newCount, required this.atMs});

  Map<String, dynamic> toJson() =>
      {'old': oldCount, 'new': newCount, 'at': atMs};

  static PlungeAlarm? fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      return PlungeAlarm(
        oldCount: (j['old'] as num).toInt(),
        newCount: (j['new'] as num).toInt(),
        atMs: (j['at'] as num?)?.toInt() ?? 0,
      );
    } catch (_) {
      return null;
    }
  }
}

/// A plunge is: any previous non-zero census that now reads zero,
/// or a drop of more than half. (Zero is subsumed by the half rule
/// for oldCount >= 1; both clauses are spelled out because the
/// product spec names them separately.)
bool isPlunge(int oldCount, int newCount) =>
    oldCount > 0 && (newCount == 0 || newCount * 2 < oldCount);

String _pad2(int v) => v.toString().padLeft(2, '0');

/// Snapshot the record index into `backups/<build>-<stamp>/`
/// under the documents directory: the three root JSON stores plus
/// every meta/gyro/wave sidecar.
/// Videos (.mp4) are deliberately NOT copied - a backup that fills
/// the phone would be deleted by the user, and the index + sidecars
/// are what make the archive readable and re-analysable metadata
/// survive. Keeps the newest 3 generations, prunes the rest.
/// Returns the backup directory, or null when there was nothing
/// to back up.
Future<Directory?> backupRecordsIn({
  required Directory docsDir,
  required Directory mediaDir,
  required int build,
  required DateTime now,
}) async {
  final sources = <(File, String)>[]; // (file, relative dest path)
  for (final name in ['checkins.json', 'notes.json', 'dhi_results.json']) {
    final f = File('${docsDir.path}/$name');
    if (await f.exists()) sources.add((f, name));
  }
  if (await mediaDir.exists()) {
    await for (final e in mediaDir.list()) {
      if (e is! File) continue;
      final name = e.path.split('/').last;
      if (name.endsWith('.meta.json') ||
          name.endsWith('.gyro.json') ||
          name.endsWith('.wave.json')) {
        sources.add((e, 'media/$name'));
      }
    }
  }
  if (sources.isEmpty) return null;
  final stamp = '${now.year}${_pad2(now.month)}${_pad2(now.day)}'
      '-${_pad2(now.hour)}${_pad2(now.minute)}${_pad2(now.second)}';
  final dest = Directory('${docsDir.path}/backups/$build-$stamp');
  await dest.create(recursive: true);
  for (final (f, rel) in sources) {
    final out = File('${dest.path}/$rel');
    await out.parent.create(recursive: true);
    await f.copy(out.path);
  }
  // Prune to the newest 3 generations (directory names sort by
  // build then timestamp, so a lexical sort is chronological
  // enough within and across builds).
  final root = Directory('${docsDir.path}/backups');
  final gens = <Directory>[];
  await for (final e in root.list()) {
    if (e is Directory) gens.add(e);
  }
  gens.sort((a, b) => b.path.compareTo(a.path));
  for (final old in gens.skip(3)) {
    try {
      await old.delete(recursive: true);
    } catch (_) {}
  }
  return dest;
}

/// One startup pass: version-change backup (item D) + plunge
/// detection (item C) + sentinel update. Split from runArchiveGuard
/// so tests can drive it against temp directories and a mock
/// SharedPreferences.
Future<void> runArchiveGuardIn({
  required Directory docsDir,
  required Directory mediaDir,
  required SharedPreferences prefs,
  int build = kAppBuild,
  DateTime? now,
}) async {
  final count = await countRecordMetasIn(mediaDir);
  final lastBuild = prefs.getInt(_kLastBuild);
  final lastCount = prefs.getInt(_kLastCount);
  if (lastBuild == null) {
    // First launch under the guard - fresh install OR an upgrade
    // from a pre-guard build. There is no trustworthy "before", so
    // never alarm; still snapshot whatever archive already exists,
    // so a pre-guard archive gains protection from this moment.
    if (count > 0) {
      await backupRecordsIn(
          docsDir: docsDir,
          mediaDir: mediaDir,
          build: build,
          now: now ?? DateTime.now());
    }
  } else {
    if (lastBuild != build) {
      await backupRecordsIn(
          docsDir: docsDir,
          mediaDir: mediaDir,
          build: build,
          now: now ?? DateTime.now());
    }
    if (lastCount != null &&
        isPlunge(lastCount, count) &&
        prefs.getString(_kAlarm) == null) {
      await prefs.setString(
          _kAlarm,
          jsonEncode(PlungeAlarm(
                  oldCount: lastCount,
                  newCount: count,
                  atMs: (now ?? DateTime.now()).millisecondsSinceEpoch)
              .toJson()));
    }
  }
  await prefs.setInt(_kLastBuild, build);
  await prefs.setInt(_kLastCount, count);
}

/// Startup entry point used by main(). Never throws: a guard
/// failure must not cost the user the app itself.
Future<void> runArchiveGuard() async {
  try {
    final docs = await appDocsDir();
    final media = await mediaProtoDir();
    final prefs = await SharedPreferences.getInstance();
    await runArchiveGuardIn(docsDir: docs, mediaDir: media, prefs: prefs);
  } catch (_) {}
}

Future<PlungeAlarm?> loadPlungeAlarm() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    return PlungeAlarm.fromJsonString(prefs.getString(_kAlarm));
  } catch (_) {
    return null;
  }
}

Future<void> dismissPlungeAlarm() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kAlarm);
  } catch (_) {}
}

/// A record the USER deleted on purpose (build32, item B) must
/// never read as a plunge at the next launch: the sentinel
/// count steps down with each user deletion, so the guard's
/// next comparison starts from the post-deletion census.
/// Without this, deleting half the archive by hand would latch
/// the data-loss alarm on the next cold start - the alarm
/// exists for losses the user did NOT choose. Split into an
/// injectable core for tests, like the guard itself.
Future<void> noteUserRecordDeletionIn(SharedPreferences prefs) async {
  final last = prefs.getInt(_kLastCount);
  if (last != null && last > 0) {
    await prefs.setInt(_kLastCount, last - 1);
  }
}

Future<void> noteUserRecordDeletion() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    await noteUserRecordDeletionIn(prefs);
  } catch (_) {}
}

/// Every file the one-tap export carries: the root JSON stores and
/// ALL record files, videos included - after a plunge, what remains
/// is exported whole, not indexed subsets.
Future<List<File>> collectExportFilesIn({
  required Directory docsDir,
  required Directory mediaDir,
}) async {
  final out = <File>[];
  for (final name in ['checkins.json', 'notes.json', 'dhi_results.json']) {
    final f = File('${docsDir.path}/$name');
    if (await f.exists()) out.add(f);
  }
  if (await mediaDir.exists()) {
    await for (final e in mediaDir.list()) {
      if (e is File) out.add(e);
    }
  }
  out.sort((a, b) => a.path.compareTo(b.path));
  return out;
}

Future<List<File>> collectExportFiles() async {
  try {
    return await collectExportFilesIn(
        docsDir: await appDocsDir(), mediaDir: await mediaProtoDir());
  } catch (_) {
    return const [];
  }
}

/// Whether [name] (a basename) belongs to the diagnostic set
/// (build31, item 4): the per-record sidecars (.gyro.json -
/// which carries the qc_diag block - .wave.json, .meta.json)
/// and the root JSON stores. Everything that explains the
/// records, except the recordings themselves.
bool isDiagnosticFileName(String name) =>
    name.endsWith('.gyro.json') ||
    name.endsWith('.wave.json') ||
    name.endsWith('.meta.json') ||
    name == 'checkins.json' ||
    name == 'notes.json' ||
    name == 'dhi_results.json';

/// The diagnostic export's file set (build31, item 4): the
/// full export's collection filtered by [isDiagnosticFileName]
/// - same collection logic, one filter. Videos (.mp4) are
/// excluded by construction: the set stays small enough to
/// share from a phone in one tap, and it is the set a
/// diagnosis actually needs (the build30 live-QC report would
/// have been settled by one of these gyro sidecars).
Future<List<File>> collectDiagnosticFilesIn({
  required Directory docsDir,
  required Directory mediaDir,
}) async {
  final all =
      await collectExportFilesIn(docsDir: docsDir, mediaDir: mediaDir);
  return [
    for (final f in all)
      if (isDiagnosticFileName(f.uri.pathSegments.last)) f,
  ];
}

Future<List<File>> collectDiagnosticFiles() async {
  try {
    return await collectDiagnosticFilesIn(
        docsDir: await appDocsDir(), mediaDir: await mediaProtoDir());
  } catch (_) {
    return const [];
  }
}

/// The outcome of packing one diagnostic bundle (build36,
/// item F): the zip on disk plus the reconciliation ledger -
/// how many records the store holds, how many sidecars those
/// records should have, and which expected sidecars were NOT
/// on disk to pack. The counts travel with the share (the
/// caller prints the missing count in the share text), so a
/// gap in the evidence is reported, never silent.
class DiagnosticBundleResult {
  final File file;
  final int recordCount;
  final int expectedSidecars;
  final int packedFiles;
  final List<String> missingSidecars;
  const DiagnosticBundleResult({
    required this.file,
    required this.recordCount,
    required this.expectedSidecars,
    required this.packedFiles,
    required this.missingSidecars,
  });

  int get missingCount => missingSidecars.length;
  int get packedSidecars => expectedSidecars - missingCount;
}

/// The sidecars one landed record is expected to have in the
/// diagnostic set: its meta (the record itself), its gyro
/// sidecar (carries qc_diag) and its wave sidecar. A record
/// whose analysis never landed legitimately lacks the wave
/// file - it still counts here, deliberately: this is a
/// diagnostic export, and an absent wave sidecar is itself
/// evidence the reader should see counted and named (in the
/// bundle's manifest), not a gap smoothed over.
const List<String> diagnosticSidecarExtensions = [
  '.meta.json',
  '.gyro.json',
  '.wave.json',
];

String _bundleStamp(DateTime t) {
  String p(int v, [int w = 2]) => v.toString().padLeft(w, '0');
  return '${t.year}${p(t.month)}${p(t.day)}-${p(t.hour)}${p(t.minute)}${p(t.second)}';
}

/// Build36 (item F): pack the whole diagnostic set into ONE
/// zip and share that, instead of sharing the files loose.
/// The loose share died at the receiving end: chat clients cap
/// a message at ~10 attachments, the export's path sort is
/// oldest-first, so the sidecars cut off were always the
/// NEWEST records' - on 2026-11-25 the two OKN takes' six
/// files never arrived, three export batches in a row. One zip
/// is one attachment at any record count.
///
/// Before packing, the set is reconciled against the store:
/// every record meta in [mediaDir] implies its sidecars (see
/// [diagnosticSidecarExtensions]); any that are absent are
/// counted and named - in the returned result (the caller
/// reports the count in the share text) and in a manifest file
/// inside the zip itself, so the ledger travels with the
/// evidence. The zip also carries every root store the
/// diagnostic set carries; videos are excluded exactly as
/// before (they are not in the set).
Future<DiagnosticBundleResult> buildDiagnosticBundleIn({
  required Directory docsDir,
  required Directory mediaDir,
  DateTime? now,
}) async {
  final files =
      await collectDiagnosticFilesIn(docsDir: docsDir, mediaDir: mediaDir);
  // Reconcile: the record census comes from the metas on disk,
  // independent of the collection above, so a collection gap
  // would show up here as missing rather than pass silently.
  final recordStamps = <int>{};
  if (await mediaDir.exists()) {
    await for (final e in mediaDir.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (!name.endsWith('.meta.json')) continue;
      final stamp =
          int.tryParse(name.substring(0, name.length - '.meta.json'.length));
      if (stamp != null) recordStamps.add(stamp);
    }
  }
  final presentNames = {for (final f in files) f.uri.pathSegments.last};
  final missing = <String>[];
  var expected = 0;
  final stampsSorted = recordStamps.toList()..sort();
  for (final stamp in stampsSorted) {
    for (final ext in diagnosticSidecarExtensions) {
      expected++;
      final name = '$stamp$ext';
      if (!presentNames.contains(name)) missing.add(name);
    }
  }
  final manifest = StringBuffer()
    ..writeln('Dizzy Today - diagnostic export manifest')
    ..writeln('packed_at: ${(now ?? DateTime.now()).toIso8601String()}')
    ..writeln('records_in_store: ${recordStamps.length}')
    ..writeln('sidecars_expected: $expected')
    ..writeln('sidecars_packed: ${expected - missing.length}')
    ..writeln('sidecars_missing: ${missing.length}');
  for (final name in missing) {
    manifest.writeln('missing: $name');
  }
  manifest.writeln('files_packed: ${files.length}');

  final archive = Archive();
  for (final f in files) {
    final bytes = await f.readAsBytes();
    archive.addFile(
        ArchiveFile(f.uri.pathSegments.last, bytes.length, bytes));
  }
  final manifestBytes = utf8.encode(manifest.toString());
  archive.addFile(
      ArchiveFile('diagnostic_manifest.txt', manifestBytes.length,
          manifestBytes));
  final zipBytes = ZipEncoder().encode(archive);
  final out = File(
      '${docsDir.path}/dizzy-diagnostics-${_bundleStamp(now ?? DateTime.now())}.zip');
  await out.writeAsBytes(zipBytes);
  return DiagnosticBundleResult(
    file: out,
    recordCount: recordStamps.length,
    expectedSidecars: expected,
    packedFiles: files.length,
    missingSidecars: missing,
  );
}

/// The production bundle build: null on any failure, so the
/// settings entry can fail with its standard snackbar instead
/// of pretending an export happened.
Future<DiagnosticBundleResult?> buildDiagnosticBundle() async {
  try {
    return await buildDiagnosticBundleIn(
        docsDir: await appDocsDir(), mediaDir: await mediaProtoDir());
  } catch (_) {
    return null;
  }
}
