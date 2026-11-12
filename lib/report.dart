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
  final List<StoredNote> notes; // includeInReport only, newest first
  const ReportData({
    required this.attacks,
    required this.checkinDays,
    required this.dizzyDays,
    required this.latestDhi,
    required this.notes,
  });

  bool get isEmpty => attacks.isEmpty && latestDhi == null && notes.isEmpty;
}

/// Assemble the report payload from the raw stores. [checkins] is
/// the checkins.json map; dizzy days count every mild/attack day on
/// file (all-time, matching the all-time attack list below).
ReportData buildReportData({
  required List<StoredAttack> attacks,
  required Map<String, dynamic> checkins,
  required List<StoredNote> notes,
  required List<StoredDhi> dhiResults,
}) {
  var dizzy = 0;
  for (final e in checkins.values) {
    final st = (e as Map?)?['state'];
    if (st == 'mild' || st == 'attack') dizzy++;
  }
  return ReportData(
    attacks: attacks.where((a) => a.mode == 'attack').toList(),
    checkinDays: checkins.length,
    dizzyDays: dizzy,
    latestDhi: dhiResults.isEmpty ? null : dhiResults.first,
    notes: notes.where((n) => n.includeInReport).toList(),
  );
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
