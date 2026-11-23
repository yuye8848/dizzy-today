// Build27 item 3 tests: the PDF first-page trend summary.
//
// Two data shapes, as the item demands: a rich window (>= 3
// attacks, >= 2 DHI points) renders charts; a sparse window
// renders counts and text only. The computation is pinned
// exactly - weekly buckets, 30/90 counts, duration buckets, DHI
// points, and BOTH sparse triggers (too few attacks, too few
// DHI points).

import 'dart:io';

import 'package:dizzy_today/record_store.dart';
import 'package:dizzy_today/report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

final now = DateTime(2026, 11, 23, 15);

int ms(int y, int m, int d) => DateTime(y, m, d, 10).millisecondsSinceEpoch;

StoredAttack atk(int y, int m, int d,
        {String mode = 'attack', String dur = ''}) =>
    StoredAttack(
      stamp: ms(y, m, d),
      startedAt: DateTime(y, m, d, 10),
      recordedSeconds: 30,
      mode: mode,
      recorderKey: 'self',
      durationKey: dur,
      severity: 3,
    );

StoredDhi dhi(int y, int m, int d, int total) =>
    StoredDhi(ts: ms(y, m, d), total: total, answers: const []);

ReportStrings strings() => ReportStrings(
      appName: 'Dizzy Today?',
      overview: 'Overview',
      periodLine: 'period',
      countsLine: 'counts',
      listTitle: 'Attack records',
      waveTitle: 'Waveform',
      dhiTitle: 'DHI',
      notesTitle: 'Attached notes',
      disclaimer: 'No diagnostic conclusion.',
      empty: 'No records yet.',
      trendTitle: 'Trend',
      trendSummary: (a30, a90, dhiN) => '30d $a30 · 90d $a90 · DHI $dhiN',
      trendFreqLabel: 'Attacks per week',
      trendDurLabel: 'Attack duration',
      trendDhiLabel: 'DHI score',
      durationLabel: (k) => k,
      compareTitle: 'Waveform comparison',
      factLine: (a) => 'sev ${a.severity}',
      waveLine: (a) => '',
      dhiLine: (d) => 'DHI ${d.total}',
    );

List<StoredAttack> richAttacks() => [
      atk(2026, 11, 20, dur: 'dur2'),
      atk(2026, 11, 10, dur: 'dur1'),
      atk(2026, 10, 5, dur: 'dur3'),
      atk(2026, 9, 1, dur: 'dur4'),
      atk(2026, 8, 26), // window-start boundary: included
      atk(2026, 8, 25, dur: 'dur1'), // one day before: excluded
      atk(2026, 11, 15, mode: 'baseline'), // not an attack: excluded
    ];

List<StoredDhi> richDhi() => [
      dhi(2026, 11, 15, 30),
      dhi(2026, 10, 10, 55),
      dhi(2026, 9, 10, 40),
      dhi(2026, 1, 1, 99), // outside the window
    ];

void main() {
  group('computeTrend - rich window', () {
    final t = computeTrend(
        attacks: richAttacks(), dhiHistory: richDhi(), now: now);
    test('window is the last 90 calendar days including today', () {
      expect(t.windowStart, DateTime(2026, 8, 26));
      expect(t.weeklyCounts.length, 13);
    });
    test('counts: 90d and 30d, mode- and boundary-exact', () {
      expect(t.attacks90, 5);
      expect(t.attacks30, 2);
      expect(t.weeklyCounts.fold<int>(0, (a, b) => a + b), 5);
      expect(t.weeklyCounts[0], 2); // Aug 26 + Sep 1
      expect(t.weeklyCounts[5], 1); // Oct 5
      expect(t.weeklyCounts[10], 1); // Nov 10
      expect(t.weeklyCounts[12], 1); // Nov 20
    });
    test('duration buckets from the backfilled keys only', () {
      expect(t.durationBuckets, [1, 1, 1, 1]);
      expect(t.durationKnown, 4);
    });
    test('DHI points in window, oldest first', () {
      expect(t.dhiPoints.length, 3);
      expect(t.dhiPoints.map((p) => p.$2).toList(), [40, 55, 30]);
    });
    test('not sparse: charts are allowed', () {
      expect(t.sparse, isFalse);
      expect(t.hasContent, isTrue);
    });
  });

  group('computeTrend - sparse windows', () {
    test('fewer than 3 attacks -> sparse even with DHI points', () {
      final t = computeTrend(
        attacks: [atk(2026, 11, 20), atk(2026, 11, 10)],
        dhiHistory: richDhi(),
        now: now,
      );
      expect(t.attacks90, 2);
      expect(t.sparse, isTrue);
    });
    test('fewer than 2 DHI points -> sparse even with attacks', () {
      final t = computeTrend(
        attacks: richAttacks(),
        dhiHistory: [dhi(2026, 11, 15, 30)],
        now: now,
      );
      expect(t.attacks90, 5);
      expect(t.dhiPoints.length, 1);
      expect(t.sparse, isTrue);
    });
    test('empty window -> no content, sparse', () {
      final t = computeTrend(
          attacks: const [], dhiHistory: const [], now: now);
      expect(t.hasContent, isFalse);
      expect(t.sparse, isTrue);
    });
  });

  group('buildReportPdf with a trend block', () {
    Future<List<int>> render(TrendData? trend) async {
      await initializeDateFormatting('zh');
      final fontBytes =
          await File('assets/fonts/NotoSansCJK-Subset.ttf').readAsBytes();
      final d = buildReportData(
        attacks: richAttacks(),
        checkins: const {},
        notes: const [],
        dhiResults: richDhi(),
      );
      expect(d.dhiHistory.length, 4); // history passes through whole
      return buildReportPdf(d, strings(),
          fontBytes: fontBytes, locale: 'zh', trend: trend);
    }

    test('rich trend renders (charts path)', () async {
      final trend = computeTrend(
          attacks: richAttacks(), dhiHistory: richDhi(), now: now);
      final bytes = await render(trend);
      expect(bytes.length, greaterThan(4000));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
    test('sparse trend renders (counts-and-text path)', () async {
      final trend = computeTrend(
        attacks: [atk(2026, 11, 20)],
        dhiHistory: richDhi(),
        now: now,
      );
      expect(trend.sparse, isTrue);
      final bytes = await render(trend);
      expect(bytes.length, greaterThan(4000));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
    test('no trend renders as before', () async {
      final bytes = await render(null);
      expect(bytes.length, greaterThan(4000));
    });
  });
}
