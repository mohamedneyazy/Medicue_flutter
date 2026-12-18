import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../l10n/tr.dart';
import '../models/models.dart';
import '../services/app_prefs.dart';
import '../services/report_pdf.dart';
import '../widgets/common_widgets.dart';
import '../widgets/phone_settings.dart' show InfoBanner;
import '../widgets/ui_helpers.dart';
import 'dose_history_page.dart' show AdherenceRangeLoader, DoseRangeLoader;

/// Makes a report of what was taken over a stretch of days, to keep, print or
/// send to a doctor or a caregiver.
///
/// A caregiver already sees these numbers in the app when the patient has
/// accepted them; this is for everyone else, who cannot be given an account.
class ReportPage extends StatefulWidget {
  final String patientName;
  final DoseRangeLoader loadDoses;
  final AdherenceRangeLoader loadAdherence;

  /// The caregiver making the report; null when the patient makes their own.
  final String? madeBy;

  const ReportPage({
    super.key,
    required this.patientName,
    required this.loadDoses,
    required this.loadAdherence,
    this.madeBy,
  });

  @override
  State<ReportPage> createState() => _ReportPageState();
}

enum _Range { thisMonth, lastMonth, last30, custom }

class _ReportPageState extends State<ReportPage> {
  _Range choice = _Range.thisMonth;
  late DateTime from;
  late DateTime to;

  Adherence? adherence;
  List<Dose> doses = const [];
  bool loading = true;
  bool making = false;
  String? error;

  @override
  void initState() {
    super.initState();
    _setRange(_Range.thisMonth);
  }

  DateTime _dayOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  void _setRange(_Range range, {DateTimeRange? custom}) {
    final today = _dayOnly(DateTime.now());
    switch (range) {
      case _Range.thisMonth:
        from = DateTime(today.year, today.month, 1);
        to = today;
      case _Range.lastMonth:
        final firstOfThis = DateTime(today.year, today.month, 1);
        to = firstOfThis.subtract(const Duration(days: 1));
        from = DateTime(to.year, to.month, 1);
      case _Range.last30:
        from = today.subtract(const Duration(days: 29));
        to = today;
      case _Range.custom:
        if (custom == null) return;
        from = _dayOnly(custom.start);
        to = _dayOnly(custom.end);
    }
    setState(() => choice = range);
    _load();
  }

  Future<void> _load() async {
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final results = await Future.wait([
        widget.loadDoses(from, to),
        widget.loadAdherence(from, to),
      ]);
      if (!mounted) return;
      setState(() {
        doses = results[0] as List<Dose>;
        adherence = results[1] as Adherence;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = tr('Could not load these dates. Check your connection and try again.');
        loading = false;
      });
    }
  }

  Future<void> _pickCustom() async {
    final today = _dayOnly(DateTime.now());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(today.year - 2),
      lastDate: today,
      initialDateRange: DateTimeRange(start: from, end: to),
    );
    if (picked != null) _setRange(_Range.custom, custom: picked);
  }

  Future<void> _share() async {
    final a = adherence;
    if (a == null) return;
    setState(() => making = true);
    try {
      final data = ReportData(
        patientName: widget.patientName,
        from: from,
        to: to,
        adherence: a,
        doses: doses,
        madeBy: widget.madeBy,
      );
      // The built-in PDF fonts have no Arabic letters, so fetch one that has.
      // Without it an Arabic report would print empty boxes.
      final font = appPrefs.isArabic ? await _arabicFont() : null;
      final bytes = await buildReportPdf(data, arabicFont: font);
      await Printing.sharePdf(bytes: Uint8List.fromList(bytes), filename: reportFileName(data));
    } catch (e) {
      if (mounted) {
        showInfo(context, tr('Could not make the report. Please try again.'));
      }
    } finally {
      if (mounted) setState(() => making = false);
    }
  }

  static pw.Font? _cachedArabic;

  /// Google's Noto Sans Arabic, fetched once and kept for the rest of the run.
  /// Null when it cannot be fetched: an English report still prints correctly,
  /// and the caller is told rather than handed a page of empty boxes.
  Future<pw.Font?> _arabicFont() async {
    if (_cachedArabic != null) return _cachedArabic;
    try {
      return _cachedArabic = await PdfGoogleFonts.notoSansArabicRegular();
    } catch (_) {
      return null;
    }
  }

  bool get _ready => adherence != null && !loading;

  @override
  Widget build(BuildContext context) {
    final day = DateFormat.yMMMd();
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr('Report'))),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
          child: Opacity(
            // Nothing to put in a report yet: show the button as not ready
            // rather than letting it be tapped and do nothing.
            opacity: _ready ? 1 : 0.5,
            child: IgnorePointer(
              ignoring: !_ready,
              child: PrimaryButton(
                text: tr('Share as PDF'),
                onPressed: _share,
                loading: making,
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
        children: [
          Text(
            tr('Dates'),
            style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _chip(tr('This month'), _Range.thisMonth),
              _chip(tr('Last month'), _Range.lastMonth),
              _chip(tr('Last 30 days'), _Range.last30),
              ChoiceChip(
                label: Text(tr('Pick dates')),
                selected: choice == _Range.custom,
                onSelected: (_) => _pickCustom(),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${day.format(from)}  -  ${day.format(to)}',
            style: const TextStyle(color: AppColors.textGrey),
          ),
          const SizedBox(height: 18),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (error != null)
            InfoBanner(icon: Icons.wifi_off_rounded, text: error!, action: tr('Try again'), onAction: _load)
          else if (adherence != null) ...[
            _summary(adherence!),
            const SizedBox(height: 18),
            Text(
              tr('{n} doses in these dates.', {'n': doses.length}),
              style: const TextStyle(color: AppColors.textGrey),
            ),
            const SizedBox(height: 6),
            Text(
              tr('The report lists every dose, with the medicine and what happened.'),
              style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String label, _Range range) => ChoiceChip(
    label: Text(label),
    selected: choice == range,
    onSelected: (_) => _setRange(range),
  );

  Widget _summary(Adherence a) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          a.adherencePercent == null ? '-' : '${a.adherencePercent!.round()}%',
          style: const TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: AppColors.primary),
        ),
        Text(tr('of doses taken'), style: const TextStyle(color: AppColors.textGrey)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 6,
          children: [
            _count(tr('Taken'), a.taken + a.late),
            _count(tr('Missed'), a.missed),
            _count(tr('Skipped'), a.skipped),
          ],
        ),
      ],
    ),
  );

  Widget _count(String label, int value) => Text(
    '$label: $value',
    style: const TextStyle(color: AppColors.dark, fontWeight: FontWeight.w600),
  );
}
