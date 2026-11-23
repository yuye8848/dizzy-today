// Build30 item 1: check-in storage v2 (per-day event lists).
//
// The migration contract pinned here:
//   * a v1 day (single Map) reads as a one-event list - no stored
//     day is lost or rewritten at load;
//   * appending to a v1 day carries the old entry over as the
//     first event;
//   * streak and month stats give IDENTICAL results for the same
//     history stored in v1 form and in v2 form;
//   * a v2 day with several events still counts as ONE day in the
//     month stats / report payload, dizzy when ANY event is
//     mild or attack;
//   * removing a day's last event removes the day key, so the
//     day reads as genuinely unchecked everywhere.
import 'dart:convert';
import 'dart:io';

import 'package:dizzy_today/record_store.dart';
import 'package:dizzy_today/report.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('checkinEventsOf normalisation', () {
    test('v1 single Map reads as one event', () {
      final ev = checkinEventsOf({'state': 'mild', 'ts': 5, 'severity': 3});
      expect(ev.length, 1);
      expect(ev.single['state'], 'mild');
      expect(ev.single['severity'], 3);
    });

    test('v2 List reads as its events, in order', () {
      final ev = checkinEventsOf([
        {'state': 'none', 'ts': 1},
        {'state': 'attack', 'ts': 2},
      ]);
      expect(ev.map((e) => e['state']), ['none', 'attack']);
    });

    test('garbage reads as no events, never throws', () {
      expect(checkinEventsOf(null), isEmpty);
      expect(checkinEventsOf('junk'), isEmpty);
      expect(checkinEventsOf(42), isEmpty);
      expect(checkinEventsOf([1, 'x', {'state': 'none'}]).length, 1);
    });
  });

  group('append / remove against a real directory', () {
    late Directory dir;
    final day = DateTime(2026, 11, 23);
    final key = checkinDayKey(day);

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('fm3_b30_store');
    });
    tearDown(() => dir.delete(recursive: true));

    Future<Map<String, dynamic>> onDisk() async =>
        jsonDecode(await File('${dir.path}/checkins.json').readAsString())
            as Map<String, dynamic>;

    test('append to an empty store writes a one-event list', () async {
      expect(await appendCheckinTo(dir, day, {'state': 'none', 'ts': 10}),
          isTrue);
      final all = await onDisk();
      expect(all[key], [
        {'state': 'none', 'ts': 10},
      ]);
    });

    test('append to a v1 day carries the old entry over first', () async {
      await File('${dir.path}/checkins.json').writeAsString(jsonEncode({
        key: {'state': 'none', 'ts': 1},
      }));
      expect(
          await appendCheckinTo(
              dir, day, {'state': 'mild', 'ts': 2, 'severity': 4}),
          isTrue);
      final all = await loadCheckinsFrom(dir);
      final events = checkinEventsForDay(all, day);
      expect(events.length, 2);
      expect(events[0]['state'], 'none');
      expect(events[0]['ts'], 1);
      expect(events[1]['state'], 'mild');
      // The day is now stored in v2 (list) form.
      expect((await onDisk())[key], isA<List>());
    });

    test('remove drops only the matching event', () async {
      await File('${dir.path}/checkins.json').writeAsString(jsonEncode({
        key: [
          {'state': 'none', 'ts': 1},
          {'state': 'mild', 'ts': 2},
          {'state': 'none', 'ts': 3},
        ],
      }));
      expect(await removeCheckinEventFrom(dir, day, 2), isTrue);
      final events = checkinEventsForDay(await loadCheckinsFrom(dir), day);
      expect(events.map((e) => e['ts']), [1, 3]);
    });

    test('remove works on a v1 day; last removal deletes the key',
        () async {
      await File('${dir.path}/checkins.json').writeAsString(jsonEncode({
        key: {'state': 'mild', 'ts': 7},
      }));
      expect(await removeCheckinEventFrom(dir, day, 7), isTrue);
      final all = await loadCheckinsFrom(dir);
      expect(all.containsKey(key), isFalse);
      expect(checkinStreak(all, day), 0);
    });

    test('remove with an unknown ts changes nothing', () async {
      await File('${dir.path}/checkins.json').writeAsString(jsonEncode({
        key: [
          {'state': 'none', 'ts': 1},
        ],
      }));
      expect(await removeCheckinEventFrom(dir, day, 999), isTrue);
      expect(checkinEventsForDay(await loadCheckinsFrom(dir), day).length, 1);
    });
  });

  group('migration equivalence: v1 form vs v2 form of one history', () {
    // Three checked days ending 2026-11-12; the 11th was mild.
    final v1 = <String, dynamic>{
      '2026-11-10': {'state': 'none', 'ts': 1},
      '2026-11-11': {'state': 'mild', 'ts': 2},
      '2026-11-12': {'state': 'attack', 'ts': 3},
    };
    final v2 = <String, dynamic>{
      '2026-11-10': [
        {'state': 'none', 'ts': 1},
      ],
      '2026-11-11': [
        {'state': 'mild', 'ts': 2},
      ],
      '2026-11-12': [
        {'state': 'attack', 'ts': 3},
      ],
    };

    test('streak identical across formats', () {
      expect(checkinStreak(v2, DateTime(2026, 11, 12)),
          checkinStreak(v1, DateTime(2026, 11, 12)));
      expect(checkinStreak(v2, DateTime(2026, 11, 12)), 3);
    });

    test('month stats identical across formats', () {
      expect(checkinMonthStats(v2, DateTime(2026, 11, 12)),
          checkinMonthStats(v1, DateTime(2026, 11, 12)));
      expect(checkinMonthStats(v2, DateTime(2026, 11, 12)), (3, 2));
    });

    test('report payload identical across formats', () {
      final a = buildReportData(
          attacks: const [], checkins: v1, notes: const [], dhiResults: const []);
      final b = buildReportData(
          attacks: const [], checkins: v2, notes: const [], dhiResults: const []);
      expect(b.checkinDays, a.checkinDays);
      expect(b.dizzyDays, a.dizzyDays);
      expect(b.checkinDays, 3);
      expect(b.dizzyDays, 2);
    });
  });

  group('v2 multi-event days count once', () {
    final all = <String, dynamic>{
      '2026-11-12': [
        {'state': 'none', 'ts': 1},
        {'state': 'mild', 'ts': 2},
        {'state': 'none', 'ts': 3},
      ],
    };

    test('month stats: one day, dizzy via the mild event', () {
      expect(checkinMonthStats(all, DateTime(2026, 11, 12)), (1, 1));
    });

    test('report payload: one check-in day, one dizzy day', () {
      final d = buildReportData(
          attacks: const [], checkins: all, notes: const [], dhiResults: const []);
      expect(d.checkinDays, 1);
      expect(d.dizzyDays, 1);
    });

    test('a day of only none events is not dizzy', () {
      final calm = <String, dynamic>{
        '2026-11-12': [
          {'state': 'none', 'ts': 1},
          {'state': 'none', 'ts': 2},
        ],
      };
      expect(checkinMonthStats(calm, DateTime(2026, 11, 12)), (1, 0));
    });

    test('an empty stored list counts as no check-in at all', () {
      final all = <String, dynamic>{'2026-11-12': const []};
      expect(checkinStreak(all, DateTime(2026, 11, 12)), 0);
      expect(checkinMonthStats(all, DateTime(2026, 11, 12)), (0, 0));
    });
  });

  group('streakFromDayKeys (home merge primitive)', () {
    test('counts back from today, tolerates a pending today', () {
      final keys = {'2026-11-10', '2026-11-11'};
      expect(streakFromDayKeys(keys, DateTime(2026, 11, 12)), 2);
      expect(
          streakFromDayKeys(
              {...keys, '2026-11-12'}, DateTime(2026, 11, 12)),
          3);
      expect(streakFromDayKeys(const {}, DateTime(2026, 11, 12)), 0);
    });
  });
}
