// Real attack-record store (build10 repair, 2026-11-12).
//
// Why this exists: through build9 the archive / doctor view / saved
// page rendered the prototype's hardcoded demo list (kAttacks), while
// real recordings landed in documents/media/proto/ as
// <stamp>.mp4 + .gyro.json + .wave.json with NO index - so a real
// attack never appeared anywhere in the app, the saved page showed a
// demo record as if it were the one just recorded, and the share-to-
// doctor summary described the demo record while attaching the real
// video. This store is the missing index: every completed recording
// gets a <stamp>.meta.json next to its media files, and list/detail
// surfaces read ONLY these records.
//
// Legacy orphans: recordings made before the meta existed (the
// build9 device tests) are synthesised from their media files on
// load - stamp from the filename, wave summary from the .wave.json
// when one was written - so they join the archive retroactively.
// Backfill fields stay empty for orphans (they were never recorded),
// never invented.

import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// How long a record may sit at analysis_state 'pending' before
/// surfaces stop calling it "analysing" (build36). A background
/// pass takes ~2 minutes; ten is five passes' worth of slack -
/// beyond it, the honest reading is that the job died with the
/// process, not that an analysis is under way.
const Duration kStalePendingAfter = Duration(minutes: 10);

class StoredAttack {
  final int stamp; // ms epoch at save time; media filename stem
  final DateTime startedAt;
  final int recordedSeconds;
  final String mode; // attack | baseline
  final String recorderKey; // self | family
  final String durationKey; // dur1..dur4, '' when not backfilled
  final String triggerKey; // '' when not backfilled
  final List<String> symptomKeys;
  final int severity; // 0 = not rated, 1..5 from the backfill selector
  final String qcCode; // good | marginal | poor
  final String? videoPath;
  final Map<String, dynamic>? waveSummary; // gate/tri_display/beats/fps/sigma/frames
  // Build32 (item B): the user's free-text remark for this
  // record, stored in the meta itself. Deliberately NOT part
  // of any report projection - like the free notebook, a remark
  // stays out of the doctor PDF (build32 ships it as never
  // included; the notebook's tick-to-include policy is not
  // extended to remarks).
  final String remark;

  const StoredAttack({
    required this.stamp,
    required this.startedAt,
    required this.recordedSeconds,
    required this.mode,
    required this.recorderKey,
    this.durationKey = '',
    this.triggerKey = '',
    this.symptomKeys = const [],
    this.severity = 0,
    this.qcCode = 'marginal',
    this.videoPath,
    this.waveSummary,
    this.remark = '',
  });

  StoredAttack copyWith({
    String? durationKey,
    String? triggerKey,
    List<String>? symptomKeys,
    int? severity,
    Map<String, dynamic>? waveSummary,
    String? remark,
  }) =>
      StoredAttack(
        stamp: stamp,
        startedAt: startedAt,
        recordedSeconds: recordedSeconds,
        mode: mode,
        recorderKey: recorderKey,
        durationKey: durationKey ?? this.durationKey,
        triggerKey: triggerKey ?? this.triggerKey,
        symptomKeys: symptomKeys ?? this.symptomKeys,
        severity: severity ?? this.severity,
        qcCode: qcCode,
        videoPath: videoPath,
        waveSummary: waveSummary ?? this.waveSummary,
        remark: remark ?? this.remark,
      );

  /// Display label in the demo data's format, e.g. "Nov 12, 07:15"
  /// (attackCard splits on ','; month grouping splits on ' ').
  String get dateLabel {
    final t = startedAt;
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${_months[t.month - 1]} ${t.day}, $hh:$mm';
  }

  /// Lifecycle state of the offline analysis, from the wave
  /// summary: 'recording' (draft written at capture start, build24
  /// item F), 'pending' (saved, analysis still running), 'done'
  /// (final summary written - also the default for pre-build17
  /// records that carry no state field).
  String get analysisState =>
      waveSummary?['analysis_state'] as String? ?? 'done';

  /// Saved but the offline pass has not finished: the archive must
  /// show this as "analysing", never as a quality verdict (build24
  /// item A - a pending record rendered as "insufficient quality"
  /// is what made a saved baseline look lost on 2026-11-22).
  bool get isAnalyzing => analysisState == 'pending';

  /// Draft left by a recording that never reached the stop/save
  /// sequence (page left, app killed). Visible in the archive as
  /// "unfinished" instead of leaving no trace at all (item F).
  bool get isUnfinished => analysisState == 'recording';

  /// When the take landed as a saved record (recording start +
  /// its length): the moment its analysis went 'pending'
  /// (build36). The pending age is measured from here.
  DateTime get landedAt => startedAt.add(Duration(seconds: recordedSeconds));

  /// Pending far beyond any plausible pass, with the threshold
  /// at [kStalePendingAfter] (build36): the background job died
  /// with the process (app swiped away, process reclaimed) or
  /// crashed, and no recovery scan has re-enqueued it yet. On
  /// device 2026-11-25 a record sat at "analysing · ready in
  /// about 2 minutes" for 29 minutes because nothing ever
  /// resumed its job - surfaces must stop calling such a record
  /// "analysing".
  bool isStalePending(DateTime now) =>
      isAnalyzing && now.difference(landedAt) > kStalePendingAfter;

  /// Tri-state key consumed by triLabel(): suspected | noneSeen |
  /// insufficientQuality. Driven by the gated display verdict stored
  /// in the wave sidecar summary, never by the raw detector output.
  /// Build26 (workflow B): the data model's qc=poor ->
  /// insufficient_quality invariant is enforced HERE as well, at
  /// read time, so records saved before the analyzeCapture gate
  /// learned the rule (e.g. the 2026-11-23 baseline: qc poor,
  /// stored tri_display suspected, 207 beats) stop presenting a
  /// verdict their own capture quality disowns - on every surface
  /// that reads triKey, without rewriting stored files.
  String get triKey {
    if (qcCode == 'poor') return 'insufficientQuality';
    final tri = waveSummary?['tri_display'];
    if (tri == 'suspectedNystagmus') return 'suspected';
    if (tri == 'notSeen') return 'noneSeen';
    return 'insufficientQuality';
  }

  Map<String, dynamic> toJson() => {
        'stamp': stamp,
        'started_at': startedAt.millisecondsSinceEpoch,
        'recorded_seconds': recordedSeconds,
        'mode': mode,
        'recorder': recorderKey,
        'duration': durationKey,
        'trigger': triggerKey,
        'symptoms': symptomKeys,
        'severity': severity,
        'qc': qcCode,
        'video': videoPath,
        'wave': waveSummary,
        'remark': remark,
      };

  factory StoredAttack.fromJson(Map<String, dynamic> j) => StoredAttack(
        stamp: (j['stamp'] as num).toInt(),
        startedAt:
            DateTime.fromMillisecondsSinceEpoch((j['started_at'] as num).toInt()),
        recordedSeconds: (j['recorded_seconds'] as num?)?.toInt() ?? 0,
        mode: j['mode'] as String? ?? 'attack',
        recorderKey: j['recorder'] as String? ?? 'self',
        durationKey: j['duration'] as String? ?? '',
        triggerKey: j['trigger'] as String? ?? '',
        symptomKeys: [
          for (final e in (j['symptoms'] as List? ?? const [])) e.toString()
        ],
        severity: (j['severity'] as num?)?.toInt() ?? 0,
        qcCode: j['qc'] as String? ?? 'marginal',
        videoPath: j['video'] as String?,
        waveSummary: (j['wave'] as Map?)?.cast<String, dynamic>(),
        remark: j['remark'] as String? ?? '',
      );
}

Future<Directory> mediaProtoDir() async {
  final dir = await getApplicationDocumentsDirectory();
  return Directory('${dir.path}/media/proto');
}

Future<Directory> appDocsDir() => getApplicationDocumentsDirectory();

/// A store file that fails to parse is renamed aside, never silently
/// treated as empty: the loaders' "empty on error" plus the savers'
/// whole-file rewrite otherwise turn one corrupt byte into a wiped
/// history (audit 3-2). The backup keeps the original bytes on disk
/// for later recovery and makes the loss visible in the file list.
Future<void> _backupCorrupt(File f) async {
  try {
    await f
        .rename('${f.path}.corrupt-${DateTime.now().millisecondsSinceEpoch}');
  } catch (_) {}
}

// ---------- daily check-ins ----------
//
// Through build11 the three-state check-in lived only in widget
// state: the streak on the home page was a hardcoded 12, the mild
// log's slider was wired to nothing, and nothing survived an app
// restart. Check-ins persisted as one JSON object keyed by day,
// ONE entry per day (v1):
//   {"2026-11-12": {"state": "none|mild|attack", "severity": 1-5,
//                   "trigger": "<key>", "duration": "<key>", "ts": ms}}
// state 'attack' was written when a recording was actually saved.
//
// Build30 (v2): a day holds an EVENT LIST - the state can change
// over a day (fine in the morning, an attack at noon, mild in the
// evening) and every change is its own timestamped event:
//   {"2026-11-12": [{"state": "none", "ts": ms}, {"state": "mild",
//                    "severity": 2, "trigger": "...", "ts": ms}]}
// Readers normalise through checkinEventsOf: a v1 single Map
// reads as a one-event list, so no load-time rewrite is needed
// and no stored day is ever lost; a day is rewritten in v2 form
// on its next append/remove. Attack RECORDINGS are no longer
// written here at all - they live in the record store and the
// home timeline merges them at read time (single source of
// truth); v1 'attack' entries already on disk stay readable.

String checkinDayKey(DateTime t) =>
    '${t.year}-${t.month.toString().padLeft(2, '0')}-${t.day.toString().padLeft(2, '0')}';

/// The events of one stored day value, oldest first. v2 values
/// are Lists of event Maps; a v1 value is a single event Map.
/// Anything else (corrupt/hand-edited) reads as no events rather
/// than crashing a reader.
List<Map<String, dynamic>> checkinEventsOf(dynamic dayValue) {
  if (dayValue is List) {
    return [
      for (final e in dayValue)
        if (e is Map) Map<String, dynamic>.from(e),
    ];
  }
  if (dayValue is Map) return [Map<String, dynamic>.from(dayValue)];
  return const [];
}

/// The events stored for [day] in a decoded checkins map.
List<Map<String, dynamic>> checkinEventsForDay(
        Map<String, dynamic> all, DateTime day) =>
    checkinEventsOf(all[checkinDayKey(day)]);

Future<Map<String, dynamic>> loadCheckins() async {
  try {
    return await loadCheckinsFrom(await appDocsDir());
  } catch (_) {
    return {};
  }
}

Future<Map<String, dynamic>> loadCheckinsFrom(Directory dir) async {
  final f = File('${dir.path}/checkins.json');
  if (!await f.exists()) return {};
  try {
    final j = jsonDecode(await f.readAsString());
    if (j is Map<String, dynamic>) return j;
  } catch (_) {}
  await _backupCorrupt(f);
  return {};
}

/// Returns whether the entry actually reached disk. Callers must not
/// show a "saved" state on false (audit 3-1: every save used to
/// report success unconditionally).
///
/// v1 primitive (replace the day's single entry). Build30's home
/// appends with [appendCheckin] instead; this stays for API
/// compatibility with the stored-format history.
Future<bool> saveCheckin(DateTime day, Map<String, dynamic> entry) async {
  try {
    final dir = await appDocsDir();
    final all = await loadCheckinsFrom(dir);
    all[checkinDayKey(day)] = entry;
    await File('${dir.path}/checkins.json').writeAsString(jsonEncode(all));
    return true;
  } catch (_) {
    return false;
  }
}

/// Append [entry] to [day]'s event list (build30, v2). A v1
/// single-Map day is carried over as the list's first event -
/// appending never discards what the old format stored.
Future<bool> appendCheckinTo(
    Directory dir, DateTime day, Map<String, dynamic> entry) async {
  try {
    final all = await loadCheckinsFrom(dir);
    final key = checkinDayKey(day);
    all[key] = [...checkinEventsOf(all[key]), entry];
    await File('${dir.path}/checkins.json').writeAsString(jsonEncode(all));
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> appendCheckin(DateTime day, Map<String, dynamic> entry) async {
  try {
    return await appendCheckinTo(await appDocsDir(), day, entry);
  } catch (_) {
    return false;
  }
}

/// Remove the one event of [day] whose 'ts' equals [ts] (build30:
/// per-event undo on the home timeline, replacing the old
/// whole-day reset). A v1 day's single event is removable the
/// same way. When the last event goes, the day key goes with it,
/// so streak/month readers see a genuinely unchecked day.
Future<bool> removeCheckinEventFrom(Directory dir, DateTime day, int? ts) async {
  try {
    final all = await loadCheckinsFrom(dir);
    final key = checkinDayKey(day);
    final events = checkinEventsOf(all[key]);
    final kept = <Map<String, dynamic>>[];
    var removed = false;
    for (final e in events) {
      if (!removed && (e['ts'] as num?)?.toInt() == ts) {
        removed = true; // drop only the first match
        continue;
      }
      kept.add(e);
    }
    if (!removed) return true; // nothing matched, nothing to write
    if (kept.isEmpty) {
      all.remove(key);
    } else {
      all[key] = kept;
    }
    await File('${dir.path}/checkins.json').writeAsString(jsonEncode(all));
    return true;
  } catch (_) {
    return false;
  }
}

Future<bool> removeCheckinEvent(DateTime day, int? ts) async {
  try {
    return await removeCheckinEventFrom(await appDocsDir(), day, ts);
  } catch (_) {
    return false;
  }
}

/// Consecutive active days ending today (or yesterday, when
/// today has no activity yet - the streak is not broken until
/// the day actually ends without one). [dayKeys] is the set of
/// active day keys (checkinDayKey form); what counts as active
/// is the caller's merge - check-ins alone for [checkinStreak],
/// check-ins ∪ attack-record days on the build30 home page.
int streakFromDayKeys(Set<String> dayKeys, DateTime today) {
  var cursor = DateTime(today.year, today.month, today.day);
  if (!dayKeys.contains(checkinDayKey(cursor))) {
    cursor = cursor.subtract(const Duration(days: 1));
  }
  var n = 0;
  while (dayKeys.contains(checkinDayKey(cursor))) {
    n++;
    cursor = cursor.subtract(const Duration(days: 1));
  }
  return n;
}

/// Consecutive checked-in days ending today (or yesterday, when
/// today has no check-in yet). A day counts when it holds at
/// least one check-in event - the same rule for v1 and v2 data,
/// so a format migration never moves the streak.
int checkinStreak(Map<String, dynamic> all, DateTime today) =>
    streakFromDayKeys(
      {
        for (final e in all.entries)
          if (checkinEventsOf(e.value).isNotEmpty) e.key,
      },
      today,
    );

/// (check-in days, dizzy days) within the calendar month of
/// [now]; a day counts ONCE however many events it holds
/// (build30 v2), and it is a dizzy day when ANY of its events is
/// mild or attack. For v1 data (one event per day) the result is
/// identical to the pre-build30 computation.
(int, int) checkinMonthStats(Map<String, dynamic> all, DateTime now) {
  final prefix =
      '${now.year}-${now.month.toString().padLeft(2, '0')}-';
  var total = 0, dizzy = 0;
  for (final e in all.entries) {
    if (!e.key.startsWith(prefix)) continue;
    final events = checkinEventsOf(e.value);
    if (events.isEmpty) continue;
    total++;
    if (events.any((ev) => ev['state'] == 'mild' || ev['state'] == 'attack')) {
      dizzy++;
    }
  }
  return (total, dizzy);
}

// ---------- notes ----------
//
// The notebook was display-only through build11 (the editor threw
// the text away on save). Notes persist as a JSON list, newest
// first; includeInReport follows the product rule (notes stay out
// of the doctor report unless the user ticks them in, step 9).

class StoredNote {
  final int ts;
  final String title;
  final String body;
  final bool includeInReport;
  const StoredNote(
      {required this.ts,
      required this.title,
      required this.body,
      this.includeInReport = false});

  Map<String, dynamic> toJson() => {
        'ts': ts,
        'title': title,
        'body': body,
        'include_in_report': includeInReport,
      };

  factory StoredNote.fromJson(Map<String, dynamic> j) => StoredNote(
        ts: (j['ts'] as num?)?.toInt() ?? 0,
        title: j['title'] as String? ?? '',
        body: j['body'] as String? ?? '',
        includeInReport: j['include_in_report'] as bool? ?? false,
      );

  StoredNote copyWith({bool? includeInReport}) => StoredNote(
        ts: ts,
        title: title,
        body: body,
        includeInReport: includeInReport ?? this.includeInReport,
      );
}

/// Rewrite the whole notes file (used by the report page's
/// include-in-report toggles, step 9). Returns write success.
Future<bool> saveAllNotes(List<StoredNote> notes) async {
  try {
    final dir = await appDocsDir();
    await File('${dir.path}/notes.json')
        .writeAsString(jsonEncode(notes.map((e) => e.toJson()).toList()));
    return true;
  } catch (_) {
    return false;
  }
}

Future<List<StoredNote>> loadNotes() async {
  try {
    return await loadNotesFrom(await appDocsDir());
  } catch (_) {
    return const [];
  }
}

Future<List<StoredNote>> loadNotesFrom(Directory dir) async {
  final f = File('${dir.path}/notes.json');
  if (!await f.exists()) return const [];
  try {
    final j = jsonDecode(await f.readAsString());
    if (j is List) {
      return [
        for (final e in j)
          if (e is Map<String, dynamic>) StoredNote.fromJson(e)
      ];
    }
  } catch (_) {}
  await _backupCorrupt(f);
  return const [];
}

/// Returns write success (audit 3-1).
Future<bool> appendNote(StoredNote n) async {
  try {
    final dir = await appDocsDir();
    final all = await loadNotesFrom(dir);
    await File('${dir.path}/notes.json')
        .writeAsString(jsonEncode([n.toJson(), ...all.map((e) => e.toJson())]));
    return true;
  } catch (_) {
    return false;
  }
}

/// Remove the note with this ts. Returns success.
Future<bool> deleteNote(int ts) async {
  try {
    final dir = await appDocsDir();
    final all = await loadNotesFrom(dir);
    final next = [for (final e in all) if (e.ts != ts) e];
    await File('${dir.path}/notes.json')
        .writeAsString(jsonEncode(next.map((e) => e.toJson()).toList()));
    return true;
  } catch (_) {
    return false;
  }
}

/// Replace the note with the same ts (edit path). Returns success.
Future<bool> updateNote(StoredNote n) async {
  try {
    final dir = await appDocsDir();
    final all = await loadNotesFrom(dir);
    final next = [for (final e in all) e.ts == n.ts ? n : e];
    await File('${dir.path}/notes.json')
        .writeAsString(jsonEncode(next.map((e) => e.toJson()).toList()));
    return true;
  } catch (_) {
    return false;
  }
}

/// What the stop path may do with a finished take (build34,
/// item 3: save integrity). Judged from two facts only: whether
/// the take's video file is actually on disk (present and
/// non-empty), and whether the record store answered - the
/// pending meta write is the witness, because a store that
/// cannot write a small JSON cannot be blamed for a missing
/// video, and a store that CAN must not be blamed for a chain
/// that produced nothing.
enum TakeSaveVerdict {
  /// Video on disk: land the record normally.
  intact,

  /// Store healthy, video missing/empty: the capture chain
  /// produced nothing (build32's phantom take). The take is
  /// declared failed - no record lands, the draft meta is
  /// removed, the user gets the blocking failure page.
  takeFailed,

  /// Store did not answer: the video question is unanswerable
  /// (its copy may have failed for the same storage reason),
  /// so the build24 semantics govern - saved=false with the
  /// in-memory draft kept for the retry channel.
  storeFailed,
}

/// The verdict, pure so both chains' counterexamples are
/// unit-tested: a CameraX take whose stop reported ok but
/// whose file is missing/empty on a healthy store is
/// [TakeSaveVerdict.takeFailed]; a plugin take whose copy
/// failed because the store was blocked is
/// [TakeSaveVerdict.storeFailed], never a phantom and never
/// a deleted take.
TakeSaveVerdict takeSaveVerdict({
  required bool videoIntact,
  required bool storeHealthy,
}) =>
    videoIntact
        ? TakeSaveVerdict.intact
        : storeHealthy
            ? TakeSaveVerdict.takeFailed
            : TakeSaveVerdict.storeFailed;

/// Returns write success. On web / no documents dir the record
/// lives only in memory for this session's saved page and this
/// returns false - callers surface that instead of pretending the
/// archive has it (audit 3-1).
Future<bool> saveMeta(StoredAttack r) async {
  try {
    final dir = await mediaProtoDir();
    await dir.create(recursive: true);
    await saveMetaTo(dir, r);
    return true;
  } catch (_) {
    return false;
  }
}

Future<void> saveMetaTo(Directory dir, StoredAttack r) async {
  // Atomic replace (build35): write to a sibling temp file and
  // rename over the target. A plain writeAsString truncates
  // first, and a concurrent reader (the backfill page's merge
  // read, a list reload) can catch the file empty or half-written
  // and read the record as ABSENT - the build24 e2e showed a
  // backfill save falling back to its stale pending draft on
  // exactly such a torn read and overwriting the background
  // job's just-landed 'done'. Rename is atomic on the platforms
  // the app ships to, so readers only ever see whole metas. The
  // '.tmp' suffix keeps the temp file out of every '.meta.json'
  // listing while it exists.
  final tmp = File('${dir.path}/${r.stamp}.meta.json.tmp');
  await tmp.writeAsString(jsonEncode(r.toJson()));
  await tmp.rename('${dir.path}/${r.stamp}.meta.json');
}

/// Read ONE record's meta by stamp (build35, item A). The
/// background analysis finisher merges its done summary into
/// the record as it stands when the pass finishes - a whole-
/// store load would work too, but this is the honest primitive:
/// null means the meta is not there (deleted mid-analysis, or
/// never landed), which the finisher treats as "write nothing".
Future<StoredAttack?> loadRecordByStamp(int stamp) async {
  try {
    final dir = await mediaProtoDir();
    return await loadRecordFrom(dir, stamp);
  } catch (_) {
    return null;
  }
}

Future<StoredAttack?> loadRecordFrom(Directory dir, int stamp) async {
  try {
    final f = File('${dir.path}/$stamp.meta.json');
    if (!await f.exists()) return null;
    final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
    return StoredAttack.fromJson(j);
  } catch (_) {
    return null;
  }
}

/// Delete one record's meta by stamp. This exists ONLY for the
/// record page's retake path (build24 item F): a take the user
/// explicitly discards must take its 'recording' draft with it.
/// (The archive's user-facing delete - build32 item B - removes
/// the whole file set via [deleteRecordFilesFrom]; this stays
/// the meta-only primitive for a take that may not have any
/// other files yet.)
Future<bool> deleteMetaByStamp(int stamp) async {
  try {
    final dir = await mediaProtoDir();
    return await deleteMetaFrom(dir, stamp);
  } catch (_) {
    return false;
  }
}

Future<bool> deleteMetaFrom(Directory dir, int stamp) async {
  try {
    final f = File('${dir.path}/$stamp.meta.json');
    if (await f.exists()) await f.delete();
    return true;
  } catch (_) {
    return false;
  }
}

/// The file extensions that make up one record, stem + ext:
/// the video and its three sidecars. Deleting a record means
/// deleting this whole set - a leftover sidecar would
/// resurrect the record as an orphan on the next load.
const List<String> recordFileExtensions = [
  '.mp4',
  '.gyro.json',
  '.wave.json',
  '.meta.json',
];

/// Delete a record's whole file set from [dir] (build32,
/// item B: the archive's user-initiated delete). Missing files
/// are fine (a draft may never have gained a video); a file
/// that exists but cannot be deleted fails the whole call, so
/// the UI never reports a deletion that left files behind.
/// Returns true when the set is gone.
Future<bool> deleteRecordFilesFrom(Directory dir, int stamp) async {
  var ok = true;
  for (final ext in recordFileExtensions) {
    final f = File('${dir.path}/$stamp$ext');
    try {
      if (await f.exists()) await f.delete();
    } catch (_) {
      ok = false;
    }
  }
  return ok;
}

Future<bool> deleteRecordFiles(int stamp) async {
  try {
    final dir = await mediaProtoDir();
    return await deleteRecordFilesFrom(dir, stamp);
  } catch (_) {
    return false;
  }
}

/// Count of record metas (attacks + baselines, drafts included) -
/// the archive guard's census unit (build24 items C/D).
Future<int> countRecordMetasIn(Directory dir) async {
  if (!await dir.exists()) return 0;
  var n = 0;
  await for (final e in dir.list()) {
    if (e is File && e.path.endsWith('.meta.json')) n++;
  }
  return n;
}

/// All attack-mode records, newest first. Reads every *.meta.json
/// and synthesises records for orphan *.mp4 files that predate the
/// meta index. Returns [] on any storage failure (e.g. web).
Future<List<StoredAttack>> loadAttacks() async {
  try {
    final dir = await mediaProtoDir();
    return await loadAttacksFrom(dir);
  } catch (_) {
    return const [];
  }
}

/// Build29 (item 3): read-time direction merge for META records.
/// Meta wave summaries written by builds up to 28 predate the
/// dir_h_image / dir_v_image projection - the values exist in
/// the record's .wave.json sidecar but never reached the summary
/// the PDF report reads. Fill them in memory from the sidecar,
/// exactly the build26 read-time-overlay precedent (triKey):
/// stored files are NOT rewritten, and a summary that already
/// carries the keys (even with null values) is left alone.
Future<void> _mergeSidecarDirections(
    Directory dir, Map<int, StoredAttack> byStamp) async {
  for (final entry in byStamp.entries.toList()) {
    final w = entry.value.waveSummary;
    if (w == null) continue;
    if (w.containsKey('dir_h_image') && w.containsKey('dir_v_image')) {
      continue;
    }
    try {
      final f = File('${dir.path}/${entry.key}.wave.json');
      if (!await f.exists()) continue;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      final merged = Map<String, dynamic>.from(w);
      merged['dir_h_image'] ??= j['dir_h_image'];
      merged['dir_v_image'] ??= j['dir_v_image'];
      byStamp[entry.key] = entry.value.copyWith(waveSummary: merged);
    } catch (_) {
      // A broken sidecar leaves the summary as stored - the
      // direction is an addition, never a reason to lose a record.
    }
  }
}

Future<List<StoredAttack>> loadAttacksFrom(Directory dir) async {
  if (!await dir.exists()) return const [];
  final byStamp = <int, StoredAttack>{};
  await for (final e in dir.list()) {
    if (e is! File) continue;
    final name = e.path.split('/').last;
    if (name.endsWith('.meta.json')) {
      try {
        final j = jsonDecode(await e.readAsString()) as Map<String, dynamic>;
        final r = StoredAttack.fromJson(j);
        if (r.mode == 'attack') byStamp[r.stamp] = r;
      } catch (_) {}
    }
  }
  await _mergeSidecarDirections(dir, byStamp);
  // Orphan media (recorded before the meta index existed): join with
  // whatever the sidecar files can truthfully say, nothing more.
  await for (final e in dir.list()) {
    if (e is! File) continue;
    final name = e.path.split('/').last;
    if (!name.endsWith('.mp4')) continue;
    final stem = name.substring(0, name.length - 4);
    final stamp = int.tryParse(stem);
    if (stamp == null || byStamp.containsKey(stamp)) continue;
    var mode = 'attack';
    Map<String, dynamic>? waveSummary;
    try {
      final gyro = File('${dir.path}/$stem.gyro.json');
      if (await gyro.exists()) {
        final g = jsonDecode(await gyro.readAsString()) as Map<String, dynamic>;
        mode = g['mode'] as String? ?? 'attack';
      }
      final wave = File('${dir.path}/$stem.wave.json');
      if (await wave.exists()) {
        final w = jsonDecode(await wave.readAsString()) as Map<String, dynamic>;
        waveSummary = {
          'gate': w['gate'],
          'tri_display': w['tri_display'],
          'dir_h_image': w['dir_h_image'],
          'dir_v_image': w['dir_v_image'],
          'beats_h': w['beats_h'],
          'beats_v': w['beats_v'],
          'fps': w['fps'],
          'fps_basis': w['fps_basis'],
          'sigma_u_h': w['sigma_u_h'],
          'sigma_u_v': w['sigma_u_v'],
          'sigma_gate': w['sigma_gate'],
          'frames': w['frames'],
        };
      }
    } catch (_) {}
    if (mode != 'attack') continue;
    byStamp[stamp] = StoredAttack(
      stamp: stamp,
      // The stamp was taken at save time; the true start is earlier
      // by the (unknown) recording length - close enough for a label.
      startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
      recordedSeconds: 0,
      mode: mode,
      recorderKey: 'self',
      videoPath: e.path,
      waveSummary: waveSummary,
    );
  }
  final out = byStamp.values.toList()
    ..sort((a, b) => b.stamp.compareTo(a.stamp));
  return out;
}

/// All baseline-mode records, newest first. Through build14 the
/// baseline meta files were written at stop time but NOTHING ever
/// read them - the archive showed a hardcoded baseline card and a
/// fully scripted detail page whether or not a baseline existed
/// (audit 1-1). Orphan synthesis mirrors loadAttacksFrom: a pre-meta
/// .mp4 whose gyro sidecar says baseline joins with empty fields.
Future<List<StoredAttack>> loadBaselines() async {
  try {
    final dir = await mediaProtoDir();
    return await loadBaselinesFrom(dir);
  } catch (_) {
    return const [];
  }
}

Future<List<StoredAttack>> loadBaselinesFrom(Directory dir) async {
  if (!await dir.exists()) return const [];
  final byStamp = <int, StoredAttack>{};
  await for (final e in dir.list()) {
    if (e is! File) continue;
    final name = e.path.split('/').last;
    if (name.endsWith('.meta.json')) {
      try {
        final j = jsonDecode(await e.readAsString()) as Map<String, dynamic>;
        final r = StoredAttack.fromJson(j);
        if (r.mode == 'baseline') byStamp[r.stamp] = r;
      } catch (_) {}
    }
  }
  await _mergeSidecarDirections(dir, byStamp);
  await for (final e in dir.list()) {
    if (e is! File) continue;
    final name = e.path.split('/').last;
    if (!name.endsWith('.mp4')) continue;
    final stem = name.substring(0, name.length - 4);
    final stamp = int.tryParse(stem);
    if (stamp == null || byStamp.containsKey(stamp)) continue;
    var mode = 'attack';
    Map<String, dynamic>? waveSummary;
    try {
      final gyro = File('${dir.path}/$stem.gyro.json');
      if (await gyro.exists()) {
        final g = jsonDecode(await gyro.readAsString()) as Map<String, dynamic>;
        mode = g['mode'] as String? ?? 'attack';
      }
      final wave = File('${dir.path}/$stem.wave.json');
      if (await wave.exists()) {
        final w = jsonDecode(await wave.readAsString()) as Map<String, dynamic>;
        waveSummary = {
          'gate': w['gate'],
          'tri_display': w['tri_display'],
          'dir_h_image': w['dir_h_image'],
          'dir_v_image': w['dir_v_image'],
          'beats_h': w['beats_h'],
          'beats_v': w['beats_v'],
          'fps': w['fps'],
          'fps_basis': w['fps_basis'],
          'sigma_u_h': w['sigma_u_h'],
          'sigma_u_v': w['sigma_u_v'],
          'sigma_gate': w['sigma_gate'],
          'frames': w['frames'],
        };
      }
    } catch (_) {}
    if (mode != 'baseline') continue;
    byStamp[stamp] = StoredAttack(
      stamp: stamp,
      startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
      recordedSeconds: 0,
      mode: mode,
      recorderKey: 'self',
      videoPath: e.path,
      waveSummary: waveSummary,
    );
  }
  final out = byStamp.values.toList()
    ..sort((a, b) => b.stamp.compareTo(a.stamp));
  return out;
}

// ---------- DHI questionnaire results ----------
//
// Through build13 the DHI page kept results in a top-level in-memory
// list: answers vanished on app restart even though the product
// treats the DHI as a record that can travel into the visit report.
// Persisted here in the same JSON-on-disk style as check-ins/notes.
// The app stores the raw total only - no grading, no interpretation
// (spec: record-type questionnaire).

class StoredDhi {
  final int ts; // ms epoch
  final int total; // 0..100 raw score
  final List<int> answers; // 25 items, 0/2/4
  const StoredDhi({required this.ts, required this.total, required this.answers});

  Map<String, dynamic> toJson() => {'ts': ts, 'total': total, 'answers': answers};

  static StoredDhi fromJson(Map<String, dynamic> j) => StoredDhi(
        ts: j['ts'] as int? ?? 0,
        total: j['total'] as int? ?? 0,
        answers: (j['answers'] as List? ?? []).map((e) => (e as num).toInt()).toList(),
      );
}

Future<List<StoredDhi>> loadDhiResults() async {
  try {
    return await loadDhiResultsFrom(await appDocsDir());
  } catch (_) {
    return [];
  }
}

Future<List<StoredDhi>> loadDhiResultsFrom(Directory dir) async {
  final f = File('${dir.path}/dhi_results.json');
  if (!await f.exists()) return [];
  try {
    final j = jsonDecode(await f.readAsString());
    if (j is List) {
      return j
          .whereType<Map<String, dynamic>>()
          .map(StoredDhi.fromJson)
          .toList()
        ..sort((a, b) => b.ts.compareTo(a.ts));
    }
  } catch (_) {}
  await _backupCorrupt(f);
  return [];
}

/// Returns write success (audit 3-1).
Future<bool> saveDhiResult(StoredDhi r) async {
  try {
    final dir = await appDocsDir();
    final all = await loadDhiResultsFrom(dir);
    all.insert(0, r);
    await File('${dir.path}/dhi_results.json')
        .writeAsString(jsonEncode(all.map((e) => e.toJson()).toList()));
    return true;
  } catch (_) {
    return false;
  }
}
