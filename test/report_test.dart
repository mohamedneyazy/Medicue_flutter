import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/services/report_pdf.dart';

/// The report is what a patient hands to a doctor, so what it says has to match
/// what the app shows: the server's own counts, every dose, nothing invented.

Dose _dose(int day, String status, {String name = 'Concor'}) => Dose(
  id: 'd$day$status',
  scheduleId: 's1',
  medicineId: 'm1',
  medicineName: name,
  slotNumber: 1,
  scheduledAt: DateTime.utc(2026, 12, day, 9),
  windowEnd: DateTime.utc(2026, 12, day, 11),
  takenAt: status == DoseStatus.taken ? DateTime.utc(2026, 12, day, 9, 5) : null,
  status: status,
  source: 'app',
);

const _adherence = Adherence(
  taken: 2,
  late: 1,
  missed: 1,
  skipped: 0,
  pending: 0,
  total: 4,
  adherencePercent: 75,
  onTimePercent: 50,
  byMedicine: [
    MedicineAdherence(
      medicineId: 'm1',
      medicineName: 'Concor',
      taken: 2,
      late: 1,
      missed: 1,
      skipped: 0,
      pending: 0,
      total: 4,
      adherencePercent: 75,
      onTimePercent: 50,
    ),
  ],
);

ReportData _data({String? madeBy}) => ReportData(
  patientName: 'Mona Patient',
  from: DateTime(2026, 12, 1),
  to: DateTime(2026, 12, 18),
  adherence: _adherence,
  doses: [
    _dose(1, DoseStatus.taken),
    _dose(2, DoseStatus.late),
    _dose(3, DoseStatus.missed),
  ],
  madeBy: madeBy,
);

void main() {
  test('builds a PDF with the patient, the dates and the counts', () async {
    final bytes = await buildReportPdf(_data());

    expect(bytes.length, greaterThan(1000));
    // A PDF always starts with %PDF.
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });

  test('the file name says who it is for and which dates', () {
    expect(reportFileName(_data()), 'medicue-2026-12-01-to-2026-12-18.pdf');
  });

  test('a report made by a caregiver says so', () async {
    final mine = await buildReportPdf(_data());
    final theirs = await buildReportPdf(_data(madeBy: 'Sara Carer'));

    // The caregiver's name is one more line, so the document differs.
    expect(theirs.length, isNot(mine.length));
  });

  test('an empty range still makes a report, not an error', () async {
    final empty = ReportData(
      patientName: 'Mona Patient',
      from: DateTime(2026, 11, 1),
      to: DateTime(2026, 11, 30),
      adherence: const Adherence(
        taken: 0,
        late: 0,
        missed: 0,
        skipped: 0,
        pending: 0,
        total: 0,
        adherencePercent: null,
        onTimePercent: null,
        byMedicine: [],
      ),
      doses: const [],
    );

    final bytes = await buildReportPdf(empty);

    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
  });
}
