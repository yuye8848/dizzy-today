// Visit report (roadmap step 9): a real PDF built from the real
// stores - attacks (meta + wave summaries), daily check-ins, the
// latest DHI record, and only the notes the user ticked in.
//
// Layout follows the clinical 60-second read: overview first, then
// the attack list, a representative waveform, DHI, notes. Wording
// discipline matches the rest of the product: the report is a
// patient-recorded aid and carries NO diagnostic conclusion - the
// disclaimer travels with the document (header + footer).
//
// This file is UI-free: the page supplies every localized string
// through ReportStrings (the label helpers live in main.dart), so
// assembly stays unit-testable.

import 'dart:typed_data';

import 'iris_capture.dart';
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'record_store.dart';

class ReportStrings {
  final String appName;
  final String overview;
  final String periodLine; // precomposed: span + generated date
  final String countsLine; // precomposed: attacks / check-ins / dizzy days
  final String listTitle;
  final String waveTitle;
  final String dhiTitle;
  final String notesTitle;
  final String disclaimer;
  final String empty;
  // Trend block (build27 item 3): the summary line is composed by
  // the page from the computed counts; bucket labels reuse the
  // backfill duration labels so the PDF speaks the app's language.
  final String trendTitle;
  final String Function(int attacks30, int attacks90, int dhiCount)
      trendSummary;
  final String trendFreqLabel;
  final String trendDurLabel;
  final String trendDhiLabel;
  final String Function(String key) durationLabel;
  // Same-scale waveform comparison (build27 item 4).
  final String compareTitle;
  final String Function(StoredAttack a) factLine;
  final String Function(StoredAttack a) waveLine;
  final String Function(StoredDhi d) dhiLine;
  const ReportStrings({
    required this.appName,
    required this.overview,
    required this.periodLine,
    required this.countsLine,
    required this.listTitle,
    required this.waveTitle,
    required this.dhiTitle,
    required this.notesTitle,
    required this.disclaimer,
    required this.empty,
    required this.trendTitle,
    required this.trendSummary,
    required this.trendFreqLabel,
    required this.trendDurLabel,
    required this.trendDhiLabel,
    required this.durationLabel,
    required this.compareTitle,
    required this.factLine,
    required this.waveLine,
    required this.dhiLine,
  });
}

class ReportData {
  final List<StoredAttack> attacks; // mode == attack, newest first
  final int checkinDays;
  final int dizzyDays;
  final StoredDhi? latestDhi;
  final List<StoredDhi> dhiHistory; // all results, newest first
  final List<StoredNote> notes; // includeInReport only, newest first
  const ReportData({
    required this.attacks,
    required this.checkinDays,
    required this.dizzyDays,
    required this.latestDhi,
    this.dhiHistory = const [],
    required this.notes,
  });

  bool get isEmpty => attacks.isEmpty && latestDhi == null && notes.isEmpty;
}

/// Assemble the report payload from the raw stores. [checkins] is
/// the checkins.json map; dizzy days count every mild/attack day on
/// file (all-time, matching the all-time attack list below).
/// Build30: days may hold an event LIST (v2) instead of a single
/// entry (v1) - a day counts once either way, and it is a dizzy
/// day when any of its events is mild or attack.
ReportData buildReportData({
  required List<StoredAttack> attacks,
  required Map<String, dynamic> checkins,
  required List<StoredNote> notes,
  required List<StoredDhi> dhiResults,
}) {
  var dizzy = 0;
  var days = 0;
  for (final v in checkins.values) {
    final events = checkinEventsOf(v);
    if (events.isEmpty) continue;
    days++;
    if (events.any((e) => e['state'] == 'mild' || e['state'] == 'attack')) {
      dizzy++;
    }
  }
  return ReportData(
    attacks: attacks.where((a) => a.mode == 'attack').toList(),
    checkinDays: days,
    dizzyDays: dizzy,
    latestDhi: dhiResults.isEmpty ? null : dhiResults.first,
    dhiHistory: dhiResults,
    notes: notes.where((n) => n.includeInReport).toList(),
  );
}

/// First-page trend summary (build27 item 3), computed from the
/// real stores at generation time - nothing here is stored or
/// cached, so the PDF can never drift from the records.
///
/// The window is the last [windowDays] calendar days including
/// today. [sparse] is the honesty guard the item was approved
/// with: fewer than 3 attacks in the window OR fewer than 2 DHI
/// points means the block renders counts and text only - a curve
/// through two points, or a "trend" of two attacks, would dress
/// noise up as signal.
class TrendData {
  final int windowDays;
  final DateTime windowStart; // first day of the window, 00:00
  final int attacks30;
  final int attacks90;
  final List<int> weeklyCounts; // 7-day buckets, oldest first
  final List<int> durationBuckets; // dur1..dur4 counts in window
  final int durationKnown; // window attacks carrying a duration
  final List<(DateTime, int)> dhiPoints; // in window, oldest first
  final bool sparse;
  const TrendData({
    required this.windowDays,
    required this.windowStart,
    required this.attacks30,
    required this.attacks90,
    required this.weeklyCounts,
    required this.durationBuckets,
    required this.durationKnown,
    required this.dhiPoints,
    required this.sparse,
  });

  bool get hasContent => attacks90 > 0 || dhiPoints.isNotEmpty;
}

TrendData computeTrend({
  required List<StoredAttack> attacks,
  required List<StoredDhi> dhiHistory,
  required DateTime now,
  int windowDays = 90,
}) {
  final today = DateTime(now.year, now.month, now.day);
  // Calendar arithmetic via the DateTime constructor, NOT
  // Duration subtraction: across a DST change a Duration-based
  // start lands at 01:00 and silently drops the window's first
  // day (caught by the item-3 tests on a DST-observing host).
  final start = DateTime(today.year, today.month, today.day - (windowDays - 1));
  final start30 = DateTime(today.year, today.month, today.day - 29);
  final endExclusive = DateTime(today.year, today.month, today.day + 1);
  final buckets = List<int>.filled((windowDays + 6) ~/ 7, 0);
  final durations = List<int>.filled(4, 0);
  var n90 = 0, n30 = 0, durKnown = 0;
  for (final a in attacks) {
    if (a.mode != 'attack') continue;
    final day = DateTime(
        a.startedAt.year, a.startedAt.month, a.startedAt.day);
    if (day.isBefore(start) || day.isAfter(today)) continue;
    n90++;
    if (!day.isBefore(start30)) n30++;
    final idx = day.difference(start).inDays ~/ 7;
    if (idx >= 0 && idx < buckets.length) buckets[idx]++;
    final dk = a.durationKey;
    if (dk == 'dur1' || dk == 'dur2' || dk == 'dur3' || dk == 'dur4') {
      durations[int.parse(dk.substring(3)) - 1]++;
      durKnown++;
    }
  }
  final points = <(DateTime, int)>[
    for (final d in dhiHistory)
      if (!DateTime.fromMillisecondsSinceEpoch(d.ts).isBefore(start) &&
          DateTime.fromMillisecondsSinceEpoch(d.ts).isBefore(endExclusive))
        (DateTime.fromMillisecondsSinceEpoch(d.ts), d.total),
  ]..sort((a, b) => a.$1.compareTo(b.$1));
  return TrendData(
    windowDays: windowDays,
    windowStart: start,
    attacks30: n30,
    attacks90: n90,
    weeklyCounts: buckets,
    durationBuckets: durations,
    durationKnown: durKnown,
    dhiPoints: points,
    sparse: n90 < 3 || points.length < 2,
  );
}

/// Vertical bars for [values] (weekly attack counts, duration
/// buckets). Vector only; the y scale is the series maximum, the
/// baseline is drawn, empty bars leave honest gaps.
void _paintBars(PdfGraphics canvas, PdfPoint size, List<int> values,
    PdfColor bar, PdfColor axis) {
  var maxV = 0;
  for (final v in values) {
    if (v > maxV) maxV = v;
  }
  final top = maxV <= 0 ? 1 : maxV;
  const gap = 3.0;
  final bw = (size.x - gap * (values.length - 1)) / values.length;
  canvas
    ..setStrokeColor(axis)
    ..setLineWidth(0.7)
    ..drawLine(0, 0, size.x, 0)
    ..strokePath();
  for (var i = 0; i < values.length; i++) {
    final v = values[i];
    if (v <= 0) continue;
    canvas
      ..setFillColor(bar)
      ..drawRect(i * (bw + gap), 0, bw, size.y * v / top)
      ..fillPath();
  }
}

/// DHI line over the window: x = time within the window, y = the
/// raw total on its fixed 0-100 scale (never rescaled to the data,
/// so a flat 20 and a flat 80 look different, as they should).
/// No in-chart text: a CustomPaint painter has no access to the
/// document-bound PdfFont in this pdf version, and the values
/// themselves are printed in the DHI section below.
void _paintDhiLine(PdfGraphics canvas, PdfPoint size, TrendData t,
    PdfColor line, PdfColor axis) {
  canvas
    ..setStrokeColor(axis)
    ..setLineWidth(0.7)
    ..drawLine(0, 0, size.x, 0)
    ..strokePath();
  final spanMs = t.windowDays * 86400000.0;
  final startMs = t.windowStart.millisecondsSinceEpoch.toDouble();
  (double, double) xy((DateTime, int) p) => (
        (p.$1.millisecondsSinceEpoch - startMs) / spanMs * size.x,
        p.$2 / 100 * size.y,
      );
  canvas
    ..setStrokeColor(line)
    ..setLineWidth(1.2);
  for (var i = 0; i + 1 < t.dhiPoints.length; i++) {
    final a = xy(t.dhiPoints[i]);
    final b = xy(t.dhiPoints[i + 1]);
    canvas.drawLine(a.$1, a.$2, b.$1, b.$2);
  }
  canvas.strokePath();
  for (final p in t.dhiPoints) {
    final c = xy(p);
    canvas
      ..setFillColor(line)
      ..drawEllipse(c.$1, c.$2, 2.2, 2.2)
      ..fillPath();
  }
}

/// Same-scale baseline-vs-attack waveform comparison (build27
/// item 4). Both thumbnails plot CaptureAnalysis.seriesH - the
/// exact series the app itself displays - against ONE shared y
/// range, so a quiet baseline and a beating attack read honestly
/// side by side; per-chart autoscaling would make them look
/// identical, which is the failure this block exists to avoid.
/// Labels (date + sigma) are composed by the page; the block is
/// omitted entirely when there is no baseline (buildWaveCompare
/// returns null), never rendered half-empty.
class WaveCompare {
  final List<double> attackU;
  final List<double> baselineU;
  final String attackLabel;
  final String baselineLabel;
  const WaveCompare({
    required this.attackU,
    required this.baselineU,
    required this.attackLabel,
    required this.baselineLabel,
  });
}

WaveCompare? buildWaveCompare({
  required CaptureAnalysis? attack,
  required CaptureAnalysis? baseline,
  required String attackLabel,
  required String baselineLabel,
}) {
  if (attack == null || baseline == null) return null;
  if (attack.seriesH.length < 2 || baseline.seriesH.length < 2) {
    return null;
  }
  return WaveCompare(
    attackU: attack.seriesH,
    baselineU: baseline.seriesH,
    attackLabel: attackLabel,
    baselineLabel: baselineLabel,
  );
}

/// One y range spanning BOTH series, padded by 10% of the span
/// plus a small absolute floor so a perfectly flat pair still
/// gets a visible band. Empty/flat fallback is +-0.05 u.
(double, double) sharedWaveRange(List<double> a, List<double> b) {
  var lo = double.infinity, hi = double.negativeInfinity;
  for (final v in [...a, ...b]) {
    if (!v.isFinite) continue;
    if (v < lo) lo = v;
    if (v > hi) hi = v;
  }
  if (!lo.isFinite) return (-0.05, 0.05);
  final pad = (hi - lo) * 0.1 + 0.005;
  return (lo - pad, hi + pad);
}

void _paintWaveLine(PdfGraphics canvas, PdfPoint size, List<double> u,
    (double, double) range, PdfColor color, PdfColor axis) {
  final (lo, hi) = range;
  double x(int i) => size.x * i / (u.length - 1);
  double y(double v) => (v - lo) / (hi - lo) * size.y;
  if (lo < 0 && hi > 0) {
    canvas
      ..setStrokeColor(axis)
      ..setLineWidth(0.6)
      ..drawLine(0, y(0), size.x, y(0))
      ..strokePath();
  }
  canvas
    ..setStrokeColor(color)
    ..setLineWidth(1.0);
  for (var i = 0; i + 1 < u.length; i++) {
    canvas.drawLine(x(i), y(u[i]), x(i + 1), y(u[i + 1]));
  }
  canvas.strokePath();
}

/// Render the PDF. [fontBytes] is the embedded subset CJK font (the
/// system fonts are not available to the PDF renderer; Latin-only
/// built-ins would drop every Chinese character). [wavePng] is the
/// representative waveform rendered by the page from the stored
/// frame series, so the picture is the same curve the app shows.
Future<Uint8List> buildReportPdf(
  ReportData data,
  ReportStrings s, {
  required Uint8List fontBytes,
  required String locale,
  Uint8List? wavePng,
  String? waveCaption,
  TrendData? trend,
  WaveCompare? waveCompare,
}) async {
  final font = pw.Font.ttf(fontBytes.buffer.asByteData());
  final theme = pw.ThemeData.withFont(base: font, bold: font);
  final navy = PdfColor.fromHex('#3C5488');
  final grey = PdfColor.fromHex('#607080');
  final doc = pw.Document();
  final df = DateFormat.yMMMd(locale).add_Hm();
  final dfDay = DateFormat.yMMMd(locale);

  pw.Widget sectionTitle(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 18, bottom: 6),
        child: pw.Text(t, style: pw.TextStyle(fontSize: 14, color: navy)),
      );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      margin: const pw.EdgeInsets.all(40),
      footer: (ctx) => pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(s.disclaimer,
              style: pw.TextStyle(fontSize: 8, color: grey)),
          pw.Text('${ctx.pageNumber} / ${ctx.pagesCount}',
              style: pw.TextStyle(fontSize: 8, color: grey)),
        ],
      ),
      build: (ctx) => [
        pw.Row(
          mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Text(s.appName,
                style: pw.TextStyle(fontSize: 20, color: navy)),
            pw.Text(df.format(DateTime.now()),
                style: pw.TextStyle(fontSize: 10, color: grey)),
          ],
        ),
        pw.SizedBox(height: 4),
        pw.Text(s.disclaimer,
            style: pw.TextStyle(fontSize: 9, color: grey)),
        pw.Divider(color: navy, thickness: 1.2),
        sectionTitle(s.overview),
        pw.Text(s.periodLine, style: const pw.TextStyle(fontSize: 11)),
        pw.SizedBox(height: 2),
        pw.Text(s.countsLine, style: const pw.TextStyle(fontSize: 11)),
        // Trend block (build27 item 3) on the first page, right
        // under the overview counts. Sparse windows render the
        // counts line only - no charts (see TrendData.sparse).
        if (trend != null && trend.hasContent) ...[
          sectionTitle(s.trendTitle),
          pw.Text(
              s.trendSummary(
                  trend.attacks30, trend.attacks90, trend.dhiPoints.length),
              style: const pw.TextStyle(fontSize: 11)),
          if (!trend.sparse) ...[
            pw.SizedBox(height: 8),
            pw.Text(s.trendFreqLabel,
                style: pw.TextStyle(fontSize: 10, color: grey)),
            pw.SizedBox(height: 3),
            pw.CustomPaint(
              size: PdfPoint(PdfPageFormat.a4.width - 80, 72),
              painter: (canvas, size) => _paintBars(canvas, size,
                  trend.weeklyCounts, navy, PdfColor.fromHex('#B0BEC5')),
            ),
            pw.SizedBox(height: 10),
            pw.Row(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                if (trend.durationKnown > 0)
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(s.trendDurLabel,
                            style:
                                pw.TextStyle(fontSize: 10, color: grey)),
                        pw.SizedBox(height: 3),
                        pw.CustomPaint(
                          size: const PdfPoint(0, 56),
                          painter: (canvas, size) => _paintBars(canvas,
                              size, trend.durationBuckets, navy,
                              PdfColor.fromHex('#B0BEC5')),
                        ),
                        pw.SizedBox(height: 2),
                        pw.Row(
                          children: [
                            for (final k in const [
                              'dur1',
                              'dur2',
                              'dur3',
                              'dur4'
                            ])
                              pw.Expanded(
                                child: pw.Text(s.durationLabel(k),
                                    textAlign: pw.TextAlign.center,
                                    style: pw.TextStyle(
                                        fontSize: 8, color: grey)),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                if (trend.durationKnown > 0) pw.SizedBox(width: 18),
                pw.Expanded(
                  child: pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(s.trendDhiLabel,
                          style: pw.TextStyle(fontSize: 10, color: grey)),
                      pw.SizedBox(height: 3),
                      pw.CustomPaint(
                        size: const PdfPoint(0, 56),
                        painter: (canvas, size) => _paintDhiLine(canvas,
                            size, trend, navy, PdfColor.fromHex('#B0BEC5')),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ],
        ],
        // Same-scale comparison (build27 item 4): both series on
        // ONE shared y range; the whole block vanishes without a
        // baseline.
        if (waveCompare != null) ...[
          sectionTitle(s.compareTitle),
          pw.Text(waveCompare.attackLabel,
              style: pw.TextStyle(fontSize: 10, color: grey)),
          pw.SizedBox(height: 3),
          pw.CustomPaint(
            size: PdfPoint(PdfPageFormat.a4.width - 80, 58),
            painter: (canvas, size) => _paintWaveLine(
                canvas,
                size,
                waveCompare.attackU,
                sharedWaveRange(
                    waveCompare.attackU, waveCompare.baselineU),
                navy,
                PdfColor.fromHex('#B0BEC5')),
          ),
          pw.SizedBox(height: 8),
          pw.Text(waveCompare.baselineLabel,
              style: pw.TextStyle(fontSize: 10, color: grey)),
          pw.SizedBox(height: 3),
          pw.CustomPaint(
            size: PdfPoint(PdfPageFormat.a4.width - 80, 58),
            painter: (canvas, size) => _paintWaveLine(
                canvas,
                size,
                waveCompare.baselineU,
                sharedWaveRange(
                    waveCompare.attackU, waveCompare.baselineU),
                navy,
                PdfColor.fromHex('#B0BEC5')),
          ),
        ],
        if (data.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 12),
            child: pw.Text(s.empty, style: const pw.TextStyle(fontSize: 11)),
          ),
        if (data.attacks.isNotEmpty) ...[
          sectionTitle(s.listTitle),
          for (final a in data.attacks) ...[
            pw.Text(df.format(a.startedAt),
                style: const pw.TextStyle(fontSize: 11.5)),
            pw.Text(s.factLine(a), style: const pw.TextStyle(fontSize: 11)),
            if (s.waveLine(a).isNotEmpty)
              pw.Text(s.waveLine(a),
                  style: pw.TextStyle(fontSize: 10, color: grey)),
            pw.Divider(color: PdfColor.fromHex('#D8DEE9'), thickness: 0.5),
          ],
        ],
        if (wavePng != null) ...[
          sectionTitle(s.waveTitle),
          pw.Image(pw.MemoryImage(wavePng),
              width: PdfPageFormat.a4.width - 80),
          if (waveCaption != null)
            pw.Text(waveCaption,
                style: pw.TextStyle(fontSize: 10, color: grey)),
        ],
        if (data.latestDhi != null) ...[
          sectionTitle(s.dhiTitle),
          pw.Text(s.dhiLine(data.latestDhi!),
              style: const pw.TextStyle(fontSize: 11)),
        ],
        if (data.notes.isNotEmpty) ...[
          sectionTitle(s.notesTitle),
          for (final n in data.notes) ...[
            pw.Text(
                '${dfDay.format(DateTime.fromMillisecondsSinceEpoch(n.ts))}  ${n.title}',
                style: const pw.TextStyle(fontSize: 11.5)),
            pw.Text(n.body, style: const pw.TextStyle(fontSize: 11)),
            pw.SizedBox(height: 6),
          ],
        ],
      ],
    ),
  );
  return doc.save();
}
