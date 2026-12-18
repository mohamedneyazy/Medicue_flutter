import 'package:flutter/material.dart';

import '../models/models.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';
import '../l10n/tr.dart';
import '../services/app_prefs.dart';

/// How a schedule repeats.
enum RepeatMode { everyDay, everyNDays, weekdays }

/// What the user is choosing for one schedule: reminder times, how it
/// repeats and how long the course lasts. Turns into the backend's
/// times / days_of_week / every_n_days / start_date / end_date.
class ScheduleDraft {
  List<TimeOfDay> times;
  RepeatMode repeat;
  int everyNDays;
  Set<int> weekdays;
  DateTime startDate;
  DateTime? endDate;

  ScheduleDraft({
    List<TimeOfDay>? times,
    this.repeat = RepeatMode.everyDay,
    this.everyNDays = 2,
    Set<int>? weekdays,
    DateTime? startDate,
    this.endDate,
  }) : times = times ?? [const TimeOfDay(hour: 8, minute: 0)],
       weekdays = weekdays ?? {DateTime.now().weekday},
       startDate = dateOnly(startDate ?? DateTime.now());

  factory ScheduleDraft.fromSchedule(Schedule s) {
    final allDays = s.daysOfWeek.length == 7;
    return ScheduleDraft(
      times: s.times.map(_parse).toList(),
      repeat:
          !allDays
              ? RepeatMode.weekdays
              : s.everyNDays > 1
              ? RepeatMode.everyNDays
              : RepeatMode.everyDay,
      everyNDays: s.everyNDays > 1 ? s.everyNDays : 2,
      weekdays: s.daysOfWeek.toSet(),
      startDate: s.startDate,
      endDate: s.endDate,
    );
  }

  static TimeOfDay _parse(String hhmm) {
    final p = hhmm.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  static String hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  /// Sorted "HH:MM" without duplicates.
  List<String> get timeStrings => (times.map(hhmm).toSet().toList()..sort());

  List<int> get daysOfWeek =>
      repeat == RepeatMode.weekdays ? (weekdays.toList()..sort()) : const [1, 2, 3, 4, 5, 6, 7];

  int get everyN => repeat == RepeatMode.everyNDays ? everyNDays : 1;

  /// Spreads [count] reminders evenly over the waking day from the first.
  void spreadTimes(int count) {
    final first = times.isEmpty ? const TimeOfDay(hour: 8, minute: 0) : times.first;
    final start = first.hour * 60 + first.minute;
    final gap = switch (count) {
      2 => 12 * 60,
      3 => 6 * 60,
      4 => 4 * 60,
      _ => 0,
    };
    times = [
      for (var i = 0; i < count; i++)
        TimeOfDay(hour: ((start + i * gap) ~/ 60) % 24, minute: (start + i * gap) % 60),
    ];
  }

  /// Null when OK, otherwise what to fix.
  String? validate() {
    if (times.isEmpty) return tr('Add at least one reminder time.');
    if (repeat == RepeatMode.weekdays && weekdays.isEmpty) return tr('Pick at least one day.');
    final end = endDate;
    if (end != null && end.isBefore(startDate)) return tr('The end date is before the start date.');
    return null;
  }

  /// One line for summaries, e.g. "8:00 AM, 8:00 PM • Every 2 days • until 14 Dec 2026".
  String get summary {
    final repeatText = switch (repeat) {
      RepeatMode.everyDay => tr('every day'),
      RepeatMode.everyNDays => everyNDays == 2
          ? tr('every other day')
          : tr('every {n} days', {'n': everyNDays}),
      RepeatMode.weekdays => tr('on {days}', {
          'days': daysOfWeek.map((d) => weekdayNames[d - 1]).join(appPrefs.isArabic ? '، ' : ', '),
        }),
    };
    final end = endDate;
    final days = end == null ? null : end.difference(startDate).inDays + 1;
    final courseText = end == null
        ? tr('ongoing')
        : tr('for {days}', {'days': trCount(days!, '{n} day', '{n} days')});
    final comma = appPrefs.isArabic ? '، ' : ', ';
    return '${timeStrings.map(formatHhMm).join(comma)} • $repeatText • $courseText';
  }
}

/// The fields for a [ScheduleDraft]. Calls [onChanged] after every edit.
class ScheduleEditor extends StatelessWidget {
  final ScheduleDraft draft;
  final VoidCallback onChanged;

  const ScheduleEditor({super.key, required this.draft, required this.onChanged});

  static const _durations = [null, 7, 14, 30, 90];

  @override
  Widget build(BuildContext context) {
    final d = draft;
    final selectedDuration =
        d.endDate == null ? null : d.endDate!.difference(d.startDate).inDays + 1;
    final presetDuration = _durations.contains(selectedDuration);

    Future<void> pickTime(int? index) async {
      final picked = await showTimePicker(
        context: context,
        initialTime:
            index == null
                ? (d.times.isEmpty ? const TimeOfDay(hour: 8, minute: 0) : d.times.last)
                : d.times[index],
      );
      if (picked == null) return;
      if (index == null) {
        d.times.add(picked);
      } else {
        d.times[index] = picked;
      }
      d.times.sort((a, b) => (a.hour * 60 + a.minute).compareTo(b.hour * 60 + b.minute));
      onChanged();
    }

    Future<void> pickDate({required bool end}) async {
      final now = dateOnly(DateTime.now());
      final initial = end ? (d.endDate ?? d.startDate.add(const Duration(days: 6))) : d.startDate;
      // New courses start today or later; an existing one may keep its start.
      final first = end ? d.startDate : (d.startDate.isBefore(now) ? d.startDate : now);
      final picked = await showDatePicker(
        context: context,
        initialDate: initial.isBefore(first) ? first : initial,
        firstDate: first,
        lastDate: now.add(const Duration(days: 365 * 3)),
        helpText: end ? tr('Last day of the course') : tr('First day'),
      );
      if (picked == null) return;
      if (end) {
        d.endDate = dateOnly(picked);
      } else {
        final length = d.endDate?.difference(d.startDate);
        d.startDate = dateOnly(picked);
        // Keep the course length when the start moves.
        if (length != null) d.endDate = d.startDate.add(length);
      }
      onChanged();
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _label('Reminder times'),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final n in [1, 2, 3, 4])
              ChoiceChip(
                label: Text(tr('{n}×/day', {'n': n})),
                selected: d.times.length == n,
                onSelected: (_) {
                  d.spreadTimes(n);
                  onChanged();
                },
              ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (var i = 0; i < d.times.length; i++)
              InputChip(
                avatar: const Icon(Icons.alarm, size: 18, color: AppColors.primary),
                label: Text(
                  formatHhMm(ScheduleDraft.hhmm(d.times[i])),
                  style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
                ),
                onPressed: () => pickTime(i),
                onDeleted:
                    d.times.length > 1
                        ? () {
                          d.times.removeAt(i);
                          onChanged();
                        }
                        : null,
              ),
            if (d.times.length < 6)
              ActionChip(
                avatar: const Icon(Icons.add, size: 18, color: AppColors.primary),
                label: Text(tr('Add time')),
                onPressed: () => pickTime(null),
              ),
          ],
        ),
        const SizedBox(height: 20),
        _label('Repeat'),
        SegmentedButton<RepeatMode>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            selectedBackgroundColor: AppColors.lightBlue,
            selectedForegroundColor: AppColors.dark,
            side: const BorderSide(color: AppColors.border),
          ),
          segments: [
            ButtonSegment(value: RepeatMode.everyDay, label: Text(tr('Daily'))),
            ButtonSegment(value: RepeatMode.everyNDays, label: Text(tr('Interval'))),
            ButtonSegment(value: RepeatMode.weekdays, label: Text(tr('Some days'))),
          ],
          selected: {d.repeat},
          onSelectionChanged: (s) {
            d.repeat = s.first;
            onChanged();
          },
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: switch (d.repeat) {
            RepeatMode.everyDay => const SizedBox(width: double.infinity),
            RepeatMode.everyNDays => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  Text(tr('Every'), style: TextStyle(color: AppColors.dark)),
                  IconButton(
                    onPressed:
                        d.everyNDays > 2
                            ? () {
                              d.everyNDays--;
                              onChanged();
                            }
                            : null,
                    icon: const Icon(Icons.remove_circle_outline),
                    color: AppColors.primary,
                  ),
                  Text(
                    '${d.everyNDays}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.bold,
                      color: AppColors.dark,
                    ),
                  ),
                  IconButton(
                    onPressed:
                        d.everyNDays < 30
                            ? () {
                              d.everyNDays++;
                              onChanged();
                            }
                            : null,
                    icon: const Icon(Icons.add_circle_outline),
                    color: AppColors.primary,
                  ),
                  Text(tr('days'), style: TextStyle(color: AppColors.dark)),
                ],
              ),
            ),
            RepeatMode.weekdays => Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var day = 1; day <= 7; day++)
                    FilterChip(
                      label: Text(weekdayNames[day - 1]),
                      selected: d.weekdays.contains(day),
                      showCheckmark: false,
                      onSelected: (on) {
                        on ? d.weekdays.add(day) : d.weekdays.remove(day);
                        onChanged();
                      },
                    ),
                ],
              ),
            ),
          },
        ),
        const SizedBox(height: 20),
        _label('Course'),
        Row(
          children: [
            Expanded(
              child: _DateBox(
                label: tr('Starts'),
                value: dayLabel(d.startDate),
                onTap: () => pickDate(end: false),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _DateBox(
                label: tr('Ends'),
                value: d.endDate == null ? tr('Ongoing') : dayLabel(d.endDate!),
                onTap: () => pickDate(end: true),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final days in _durations)
              ChoiceChip(
                label: Text(days == null ? tr('Ongoing') : trCount(days, '{n} day', '{n} days')),
                selected: days == selectedDuration,
                onSelected: (_) {
                  d.endDate = days == null ? null : d.startDate.add(Duration(days: days - 1));
                  onChanged();
                },
              ),
            if (!presetDuration)
              ChoiceChip(
                label: Text(trCount(selectedDuration ?? 0, '{n} day', '{n} days')),
                selected: true,
                onSelected: (_) {},
              ),
          ],
        ),
        const SizedBox(height: 8),
        Text(
          d.endDate == null
              ? tr('Reminders continue until you stop this medicine.')
              : tr('Reminders stop on their own after {date}.', {'date': formatDate(d.endDate!)}),
          style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
        ),
      ],
    );
  }

  Widget _label(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 9),
    child: Text(
      tr(text),
      style: const TextStyle(color: AppColors.dark, fontSize: 14, fontWeight: FontWeight.w600),
    ),
  );
}

class _DateBox extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback onTap;
  const _DateBox({required this.label, required this.value, required this.onTap});

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.event_outlined, color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textGrey)),
                const SizedBox(height: 2),
                Text(
                  value,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: AppColors.dark,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

/// A bottom sheet to create or edit a schedule. Returns the draft on Save.
Future<ScheduleDraft?> showScheduleSheet(
  BuildContext context, {
  required String title,
  ScheduleDraft? initial,
  String action = 'Save',
}) {
  final draft = initial ?? ScheduleDraft();
  String? error;
  return showModalBottomSheet<ScheduleDraft>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setSheet) => Padding(
                padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.of(ctx).viewInsets.bottom),
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.bold,
                          color: AppColors.dark,
                        ),
                      ),
                      const SizedBox(height: 18),
                      ScheduleEditor(draft: draft, onChanged: () => setSheet(() => error = null)),
                      if (error != null) ...[
                        const SizedBox(height: 10),
                        Text(error!, style: TextStyle(color: Colors.red.shade700)),
                      ],
                      const SizedBox(height: 22),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: () {
                            final problem = draft.validate();
                            if (problem != null) {
                              setSheet(() => error = problem);
                              return;
                            }
                            Navigator.pop(ctx, draft);
                          },
                          child: Text(tr(action)),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        ),
  );
}
