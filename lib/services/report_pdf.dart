import 'package:flutter/services.dart' show rootBundle;
import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../l10n/tr.dart';
import 'app_prefs.dart';
import '../models/models.dart';

/// Builds the adherence report a patient can keep, print, or send to their
/// doctor or caregiver.
///
/// The numbers are the server's own: the same counts the History screen shows,
/// not worked out again here, so a report and the screen can never disagree.
///
/// A report names medicines and dose times, which is the point of it — unlike a
/// notification, nobody sees it without the patient handing it over.

const _teal = PdfColor.fromInt(0xFF00A2B5);
const _navy = PdfColor.fromInt(0xFF0B3C5D);
const _grey = PdfColor.fromInt(0xFF64808F);
const _rule = PdfColor.fromInt(0xFFD3DEE4);

/// Everything the report shows. Built by the caller from what is already loaded.
class ReportData {
  final String patientName;
  final DateTime from;
  final DateTime to;
  final Adherence adherence;
  final List<Dose> doses;

  /// When a caregiver made it, their name goes on it, so the patient can see
  /// who looked. Null when the patient made it themselves.
  final String? madeBy;

  const ReportData({
    required this.patientName,
    required this.from,
    required this.to,
    required this.adherence,
    required this.doses,
    this.madeBy,
  });
}

String reportFileName(ReportData data) {
  final day = DateFormat('yyyy-MM-dd');
  return 'medicue-${day.format(data.from)}-to-${day.format(data.to)}.pdf';
}

/// The report's typeface, loaded from the app's assets the first time one is
/// made and kept for the rest of the run.
///
/// IBM Plex Sans Arabic covers Arabic and Latin in one family, so an Arabic
/// report and an English one look like the same document. The fonts built into
/// PDF have no Arabic letters at all and would print empty boxes.
/// SIL Open Font Licence; see assets/fonts/OFL.txt.
pw.ThemeData? _theme;

Future<pw.ThemeData> reportTheme() async => _theme ??= pw.ThemeData.withFont(
  base: pw.Font.ttf(await rootBundle.load('assets/fonts/IBMPlexSansArabic-Regular.ttf')),
  bold: pw.Font.ttf(await rootBundle.load('assets/fonts/IBMPlexSansArabic-Bold.ttf')),
);

/// The report as PDF bytes, ready to share or print.
///
/// [theme] carries the typeface; it comes from [reportTheme] in the app. Tests
/// that do not need Arabic letters can leave it out.
Future<List<int>> buildReportPdf(ReportData data, {pw.ThemeData? theme}) async {
  final doc = pw.Document(title: 'MediCue report');
  final day = DateFormat.yMMMd();
  final dayTime = DateFormat.yMMMd().add_jm();

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      theme: theme,
      textDirection: appPrefs.isArabic ? pw.TextDirection.rtl : pw.TextDirection.ltr,
      margin: const pw.EdgeInsets.all(32),
      header: (context) => context.pageNumber == 1
          ? pw.SizedBox()
          : pw.Container(
              alignment: pw.Alignment.centerLeft,
              margin: const pw.EdgeInsets.only(bottom: 12),
              child: pw.Text(
                tr('MediCue report'),
                style: const pw.TextStyle(color: _grey, fontSize: 10),
              ),
            ),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        child: pw.Text(
          tr('Page {n} of {total}', {'n': context.pageNumber, 'total': context.pagesCount}),
          style: const pw.TextStyle(color: _grey, fontSize: 9),
        ),
      ),
      build: (context) => [
        _title(data, day),
        pw.SizedBox(height: 18),
        _summary(data.adherence),
        pw.SizedBox(height: 18),
        if (data.adherence.byMedicine.isNotEmpty) ...[
          _heading(tr('By medicine')),
          _byMedicine(data.adherence.byMedicine),
          pw.SizedBox(height: 18),
        ],
        _heading(tr('Every dose')),
        if (data.doses.isEmpty)
          pw.Text(tr('No doses in these dates.'), style: const pw.TextStyle(color: _grey))
        else
          _doses(data.doses, dayTime),
      ],
    ),
  );
  return doc.save();
}

pw.Widget _title(ReportData data, DateFormat day) => pw.Column(
  crossAxisAlignment: pw.CrossAxisAlignment.start,
  children: [
    pw.Text(
      'MediCue',
      style: pw.TextStyle(color: _teal, fontSize: 22, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 2),
    pw.Text(
      tr('Medicine report'),
      style: pw.TextStyle(color: _navy, fontSize: 16, fontWeight: pw.FontWeight.bold),
    ),
    pw.SizedBox(height: 8),
    pw.Text(data.patientName, style: pw.TextStyle(color: _navy, fontSize: 12)),
    pw.Text(
      '${day.format(data.from)}  -  ${day.format(data.to)}',
      style: const pw.TextStyle(color: _grey, fontSize: 11),
    ),
    if (data.madeBy != null)
      pw.Text(
        tr('Made by {name}', {'name': data.madeBy}),
        style: const pw.TextStyle(color: _grey, fontSize: 10),
      ),
    pw.SizedBox(height: 10),
    pw.Divider(color: _rule, thickness: 1),
  ],
);

pw.Widget _heading(String text) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 6),
  child: pw.Text(
    text,
    style: pw.TextStyle(color: _navy, fontSize: 13, fontWeight: pw.FontWeight.bold),
  ),
);

String _percent(double? value) => value == null ? '-' : '${value.round()}%';

pw.Widget _summary(Adherence a) => pw.Row(
  children: [
    _tile(tr('Taken on time'), _percent(a.onTimePercent)),
    _tile(tr('Taken in all'), _percent(a.adherencePercent)),
    _tile(tr('Missed'), '${a.missed}'),
    _tile(tr('Skipped'), '${a.skipped}'),
    _tile(tr('Doses'), '${a.total}'),
  ],
);

pw.Widget _tile(String label, String value) => pw.Expanded(
  child: pw.Container(
    margin: const pw.EdgeInsets.only(right: 8),
    padding: const pw.EdgeInsets.symmetric(vertical: 10, horizontal: 8),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _rule),
      borderRadius: pw.BorderRadius.circular(4),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(value, style: pw.TextStyle(color: _navy, fontSize: 16, fontWeight: pw.FontWeight.bold)),
        pw.SizedBox(height: 2),
        pw.Text(label, style: const pw.TextStyle(color: _grey, fontSize: 9)),
      ],
    ),
  ),
);

pw.Widget _byMedicine(List<MedicineAdherence> rows) => pw.TableHelper.fromTextArray(
  headers: [tr('Medicine'), tr('Taken'), tr('Late'), tr('Missed'), tr('Skipped'), tr('Adherence')],
  data: [
    for (final m in rows)
      [
        m.medicineName,
        '${m.taken}',
        '${m.late}',
        '${m.missed}',
        '${m.skipped}',
        _percent(m.adherencePercent),
      ],
  ],
  headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _navy),
  headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFE8EEF1)),
  cellStyle: const pw.TextStyle(fontSize: 9),
  cellAlignment: pw.Alignment.centerLeft,
  border: pw.TableBorder.all(color: _rule, width: 0.5),
);

String _statusWord(String status) => switch (status) {
  DoseStatus.taken => tr('Taken'),
  DoseStatus.late => tr('Late'),
  DoseStatus.missed => tr('Missed'),
  DoseStatus.skipped => tr('Skipped'),
  _ => tr('Pending'),
};

pw.Widget _doses(List<Dose> doses, DateFormat dayTime) {
  final sorted = [...doses]..sort((a, b) => a.scheduledAt.compareTo(b.scheduledAt));
  return pw.TableHelper.fromTextArray(
    headers: [tr('Due'), tr('Medicine'), tr('What happened'), tr('Taken at')],
    data: [
      for (final d in sorted)
        [
          dayTime.format(d.scheduledAt.toLocal()),
          d.medicineName,
          _statusWord(d.status),
          d.takenAt == null ? '-' : dayTime.format(d.takenAt!.toLocal()),
        ],
    ],
    headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _navy),
    headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFE8EEF1)),
    cellStyle: const pw.TextStyle(fontSize: 9),
    cellAlignment: pw.Alignment.centerLeft,
    border: pw.TableBorder.all(color: _rule, width: 0.5),
  );
}
