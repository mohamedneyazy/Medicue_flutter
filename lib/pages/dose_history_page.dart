import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

typedef DoseRangeLoader = Future<List<Dose>> Function(DateTime from, DateTime to);
typedef AdherenceRangeLoader = Future<Adherence> Function(DateTime from, DateTime to);

/// The backend answers at most this many days per request.
const maxHistoryDays = 92;

enum _Range { week, month, quarter, custom }

/// Full dose history: any date range (up to [maxHistoryDays] days), status
/// filters, adherence for the range and a per-medicine breakdown. Used by
/// the patient (their own doses) and by caregivers (a patient's doses).
class DoseHistoryView extends StatefulWidget {
  final DoseRangeLoader loadDoses;
  final AdherenceRangeLoader loadAdherence;

  /// Builds one dose row (the patient's rows can open photos, for example).
  final Widget Function(Dose dose) doseTile;

  /// Shown above the filters, e.g. a page title.
  final List<Widget> header;

  /// Start with this medicine selected.
  final String? medicineId;

  /// Change this number to make the view load again (e.g. after a dose was taken).
  final int reloadSignal;

  const DoseHistoryView({
    super.key,
    required this.loadDoses,
    required this.loadAdherence,
    required this.doseTile,
    this.header = const [],
    this.medicineId,
    this.reloadSignal = 0,
  });

  @override
  State<DoseHistoryView> createState() => _DoseHistoryViewState();
}

class _DoseHistoryViewState extends State<DoseHistoryView> {
  _Range range = _Range.week;
  late DateTime from;
  late DateTime to;
  String? status; // null = all
  String? medicineId;

  List<Dose> doses = [];
  Adherence? adherence;
  bool loading = true;
  Object? error;
  int _request = 0;

  @override
  void initState() {
    super.initState();
    medicineId = widget.medicineId;
    _setPreset(_Range.week);
    load();
  }

  @override
  void didUpdateWidget(DoseHistoryView old) {
    super.didUpdateWidget(old);
    if (old.reloadSignal != widget.reloadSignal) load();
  }

  void _setPreset(_Range r) {
    final today = dateOnly(DateTime.now());
    final days = switch (r) {
      _Range.week => 7,
      _Range.month => 30,
      _Range.quarter => 90,
      _Range.custom => 7,
    };
    range = r;
    to = today;
    from = today.subtract(Duration(days: days - 1));
  }

  Future<void> load() async {
    final request = ++_request;
    setState(() {
      loading = doses.isEmpty && adherence == null;
      error = null;
    });
    try {
      final results = await Future.wait([
        widget.loadDoses(from, to),
        widget.loadAdherence(from, to),
      ]);
      if (!mounted || request != _request) return;
      setState(() {
        doses = (results[0] as List<Dose>)..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
        adherence = results[1] as Adherence;
        loading = false;
      });
    } catch (e) {
      if (!mounted || request != _request) return;
      setState(() {
        error = e;
        loading = false;
      });
    }
  }

  Future<void> pickRange(_Range r) async {
    if (r != _Range.custom) {
      setState(() => _setPreset(r));
      return load();
    }
    final today = dateOnly(DateTime.now());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: today.subtract(const Duration(days: 365 * 3)),
      lastDate: today,
      initialDateRange: DateTimeRange(start: from, end: to),
      helpText: tr('Up to {n} days', {'n': maxHistoryDays}),
    );
    if (picked == null || !mounted) return;
    final days = picked.end.difference(picked.start).inDays + 1;
    if (days > maxHistoryDays) {
      showError(
        context,
        ApiException(0, 'RANGE_TOO_LONG', tr('Pick at most {n} days at a time.', {'n': maxHistoryDays})),
      );
      return;
    }
    setState(() {
      range = _Range.custom;
      from = dateOnly(picked.start);
      to = dateOnly(picked.end);
    });
    await load();
  }

  List<Dose> get visible =>
      doses
          .where((d) => medicineId == null || d.medicineId == medicineId)
          .where((d) => status == null || d.status == status)
          .toList();

  int countOf(String s) =>
      doses
          .where((d) => medicineId == null || d.medicineId == medicineId)
          .where((d) => d.status == s)
          .length;

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[...widget.header, _rangeChips(), const SizedBox(height: 14)];

    if (loading) {
      children.add(
        const SizedBox(height: 420, child: SkeletonList(count: 4, padding: EdgeInsets.zero)),
      );
    } else if (error != null && adherence == null) {
      children.add(SizedBox(height: 380, child: ErrorRetry(error: error!, onRetry: load)));
    } else {
      final a = adherence!;
      children
        ..add(FadeSlideIn(child: _summary(a)))
        ..add(const SizedBox(height: 18));
      if (a.byMedicine.length > 1 || (a.byMedicine.length == 1 && medicineId != null)) {
        children
          ..add(const SectionHeader('By medicine'))
          ..add(const SizedBox(height: 8))
          ..addAll([
            for (final (i, m) in a.byMedicine.indexed)
              FadeSlideIn(index: i, child: _medicineRow(m)),
          ])
          ..add(const SizedBox(height: 14));
      }
      children
        ..add(_statusChips())
        ..add(const SizedBox(height: 10));
      final list = visible;
      if (list.isEmpty) {
        children.add(
          EmptyState(
            icon: Icons.event_available_outlined,
            title: doses.isEmpty ? tr('No doses in this period') : tr('Nothing matches these filters'),
            message:
                doses.isEmpty
                    ? tr('Doses show up here once reminders are set.')
                    : tr('Try another status or medicine.'),
            compact: true,
          ),
        );
      } else {
        children.addAll(_grouped(list));
      }
    }

    return RefreshIndicator(
      onRefresh: load,
      color: AppColors.primary,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
        children: children,
      ),
    );
  }

  Widget _rangeChips() {
    String label(_Range r) => switch (r) {
      _Range.week => tr('7 days'),
      _Range.month => tr('30 days'),
      _Range.quarter => tr('90 days'),
      _Range.custom => range == _Range.custom ? '${dayLabel(from)} – ${dayLabel(to)}' : tr('Custom'),
    };
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final r in _Range.values)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                avatar:
                    r == _Range.custom
                        ? const Icon(Icons.date_range, size: 16, color: AppColors.primary)
                        : null,
                label: Text(label(r)),
                selected: range == r,
                onSelected: (_) => pickRange(r),
              ),
            ),
        ],
      ),
    );
  }

  Widget _summary(Adherence a) {
    final m =
        medicineId == null
            ? null
            : a.byMedicine.where((x) => x.medicineId == medicineId).firstOrNull;
    final percent = m?.adherencePercent ?? (m == null ? a.adherencePercent : null);
    final onTime = m?.onTimePercent ?? (m == null ? a.onTimePercent : null);
    final taken = m?.taken ?? a.taken;
    final late = m?.late ?? a.late;
    final missed = m?.missed ?? a.missed;
    final skipped = m?.skipped ?? a.skipped;

    Widget stat(String label, int value, String s) {
      final (bg, fg) = statusColors(s);
      final selected = status == s;
      return Expanded(
        child: GestureDetector(
          onTap: () => setState(() => status = selected ? null : s),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: selected ? fg : Colors.transparent, width: 1.5),
            ),
            child: Column(
              children: [
                CountUpText(
                  value,
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: fg),
                ),
                const SizedBox(height: 2),
                Text(tr(label), style: TextStyle(fontSize: 11, color: fg)),
              ],
            ),
          ),
        ),
      );
    }

    return CardBox(
      padding: const EdgeInsets.all(18),
      child: Column(
        children: [
          Row(
            children: [
              ProgressRing(
                value: (percent ?? 0) / 100,
                size: 96,
                stroke: 10,
                color: _ringColor(percent),
                center:
                    percent == null
                        ? const Text(
                          '—',
                          style: TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        )
                        : CountUpText(
                          percent.round(),
                          suffix: '%',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                            color: AppColors.dark,
                          ),
                        ),
              ),
              const SizedBox(width: 18),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      m?.medicineName ?? tr('Adherence'),
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.bold,
                        color: AppColors.dark,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${dayLabel(from)} – ${dayLabel(to)}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      onTime == null
                          ? tr('No finished doses yet')
                          : tr('{n}% on time', {'n': onTime.round()}),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (percent != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        _encouragement(percent),
                        style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              stat('Taken', taken, DoseStatus.taken),
              stat('Late', late, DoseStatus.late),
              stat('Missed', missed, DoseStatus.missed),
              stat('Skipped', skipped, DoseStatus.skipped),
            ],
          ),
        ],
      ),
    );
  }

  Widget _medicineRow(MedicineAdherence m) {
    final selected = medicineId == m.medicineId;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Pressable(
        onTap: () => setState(() => medicineId = selected ? null : m.medicineId),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected ? AppColors.lightBlue : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? AppColors.primary : AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      m.medicineName,
                      style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                    ),
                  ),
                  Text(
                    m.adherencePercent == null ? '—' : '${m.adherencePercent!.round()}%',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: _ringColor(m.adherencePercent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SegmentBar(
                segments: [
                  (m.taken, statusColors(DoseStatus.taken).$2),
                  (m.late, statusColors(DoseStatus.late).$2),
                  (m.missed, statusColors(DoseStatus.missed).$2),
                  (m.skipped, statusColors(DoseStatus.skipped).$2),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                tr('{taken} taken • {late} late • {missed} missed • {skipped} skipped',
                    {'taken': m.taken, 'late': m.late, 'missed': m.missed, 'skipped': m.skipped}),
                style: const TextStyle(fontSize: 11, color: AppColors.textGrey),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusChips() {
    final options = <(String?, String)>[
      (null, 'All'),
      (DoseStatus.taken, 'Taken'),
      (DoseStatus.late, 'Late'),
      (DoseStatus.missed, 'Missed'),
      (DoseStatus.skipped, 'Skipped'),
      (DoseStatus.pending, 'Pending'),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final (value, label) in options)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: FilterChip(
                showCheckmark: false,
                label: Text(value == null ? tr(label) : '${tr(label)} ${countOf(value)}'),
                selected: status == value,
                onSelected: (_) => setState(() => status = value),
              ),
            ),
        ],
      ),
    );
  }

  List<Widget> _grouped(List<Dose> list) {
    final byDay = <DateTime, List<Dose>>{};
    for (final d in list) {
      byDay.putIfAbsent(dateOnly(d.scheduledAt.toLocal()), () => []).add(d);
    }
    final out = <Widget>[];
    var i = 0;
    for (final entry in byDay.entries) {
      final done = entry.value.where((d) => d.isDone).length;
      out.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  dayLabel(entry.key),
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                ),
              ),
              Text(
                tr('{done} of {total} taken', {'done': done, 'total': entry.value.length}),
                style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
              ),
            ],
          ),
        ),
      );
      for (final d in entry.value) {
        out.add(FadeSlideIn(key: ValueKey('h-${d.id}'), index: i++, child: widget.doseTile(d)));
      }
    }
    return out;
  }

  static Color _ringColor(double? percent) {
    if (percent == null) return AppColors.primary;
    if (percent >= 90) return const Color(0xFF239B68);
    if (percent >= 70) return AppColors.primary;
    if (percent >= 50) return const Color(0xFFD58B25);
    return const Color(0xFFC63B3B);
  }

  static String _encouragement(double percent) {
    if (percent >= 95) return tr('Outstanding consistency!');
    if (percent >= 80) return tr('Great work, keep it up.');
    if (percent >= 60) return tr('Good progress, a few slips.');
    return tr('Every dose counts. You can do this.');
  }
}

/// The patient's full history as its own page, optionally for one medicine.
class DoseHistoryPage extends StatelessWidget {
  final String? medicineId;
  final String title;
  final DoseRangeLoader loadDoses;
  final AdherenceRangeLoader loadAdherence;
  final Widget Function(Dose dose) doseTile;

  const DoseHistoryPage({
    super.key,
    required this.loadDoses,
    required this.loadAdherence,
    required this.doseTile,
    this.medicineId,
    this.title = 'Dose History',
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: Text(tr(title))),
    body: DoseHistoryView(
      loadDoses: loadDoses,
      loadAdherence: loadAdherence,
      doseTile: doseTile,
      medicineId: medicineId,
    ),
  );
}
