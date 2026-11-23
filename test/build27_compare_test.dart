// Build27 item 4 tests: the PDF same-scale baseline-vs-attack
// waveform comparison.
//
// The honesty property under test is the SHARED scale: one y
// range spanning both series (never per-chart autoscaling, which
// would make a flat baseline and a beating attack look alike),
// and the all-or-nothing assembly: no baseline -> no block.

import 'dart:io';
import 'dart:math' as math;

import 'package:dizzy_today/iris_capture.dart';
import 'package:dizzy_today/iris_waveform.dart';
import 'package:dizzy_today/record_store.dart';
import 'package:dizzy_today/report.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

FrameLandmarks frame(int tMs, double u) => FrameLandmarks(
      tMs: tMs,
      irisL: Pt(0.33 + u * 0.06, 0.42),
      irisR: Pt(0.67 + u * 0.06, 0.42),
      canthusLi: const Pt(0.36, 0.42),
      canthusLo: const Pt(0.30, 0.42),
      canthusRi: const Pt(0.70, 0.42),
      canthusRo: const Pt(0.64, 0.42),
    );

CaptureAnalysis flat() => analyzeCapture(
    [for (var i = 0; i < 40; i++) frame(i * 50, 0.0)]);

CaptureAnalysis beating() => analyzeCapture([
      for (var i = 0; i < 40; i++)
        frame(i * 50, 0.08 * math.sin(i * 2 * math.pi / 10))
    ]);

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
  group('sharedWaveRange', () {
    test('spans BOTH series extremes with symmetric padding', () {
      final (lo, hi) = sharedWaveRange([-0.02, 0.03], [-0.05, 0.01]);
      // span 0.08 -> pad 0.08*0.1 + 0.005 = 0.013 on each side.
      expect(lo, closeTo(-0.063, 1e-9));
      expect(hi, closeTo(0.043, 1e-9));
      expect(lo, lessThan(-0.05));
      expect(hi, greaterThan(0.03));
    });
    test('flat pair still gets a visible band', () {
      final (lo, hi) = sharedWaveRange([0.0, 0.0], [0.0]);
      expect(lo, closeTo(-0.005, 1e-9));
      expect(hi, closeTo(0.005, 1e-9));
    });
    test('empty input falls back to +-0.05 u', () {
      expect(sharedWaveRange(const [], const []), (-0.05, 0.05));
    });
  });

  group('buildWaveCompare assembly', () {
    test('both analyses present -> block with the display series', () {
      final c = buildWaveCompare(
        attack: beating(),
        baseline: flat(),
        attackLabel: 'attack 2026-11-20 · σ̂ 0.0050 u',
        baselineLabel: 'baseline 2026-11-18 · σ̂ 0.0040 u',
      );
      expect(c, isNotNull);
      expect(c!.attackU.length, greaterThan(10));
      expect(c.baselineU.length, greaterThan(10));
      double peak(List<double> u) =>
          u.fold(0.0, (m, v) => math.max(m, v.abs()));
      // Same data, honestly scaled: the flat baseline's peak is
      // far below the beating attack's.
      expect(peak(c.baselineU), lessThan(peak(c.attackU) / 4));
      final (lo, hi) = sharedWaveRange(c.attackU, c.baselineU);
      expect(lo, lessThanOrEqualTo(-peak(c.attackU)));
      expect(hi, greaterThanOrEqualTo(peak(c.attackU)));
    });
    test('no baseline -> null (block omitted entirely)', () {
      expect(
          buildWaveCompare(
              attack: beating(),
              baseline: null,
              attackLabel: 'a',
              baselineLabel: ''),
          isNull);
    });
    test('no attack analysis -> null', () {
      expect(
          buildWaveCompare(
              attack: null,
              baseline: flat(),
              attackLabel: '',
              baselineLabel: 'b'),
          isNull);
    });
  });

  group('buildReportPdf with a comparison block', () {
    Future<List<int>> render(WaveCompare? cmp) async {
      await initializeDateFormatting('zh');
      final fontBytes =
          await File('assets/fonts/NotoSansCJK-Subset.ttf').readAsBytes();
      final atk = StoredAttack(
        stamp: 1,
        startedAt: DateTime(2026, 11, 20, 10),
        recordedSeconds: 30,
        mode: 'attack',
        recorderKey: 'self',
        severity: 3,
      );
      final d = buildReportData(
        attacks: [atk],
        checkins: const {},
        notes: const [],
        dhiResults: const [],
      );
      return buildReportPdf(d, strings(),
          fontBytes: fontBytes, locale: 'zh', waveCompare: cmp);
    }

    test('with baseline comparison renders', () async {
      final cmp = buildWaveCompare(
          attack: beating(),
          baseline: flat(),
          attackLabel: 'a',
          baselineLabel: 'b');
      final bytes = await render(cmp);
      expect(bytes.length, greaterThan(4000));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
    test('without baseline renders (no block)', () async {
      final bytes = await render(null);
      expect(bytes.length, greaterThan(4000));
      expect(String.fromCharCodes(bytes.take(5)), '%PDF-');
    });
  });
}
