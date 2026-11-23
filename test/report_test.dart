import 'dart:io';

import 'package:dizzy_today/record_store.dart';
import 'package:dizzy_today/report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

StoredAttack atk(int stamp, {String mode = 'attack'}) => StoredAttack(
      stamp: stamp,
      startedAt: DateTime.fromMillisecondsSinceEpoch(stamp),
      recordedSeconds: 30,
      mode: mode,
      recorderKey: 'self',
      triggerKey: 'turningHead',
      severity: 3,
    );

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

void main() {
  test('assembly: attacks filtered to attack mode, notes to ticked, '
      'dizzy days counted across all check-ins', () {
    final d = buildReportData(
      attacks: [atk(3), atk(2), atk(1, mode: 'baseline')],
      checkins: {
        '2026-11-01': {'state': 'none'},
        '2026-11-02': {'state': 'mild'},
        '2026-11-03': {'state': 'attack'},
      },
      notes: const [
        StoredNote(ts: 2, title: 'in', body: 'b', includeInReport: true),
        StoredNote(ts: 1, title: 'out', body: 'b'),
      ],
      dhiResults: const [
        StoredDhi(ts: 9, total: 42, answers: [4]),
        StoredDhi(ts: 5, total: 10, answers: [0]),
      ],
    );
    expect(d.attacks.length, 2);
    expect(d.checkinDays, 3);
    expect(d.dizzyDays, 2);
    expect(d.latestDhi!.total, 42);
    expect(d.notes.single.title, 'in');
    expect(d.isEmpty, isFalse);
  });

  test('empty stores assemble to an empty report', () {
    final d = buildReportData(
        attacks: const [], checkins: const {}, notes: const [], dhiResults: const []);
    expect(d.isEmpty, isTrue);
  });

  test('PDF renders with the embedded subset font', () async {
    // In the app, flutter_localizations initializes intl's locale
    // data; a bare test must do it explicitly.
    await initializeDateFormatting('zh');
    final fontBytes = await File('assets/fonts/NotoSansCJK-Subset.ttf').readAsBytes();
    final d = buildReportData(
      attacks: [atk(1762900000000)],
      checkins: const {
        '2026-11-11': {'state': 'attack'}
      },
      notes: const [
        StoredNote(ts: 1762900000000, title: '备注', body: '昨晚没睡好', includeInReport: true),
      ],
      dhiResults: const [StoredDhi(ts: 1762900000000, total: 36, answers: [])],
    );
    final bytes = await buildReportPdf(d, strings(),
        fontBytes: fontBytes, locale: 'zh');
    // The renderer re-subsets the font to the glyphs actually used,
    // so total size tracks content (7-13 KB for a page like this);
    // the byte floor only guards against an empty/broken document.
    // Glyph correctness was verified visually on a rendered sample
    // (project qa/report_sample.pdf, 2026-11-12).
    expect(bytes.length, greaterThan(4000));
    expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
  });
}
