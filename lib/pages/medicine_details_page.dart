import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/dose_tile.dart';
import '../widgets/schedule_editor.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';
import 'dose_history_page.dart';
import 'dose_photos_page.dart';
import '../l10n/tr.dart';

/// Hero tag shared by a medicine's icon in lists and on this page.
String medicineHeroTag(String medicineId) => 'medicine-icon-$medicineId';

/// Where a slot is: its bottle and number.
class _SlotPlace {
  final Device device;
  final Slot slot;
  const _SlotPlace(this.device, this.slot);
  String get label => tr('{device} • Slot {slot}', {'device': device.name, 'slot': slot.slotNumber});
}

/// One medicine: its details, reminder schedules (edit, pause, delete, add),
/// adherence over the last 30 days and recent doses. Stopped medicines are
/// read-only. Pops `true` when the medicine was stopped.
class MedicineDetailsPage extends StatefulWidget {
  final Medicine medicine;
  const MedicineDetailsPage({super.key, required this.medicine});

  @override
  State<MedicineDetailsPage> createState() => _MedicineDetailsPageState();
}

class _MedicineDetailsPageState extends State<MedicineDetailsPage> {
  late Medicine medicine = widget.medicine;
  List<Schedule> schedules = [];
  Map<String, _SlotPlace> slotsById = {};
  _SlotPlace? currentSlot;
  MedicineAdherence? month;
  List<Dose> recent = [];
  bool loading = true;
  Object? error;
  final Set<String> busy = {};

  bool get archived => !medicine.isActive;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final api = session.api;
      final monthAgo = dateOnly(DateTime.now()).subtract(const Duration(days: 29));
      final twoWeeksAgo = dateOnly(DateTime.now()).subtract(const Duration(days: 13));
      final results = await Future.wait([
        api.medicine(medicine.id),
        api.schedules(medicineId: medicine.id),
        api.adherence(from: monthAgo),
        api.doses(from: twoWeeksAgo),
        _loadSlots(),
      ]);
      if (!mounted) return;
      final places = results[4] as Map<String, _SlotPlace>;
      setState(() {
        medicine = results[0] as Medicine;
        schedules =
            (results[1] as List<Schedule>)
              ..sort((a, b) => (b.isActive ? 1 : 0).compareTo(a.isActive ? 1 : 0));
        month =
            (results[2] as Adherence).byMedicine
                .where((m) => m.medicineId == medicine.id)
                .firstOrNull;
        recent =
            (results[3] as List<Dose>).where((d) => d.medicineId == medicine.id).toList()
              ..sort((a, b) => b.scheduledAt.compareTo(a.scheduledAt));
        slotsById = places;
        currentSlot = places.values.where((p) => p.slot.medicineId == medicine.id).firstOrNull;
        loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        error = e;
        loading = false;
      });
    }
  }

  /// Every slot of every bottle, by slot id. Bottles are optional: no
  /// bottle just means no slot names.
  Future<Map<String, _SlotPlace>> _loadSlots() async {
    final out = <String, _SlotPlace>{};
    for (final device in await session.api.devices()) {
      for (final slot in await session.api.slots(device.id)) {
        out[slot.id] = _SlotPlace(device, slot);
      }
    }
    return out;
  }

  Future<void> _run(String key, Future<void> Function() action, {String? done}) async {
    setState(() => busy.add(key));
    try {
      await action();
      if (mounted && done != null) showInfo(context, done);
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => busy.remove(key));
    }
  }

  // ------------------------------------------------------------ actions

  Future<void> editDetails() async {
    final result = await showModalBottomSheet<(String, int, String)>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _EditMedicineSheet(medicine: medicine),
    );
    if (result == null) return;
    final (name, pills, notes) = result;
    await _run(
      'details',
      () => session.api.updateMedicine(medicine.id, name: name, pillsPerDose: pills, notes: notes),
      done: tr('Saved.'),
    );
  }

  Future<void> editSchedule(Schedule s) async {
    final draft = await showScheduleSheet(
      context,
      title: tr('Edit reminders'),
      initial: ScheduleDraft.fromSchedule(s),
    );
    if (draft == null) return;
    await _run(
      s.id,
      () => session.api.updateSchedule(
        s.id,
        times: draft.timeStrings,
        daysOfWeek: draft.daysOfWeek,
        everyNDays: draft.everyN,
        startDate: draft.startDate,
        endDate: draft.endDate,
        clearEndDate: draft.endDate == null,
      ),
      done: tr('Reminders updated.'),
    );
  }

  Future<void> toggleSchedule(Schedule s, bool active) => _run(
    s.id,
    () => session.api.updateSchedule(s.id, isActive: active),
    done: active ? tr('Reminders back on.') : tr('Reminders paused.'),
  );

  Future<void> deleteSchedule(Schedule s) async {
    final ok = await confirmAction(
      context,
      title: tr('Delete these reminders?'),
      message: tr('Future doses of this schedule are removed. Doses already in your history stay.'),
      action: tr('Delete'),
      destructive: true,
      icon: Icons.delete_outline,
    );
    if (!ok) return;
    await _run(s.id, () => session.api.deleteSchedule(s.id), done: tr('Reminders deleted.'));
  }

  Future<void> addSchedule() async {
    final place = currentSlot;
    if (place == null) return;
    final draft = await showScheduleSheet(context, title: tr('New reminders'), action: tr('Add'));
    if (draft == null) return;
    await _run(
      'add',
      () => session.api.createSchedule(
        medicineId: medicine.id,
        slotId: place.slot.id,
        times: draft.timeStrings,
        daysOfWeek: draft.daysOfWeek,
        everyNDays: draft.everyN,
        startDate: draft.startDate,
        endDate: draft.endDate,
      ),
      done: tr('Reminders added.'),
    );
  }

  Future<void> stopMedicine() async {
    final ok = await confirmAction(
      context,
      title: tr('Stop {name}?', {'name': medicine.name}),
      message:
          tr('Reminders for this medicine stop and its bottle slot is emptied. '
          'Your dose history is kept under Stopped medicines.'),
      action: tr('Stop'),
      destructive: true,
      icon: Icons.pause_circle_outline,
    );
    if (!ok) return;
    try {
      await session.api.archiveMedicine(medicine.id);
      if (!mounted) return;
      showInfo(context, tr('{name} stopped.', {'name': medicine.name}));
      Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  void openHistory() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder:
            (_) => DoseHistoryPage(
              title: medicine.name,
              medicineId: medicine.id,
              loadDoses: (from, to) => session.api.doses(from: from, to: to),
              loadAdherence: (from, to) => session.api.adherence(from: from, to: to),
              doseTile: (d) => DoseTile(d, onSeePhoto: () => openPhotos(d)),
            ),
      ),
    );
  }

  void openPhotos(Dose d) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => DosePhotosPage(dose: d)));

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(tr('Medicine')),
        actions: [
          if (!archived)
            IconButton(
              tooltip: tr('Edit details'),
              onPressed: busy.contains('details') ? null : editDetails,
              icon: const Icon(Icons.edit_outlined),
            ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: load,
        color: AppColors.primary,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 6, 20, 30),
          children: [
            _header(),
            const SizedBox(height: 16),
            if (loading)
              const SizedBox(height: 300, child: SkeletonList(count: 3, padding: EdgeInsets.zero))
            else if (error != null)
              SizedBox(height: 320, child: ErrorRetry(error: error!, onRetry: load))
            else
              ..._body(),
          ],
        ),
      ),
    );
  }

  Widget _header() {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors:
              archived
                  ? const [Color(0xFF8A9BAD), Color(0xFF6B7C8F)]
                  : const [AppColors.primary, Color(0xFF087F91)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          Hero(
            tag: medicineHeroTag(medicine.id),
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Icon(Icons.medication_rounded, color: Colors.white, size: 34),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  medicine.name,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 21,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('{pills} per dose', {'pills': trCount(medicine.pillsPerDose, '{n} pill', '{n} pills')}),
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.92), fontSize: 13),
                ),
                if (medicine.notes != null && medicine.notes!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(
                    trNotes(medicine.notes!),
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12),
                  ),
                ],
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    archived
                        ? (medicine.archivedAt == null
                            ? tr('Stopped')
                            : tr('Stopped on {date}',
                                {'date': formatDate(medicine.archivedAt!.toLocal())}))
                        : currentSlot?.label ?? tr('Not in a bottle slot'),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _body() {
    final m = month;
    final active = schedules.where((s) => s.isActive).toList();
    final inactive = schedules.where((s) => !s.isActive).toList();
    return [
      FadeSlideIn(
        child: CardBox(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              ProgressRing(
                value: (m?.adherencePercent ?? 0) / 100,
                size: 70,
                stroke: 8,
                center: Text(
                  m?.adherencePercent == null ? '—' : '${m!.adherencePercent!.round()}%',
                  style: const TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Last 30 days'),
                      style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      m == null || m.total - m.pending == 0
                          ? tr('No finished doses yet.')
                          : tr('{taken} of {total} doses taken', {'taken': m.taken + m.late, 'total': m.total - m.pending}) +
                              (m.missed > 0 ? ' • ${tr('{n} missed', {'n': m.missed})}' : ''),
                      style: const TextStyle(fontSize: 13, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: 14),
      SectionHeader(
        'Reminders',
        actionLabel: !archived && currentSlot != null ? tr('Add') : null,
        onAction: addSchedule,
      ),
      const SizedBox(height: 6),
      if (schedules.isEmpty)
        EmptyState(
          icon: Icons.alarm_add_outlined,
          title: tr('No reminders'),
          message:
              archived
                  ? tr('This medicine is stopped.')
                  : currentSlot == null
                  ? tr('Put this medicine in a bottle slot (My Bottle) to get reminders.')
                  : tr('Add reminder times for this medicine.'),
          actionLabel: !archived && currentSlot != null ? tr('Add reminders') : null,
          onAction: addSchedule,
          compact: true,
        ),
      for (final (i, s) in [...active, ...inactive].indexed)
        FadeSlideIn(key: ValueKey('s-${s.id}'), index: i, child: _scheduleCard(s)),
      const SizedBox(height: 14),
      SectionHeader('Recent doses', actionLabel: tr('Full history'), onAction: openHistory),
      const SizedBox(height: 6),
      if (recent.isEmpty)
        EmptyState(
          icon: Icons.history_toggle_off,
          title: tr('No doses in the last 2 weeks'),
          compact: true,
        )
      else
        for (final (i, d) in recent.take(6).indexed)
          FadeSlideIn(
            key: ValueKey('r-${d.id}'),
            index: i,
            child: DoseTile(d, showDay: true, onSeePhoto: () => openPhotos(d)),
          ),
      if (!archived) ...[
        const SizedBox(height: 22),
        OutlinedButton.icon(
          onPressed: stopMedicine,
          style: OutlinedButton.styleFrom(
            foregroundColor: Colors.red.shade600,
            side: BorderSide(color: Colors.red.shade200),
          ),
          icon: const Icon(Icons.pause_circle_outline),
          label: Text(tr('Stop this medicine')),
        ),
      ],
    ];
  }

  Widget _scheduleCard(Schedule s) {
    final working = busy.contains(s.id);
    final ended = s.hasEnded;
    final state = !s.isActive ? tr('Paused') : (ended ? tr('Course ended') : tr('Active'));
    final stateColor = !s.isActive || ended ? AppColors.textGrey : const Color(0xFF239B68);
    final place = slotsById[s.slotId];
    return CardBox(
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.circle, size: 9, color: stateColor),
              const SizedBox(width: 6),
              // Shrinks too: on a narrow screen a long status ("Course ended",
              // or its Arabic) pushed the three-dot menu off the right edge.
              Flexible(
                child: Text(
                  state,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: stateColor),
                ),
              ),
              if (place != null) ...[
                const Text('  •  ', style: TextStyle(fontSize: 12, color: AppColors.textGrey)),
                Flexible(
                  child: Text(
                    place.label,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
                ),
              ],
              const Spacer(),
              if (working)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              else if (!archived) ...[
                Switch(value: s.isActive, onChanged: (v) => toggleSchedule(s, v)),
                PopupMenuButton<String>(
                  onSelected: (v) => v == 'edit' ? editSchedule(s) : deleteSchedule(s),
                  itemBuilder:
                      (_) => [
                        PopupMenuItem(value: 'edit', child: Text(tr('Edit'))),
                        PopupMenuItem(value: 'delete', child: Text(tr('Delete'))),
                      ],
                ),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final t in s.times)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: AppColors.lightBlue,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.alarm, size: 14, color: AppColors.primary),
                      const SizedBox(width: 4),
                      Text(
                        formatHhMm(t),
                        style: const TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.dark,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            '${repeatLabel(s)} • ${courseLabel(s)}',
            style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
          ),
          if (s.endDate != null && !ended && s.isActive) ...[
            const SizedBox(height: 8),
            _CourseProgress(schedule: s),
          ],
        ],
      ),
    );
  }
}

/// "Day 4 of 14" with a bar, for courses with an end date.
class _CourseProgress extends StatelessWidget {
  final Schedule schedule;
  const _CourseProgress({required this.schedule});

  @override
  Widget build(BuildContext context) {
    final start = schedule.startDate ?? dateOnly(DateTime.now());
    final total = schedule.endDate!.difference(start).inDays + 1;
    final today = dateOnly(DateTime.now());
    final day = (today.difference(start).inDays + 1).clamp(0, total);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            day == 0
                ? tr('Starts {day}', {'day': dayLabel(start)})
                : tr('Day {day} of {total}', {'day': day, 'total': total}),
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: AppColors.primary,
            ),
          ),
          const SizedBox(height: 5),
          SegmentBar(
            segments: [(day, AppColors.primary), (total - day, AppColors.border)],
            height: 6,
          ),
        ],
      ),
    );
  }
}

/// Name, pills per dose and notes. Pops (name, pills, notes).
class _EditMedicineSheet extends StatefulWidget {
  final Medicine medicine;
  const _EditMedicineSheet({required this.medicine});

  @override
  State<_EditMedicineSheet> createState() => _EditMedicineSheetState();
}

class _EditMedicineSheetState extends State<_EditMedicineSheet> {
  final formKey = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.medicine.name);
  late final notes = TextEditingController(text: widget.medicine.notes ?? '');
  late int pills = widget.medicine.pillsPerDose;

  @override
  void dispose() {
    name.dispose();
    notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: formKey,
        // Scrolls, or the keyboard pushes Save off the bottom and the edit
        // cannot be saved at all: worst at the larger text sizes, which are
        // exactly the ones a patient who needs them is using.
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Edit medicine'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: name,
              maxLength: 120,
              decoration: InputDecoration(
                labelText: tr('Name'),
                prefixIcon: Icon(Icons.medication_outlined, color: AppColors.primary),
              ),
              validator: (v) => v == null || v.trim().isEmpty ? tr('Please enter a name') : null,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: Text(
                    tr('Pills per dose'),
                    style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
                  ),
                ),
                IconButton(
                  onPressed: pills > 1 ? () => setState(() => pills--) : null,
                  icon: const Icon(Icons.remove_circle_outline),
                  color: AppColors.primary,
                ),
                Text(
                  '$pills',
                  style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
                IconButton(
                  onPressed: pills < 20 ? () => setState(() => pills++) : null,
                  icon: const Icon(Icons.add_circle_outline),
                  color: AppColors.primary,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: notes,
              maxLength: 500,
              maxLines: 3,
              minLines: 1,
              decoration: InputDecoration(
                labelText: tr('Notes (dosage, type, instructions)'),
                prefixIcon: Icon(Icons.notes, color: AppColors.primary),
              ),
            ),
            const SizedBox(height: 16),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: () {
                  if (!formKey.currentState!.validate()) return;
                  Navigator.pop(context, (name.text.trim(), pills, notes.text.trim()));
                },
                child: Text(tr('Save')),
              ),
            ),
          ],
          ),
        ),
      ),
    );
  }
}
