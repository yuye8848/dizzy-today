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
  });

  StoredAttack copyWith({
    String? durationKey,
    String? triggerKey,
    List<String>? symptomKeys,
    int? severity,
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
        waveSummary: waveSummary,
      );

  /// Display label in the demo data's format, e.g. "Nov 12, 07:15"
  /// (attackCard splits on ','; month grouping splits on ' ').
  String get dateLabel {
    final t = startedAt;
    final hh = t.hour.toString().padLeft(2, '0');
    final mm = t.minute.toString().padLeft(2, '0');
    return '${_months[t.month - 1]} ${t.day}, $hh:$mm';
  }

  /// Tri-state key consumed by triLabel(): suspected | noneSeen |
  /// insufficientQuality. Driven by the gated display verdict stored
  /// in the wave sidecar summary, never by the raw detector output.
  String get triKey {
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
      );
}

Future<Directory> mediaProtoDir() async {
  final dir = await getApplicationDocumentsDirectory();
  return Directory('${dir.path}/media/proto');
}

Future<void> saveMeta(StoredAttack r) async {
  try {
    final dir = await mediaProtoDir();
    await dir.create(recursive: true);
    await saveMetaTo(dir, r);
  } catch (_) {
    // Web / no documents dir: the record lives only in memory for
    // this session's saved page; nothing else to do.
  }
}

Future<void> saveMetaTo(Directory dir, StoredAttack r) async {
  await File('${dir.path}/${r.stamp}.meta.json')
      .writeAsString(jsonEncode(r.toJson()));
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
          'beats_h': w['beats_h'],
          'beats_v': w['beats_v'],
          'fps': w['fps'],
          'sigma_u_h': w['sigma_u_h'],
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
