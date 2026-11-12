import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/record_store.dart';
import 'package:flutter_test/flutter_test.dart';

final _epoch = DateTime(2026, 11, 12, 7, 15);

StoredAttack sample({Map<String, dynamic>? wave}) => StoredAttack(
      stamp: 1762900000000,
      startedAt: DateTime(2026, 11, 12, 7, 15),
      recordedSeconds: 24,
      mode: 'attack',
      recorderKey: 'family',
      durationKey: 'dur2',
      triggerKey: 'headTurn',
      symptomKeys: const ['tinnitus', 'nausea'],
      severity: 4,
      qcCode: 'good',
      videoPath: '/x/1762900000000.mp4',
      waveSummary: wave ??
          const {
            'gate': 'ok',
            'tri_display': 'suspectedNystagmus',
            'beats_h': 18,
            'beats_v': 0,
            'fps': 24.5,
            'sigma_u_h': 0.011,
            'frames': 590,
          },
    );

void main() {
  test('json round-trip preserves every field', () {
    final r = sample();
    final back = StoredAttack.fromJson(
        jsonDecode(jsonEncode(r.toJson())) as Map<String, dynamic>);
    expect(back.stamp, r.stamp);
    expect(back.startedAt, r.startedAt);
    expect(back.recordedSeconds, 24);
    expect(back.recorderKey, 'family');
    expect(back.durationKey, 'dur2');
    expect(back.triggerKey, 'headTurn');
    expect(back.symptomKeys, ['tinnitus', 'nausea']);
    expect(back.severity, 4);
    expect(back.qcCode, 'good');
    expect(back.videoPath, r.videoPath);
    expect(back.waveSummary?['tri_display'], 'suspectedNystagmus');
  });

  test('dateLabel matches the card format (Month D, HH:mm)', () {
    expect(sample().dateLabel, 'Nov 12, 07:15');
  });

  test('triKey maps the gated display verdict, never the raw one', () {
    expect(sample().triKey, 'suspected');
    expect(sample(wave: const {'tri_display': 'notSeen'}).triKey, 'noneSeen');
    expect(sample(wave: const {'tri_display': 'insufficientQuality'}).triKey,
        'insufficientQuality');
    final noWave = StoredAttack(
        stamp: 1,
        startedAt: _epoch,
        recordedSeconds: 0,
        mode: 'attack',
        recorderKey: 'self');
    expect(noWave.triKey, 'insufficientQuality');
  });

  test('loadAttacksFrom: meta records + orphan synthesis, newest first',
      () async {
    final dir = await Directory.systemTemp.createTemp('recstore');
    addTearDown(() => dir.delete(recursive: true));
    // one real meta record
    final r = sample();
    await saveMetaTo(dir, r);
    // one orphan trio (build9-era): mp4 + gyro + wave, no meta
    const ostamp = 1762900500000;
    await File('${dir.path}/$ostamp.mp4').writeAsBytes([0]);
    await File('${dir.path}/$ostamp.gyro.json')
        .writeAsString(jsonEncode({'mode': 'attack', 'samples': []}));
    await File('${dir.path}/$ostamp.wave.json').writeAsString(jsonEncode({
      'gate': 'lowFps',
      'tri_display': 'insufficientQuality',
      'beats_h': 3,
      'beats_v': 0,
      'fps': 14.7,
      'sigma_u_h': 0.019,
      'frames': 440,
      'series': [],
    }));
    // one orphan baseline must NOT appear among attacks
    const bstamp = 1762900600000;
    await File('${dir.path}/$bstamp.mp4').writeAsBytes([0]);
    await File('${dir.path}/$bstamp.gyro.json')
        .writeAsString(jsonEncode({'mode': 'baseline', 'samples': []}));

    final out = await loadAttacksFrom(dir);
    expect(out.length, 2);
    expect(out.first.stamp, ostamp); // newest first
    final orphan = out.first;
    expect(orphan.triggerKey, ''); // never invented
    expect(orphan.severity, 0);
    expect(orphan.triKey, 'insufficientQuality');
    expect(orphan.waveSummary?['fps'], 14.7);
    expect(out.last.stamp, r.stamp);
    expect(out.last.triggerKey, 'headTurn');
  });

  test('loadAttacksFrom on a missing directory is empty', () async {
    final out = await loadAttacksFrom(Directory('/nonexistent-xyz-123'));
    expect(out, isEmpty);
  });

  test('loadBaselinesFrom: baseline meta + orphan in, attacks out',
      () async {
    final dir = await Directory.systemTemp.createTemp('basestore');
    addTearDown(() => dir.delete(recursive: true));
    // baseline meta record
    final b = StoredAttack(
        stamp: 1762900700000,
        startedAt: _epoch,
        recordedSeconds: 30,
        mode: 'baseline',
        recorderKey: 'self',
        qcCode: 'good');
    await saveMetaTo(dir, b);
    // attack meta record (sample) must not appear
    await saveMetaTo(dir, sample());
    // orphan baseline (gyro says baseline)
    const ostamp = 1762900800000;
    await File('${dir.path}/$ostamp.mp4').writeAsBytes([0]);
    await File('${dir.path}/$ostamp.gyro.json')
        .writeAsString(jsonEncode({'mode': 'baseline', 'samples': []}));
    final out = await loadBaselinesFrom(dir);
    expect(out.length, 2);
    expect(out.first.stamp, ostamp); // newest first
    expect(out.last.stamp, b.stamp);
    expect(out.last.qcCode, 'good');
  });

  test('corrupt store files are backed up, not silently zeroed',
      () async {
    final dir = await Directory.systemTemp.createTemp('corrupt');
    addTearDown(() => dir.delete(recursive: true));
    await File('${dir.path}/checkins.json').writeAsString('{{{garbage');
    await File('${dir.path}/notes.json').writeAsString('not json');
    await File('${dir.path}/dhi_results.json').writeAsString('###');
    expect(await loadCheckinsFrom(dir), isEmpty);
    expect(await loadNotesFrom(dir), isEmpty);
    expect(await loadDhiResultsFrom(dir), isEmpty);
    final names = await dir.list().map((e) => e.path.split('/').last).toList();
    // Originals renamed aside with their bytes preserved for
    // recovery; the next save starts from a clean file instead of
    // overwriting the only copy (audit 3-2).
    expect(names.where((n) => n.contains('.corrupt-')).length, 3);
    expect(names.contains('checkins.json'), isFalse);
  });
}
