import 'dart:io';

import 'package:dizzy_today/record_store.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Map<String, dynamic> entry(String state) => {'state': state, 'ts': 0};

  test('streak counts consecutive days ending today', () {
    final all = {
      '2026-11-10': entry('none'),
      '2026-11-11': entry('mild'),
      '2026-11-12': entry('attack'),
    };
    expect(checkinStreak(all, DateTime(2026, 11, 12)), 3);
  });

  test('streak survives a not-yet-checked today, breaks on a gap', () {
    final all = {
      '2026-11-10': entry('none'),
      '2026-11-11': entry('mild'),
    };
    // Today (12th) has no check-in yet: streak counts through yesterday.
    expect(checkinStreak(all, DateTime(2026, 11, 12)), 2);
    // A fully missed day ends it.
    final gapped = {'2026-11-10': entry('none')};
    expect(checkinStreak(gapped, DateTime(2026, 11, 12)), 0);
    expect(checkinStreak(const {}, DateTime(2026, 11, 12)), 0);
  });

  test('month stats count check-ins and dizzy days in the month only', () {
    final all = {
      '2026-10-31': entry('attack'),
      '2026-11-01': entry('none'),
      '2026-11-02': entry('mild'),
      '2026-11-03': entry('attack'),
    };
    final (total, dizzy) = checkinMonthStats(all, DateTime(2026, 11, 12));
    expect(total, 3);
    expect(dizzy, 2);
  });

  test('notes persist newest-first and round-trip', () async {
    final dir = await Directory.systemTemp.createTemp('notes');
    addTearDown(() => dir.delete(recursive: true));
    expect(await loadNotesFrom(dir), isEmpty);
    await File('${dir.path}/notes.json').writeAsString(
        '[{"ts":2,"title":"b","body":"second","include_in_report":true},'
        '{"ts":1,"title":"a","body":"first","include_in_report":false}]');
    final notes = await loadNotesFrom(dir);
    expect(notes.length, 2);
    expect(notes.first.title, 'b');
    expect(notes.first.includeInReport, isTrue);
    expect(notes.last.body, 'first');
  });

  test('checkin day key is zero-padded ISO', () {
    expect(checkinDayKey(DateTime(2026, 1, 5)), '2026-01-05');
    expect(checkinDayKey(DateTime(2026, 11, 12)), '2026-11-12');
  });
}
