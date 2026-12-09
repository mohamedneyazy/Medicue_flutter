
import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import 'devices_page.dart';

/// A free bottle slot the new medicine can go into.
class _SlotChoice {
  final Device device;
  final Slot slot;
  const _SlotChoice(this.device, this.slot);
  String get label => '${device.name} • Slot ${slot.slotNumber}';
}

/// Adds a medicine in three backend calls:
///   1. POST /medicines                         (the medicine)
///   2. PUT  /devices/{id}/slots/{n}            (put it in a bottle slot)
///   3. POST /schedules                         (reminder times)
/// The bottle reminds and records doses, so steps 2-3 need a paired bottle.
/// Pops `true` when something was saved.
class AddMedicinePage extends StatefulWidget {
  const AddMedicinePage({super.key});

  @override
  State<AddMedicinePage> createState() => _AddMedicinePageState();
}

class _AddMedicinePageState extends State<AddMedicinePage> {
  final formKey = GlobalKey<FormState>();
  final nameController = TextEditingController();
  final dosageController = TextEditingController();
  final pillsInSlotController = TextEditingController(text: '30');
  final nameFocus = FocusNode();

  String medicineType = 'Tablet';
  String frequency = 'Once daily';
  String instructions = 'After food';
  int pillsPerDose = 1;

  /// Set when the name was picked from the catalog suggestions.
  CatalogItem? catalogItem;

  TimeOfDay reminderTime = const TimeOfDay(hour: 8, minute: 0);

  List<_SlotChoice> freeSlots = [];
  _SlotChoice? selectedSlot;
  bool hasBottle = false;
  bool loadingSlots = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    loadSlots();
  }

  @override
  void dispose() {
    nameController.dispose();
    dosageController.dispose();
    pillsInSlotController.dispose();
    nameFocus.dispose();
    super.dispose();
  }

  Future<void> loadSlots() async {
    setState(() => loadingSlots = true);
    try {
      final devices = await session.api.devices();
      final choices = <_SlotChoice>[];
      for (final device in devices) {
        for (final slot in await session.api.slots(device.id)) {
          if (slot.isEmpty) choices.add(_SlotChoice(device, slot));
        }
      }
      if (!mounted) return;
      setState(() {
        hasBottle = devices.isNotEmpty;
        freeSlots = choices;
        selectedSlot = choices.firstOrNull;
        loadingSlots = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => loadingSlots = false);
      showError(context, e);
    }
  }

  String get formattedTime {
    final hour = reminderTime.hourOfPeriod == 0
        ? 12
        : reminderTime.hourOfPeriod;

    final minute = reminderTime.minute.toString().padLeft(2, '0');
    final period = reminderTime.period == DayPeriod.am ? 'AM' : 'PM';

    return '$hour:$minute $period';
  }

  /// Reminder times ("HH:MM", 24 h) for the chosen frequency, spread evenly
  /// through the day from the first reminder.
  List<String> get scheduleTimes {
    final perDay = switch (frequency) {
      'Twice daily' => 2,
      'Three times daily' => 3,
      _ => 1,
    };
    final first = reminderTime.hour * 60 + reminderTime.minute;
    final times = <String>{};
    for (var i = 0; i < perDay; i++) {
      final m = (first + i * (24 * 60 ~/ perDay)) % (24 * 60);
      times.add('${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}');
    }
    return times.toList()..sort();
  }

  /// 1 = Monday ... 7 = Sunday, like the backend (and Dart's DateTime.weekday).
  List<int> get scheduleDays =>
      frequency == 'Every week' ? [DateTime.now().weekday] : const [1, 2, 3, 4, 5, 6, 7];

  Future<void> selectTime() async {
    final selectedTime = await showTimePicker(
      context: context,
      initialTime: reminderTime,
    );

    if (selectedTime != null) {
      setState(() {
        reminderTime = selectedTime;
      });
    }
  }

  Future<void> saveMedicine() async {
    if (!formKey.currentState!.validate()) {
      return;
    }

    final wantsReminders = frequency != 'As needed';
    if (wantsReminders && selectedSlot == null) {
      final saveAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('No bottle slot'),
          content: Text(hasBottle
              ? 'All your bottle slots are in use, so this medicine will be saved without reminders.'
              : 'Reminders come from your MediCue bottle. Pair it first, or save this medicine without reminders.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true), child: const Text('Save without reminders')),
          ],
        ),
      );
      if (saveAnyway != true) return;
    }

    setState(() => saving = true);
    final api = session.api;
    Medicine? medicine;
    try {
      final name = nameController.text.trim();
      medicine = await api.createMedicine(
        name: name,
        catalogId: catalogItem != null && catalogItem!.label == name ? catalogItem!.id : null,
        pillsPerDose: pillsPerDose,
        notes: [dosageController.text.trim(), medicineType, instructions]
            .where((s) => s.isNotEmpty)
            .join(' • '),
      );

      final choice = selectedSlot;
      if (choice != null) {
        final slot = await api.assignSlot(
          choice.device.id,
          choice.slot.slotNumber,
          medicine.id,
          pills: int.tryParse(pillsInSlotController.text.trim()),
        );
        if (wantsReminders) {
          await api.createSchedule(
            medicineId: medicine.id,
            slotId: slot.id,
            times: scheduleTimes,
            daysOfWeek: scheduleDays,
          );
        }
        await showBottleCounts(choice.device);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      // Don't leave a half-saved medicine behind: archiving also empties its slot.
      if (medicine != null) {
        unawaited(api.archiveMedicine(medicine.id).catchError((_) {}));
      }
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  /// After saving: what each slot of the bottle holds now. Never fails the save.
  Future<void> showBottleCounts(Device device) async {
    try {
      final slots = await session.api.slots(device.id);
      if (!mounted) return;
      await showSlotCounts(
        context,
        bottleName: device.name,
        slots: slots,
        cameraOn: cameraStateFor(session.user, device) == CameraState.on,
      );
    } catch (_) {
      // The medicine is saved; the summary is only a convenience.
    }
  }

  InputDecoration fieldDecoration(String hint, IconData icon) {
    return InputDecoration(
      hintText: hint,
      hintStyle: const TextStyle(
        color: AppColors.textGrey,
        fontSize: 14,
      ),
      prefixIcon: Icon(
        icon,
        color: AppColors.primary,
      ),
      filled: true,
      fillColor: Colors.white,
      contentPadding: const EdgeInsets.symmetric(
        horizontal: 15,
        vertical: 16,
      ),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(color: AppColors.border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: const BorderSide(
          color: AppColors.primary,
          width: 1.5,
        ),
      ),
    );
  }

  Widget sectionLabel(String text) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Text(
        text,
        style: const TextStyle(
          color: AppColors.dark,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget dropdown<T>(T value, List<T> items, String hint, IconData icon, ValueChanged<T> onChanged,
      {String Function(T)? label}) {
    return DropdownButtonFormField<T>(
      initialValue: value,
      isExpanded: true,
      decoration: fieldDecoration(hint, icon),
      items: items
          .map((item) => DropdownMenuItem(value: item, child: Text(label?.call(item) ?? '$item')))
          .toList(),
      onChanged: (v) {
        if (v != null) setState(() => onChanged(v));
      },
    );
  }

  /// Medicine name with typo-tolerant suggestions from GET /catalog.
  Widget buildNameField() {
    return LayoutBuilder(
      builder: (context, constraints) => RawAutocomplete<CatalogItem>(
        textEditingController: nameController,
        focusNode: nameFocus,
        displayStringForOption: (item) => item.label,
        optionsBuilder: (value) async {
          if (value.text.trim().length < 2) return const [];
          try {
            return await session.api.searchCatalog(value.text);
          } on ApiException {
            return const [];
          }
        },
        onSelected: (item) => setState(() {
          catalogItem = item;
          if (item.strength != null && dosageController.text.isEmpty) {
            dosageController.text = item.strength!;
          }
          final form = item.form?.toLowerCase() ?? '';
          for (final type in ['Tablet', 'Capsule', 'Syrup', 'Drops', 'Injection']) {
            if (form.contains(type.toLowerCase())) medicineType = type;
          }
        }),
        fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextFormField(
          controller: controller,
          focusNode: focusNode,
          decoration: fieldDecoration('e.g. Glucophage', Icons.medication_outlined),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return 'Please enter the medicine name';
            }
            return null;
          },
        ),
        optionsViewBuilder: (context, onSelected, options) => Align(
          alignment: Alignment.topLeft,
          child: Material(
            elevation: 4,
            borderRadius: BorderRadius.circular(12),
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: 260, maxWidth: constraints.maxWidth),
              child: ListView(
                padding: EdgeInsets.zero,
                shrinkWrap: true,
                children: options
                    .map((item) => ListTile(
                          title: Text(item.label),
                          subtitle: Text(
                            [item.genericName, item.form].whereType<String>().join(' • '),
                          ),
                          onTap: () => onSelected(item),
                        ))
                    .toList(),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget buildSlotSection() {
    if (loadingSlots) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 10),
        child: LinearProgressIndicator(color: AppColors.primary),
      );
    }
    if (freeSlots.isEmpty) {
      return CardBox(
        child: Row(
          children: [
            const Icon(Icons.info_outline, color: AppColors.textGrey),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                hasBottle
                    ? 'All bottle slots are in use. Stop a medicine to free one.'
                    : 'Pair your MediCue bottle to get reminders.',
                style: const TextStyle(color: AppColors.dark, fontSize: 13),
              ),
            ),
            if (!hasBottle)
              TextButton(
                onPressed: () async {
                  await Navigator.push(
                      context, MaterialPageRoute(builder: (_) => const DevicesPage()));
                  loadSlots();
                },
                child: const Text('Pair'),
              ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        dropdown<_SlotChoice>(
          selectedSlot!,
          freeSlots,
          'Select a slot',
          Icons.medication_liquid_outlined,
          (v) => selectedSlot = v,
          label: (c) => c.label,
        ),
        const SizedBox(height: 20),
        sectionLabel('Pills put in the slot'),
        TextFormField(
          controller: pillsInSlotController,
          keyboardType: TextInputType.number,
          decoration: fieldDecoration('e.g. 30', Icons.inventory_2_outlined),
          validator: (value) {
            final n = int.tryParse(value?.trim() ?? '');
            if (n == null || n < 0 || n > 1000) return 'Enter a number from 0 to 1000';
            return null;
          },
        ),
        const SizedBox(height: 12),
        const RefillGuide(),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: IconButton(
          onPressed: () => Navigator.pop(context),
          icon: const Icon(
            Icons.arrow_back_ios_new,
            color: AppColors.dark,
          ),
        ),
        title: const Text(
          'Add Medicine',
          style: TextStyle(
            color: AppColors.dark,
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
        ),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Form(
          key: formKey,
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Add a New Medicine',
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),

                const SizedBox(height: 8),

                const Text(
                  'Enter your medication details and set a reminder.',
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textGrey,
                  ),
                ),

                const SizedBox(height: 28),

                sectionLabel('Medicine Name'),

                buildNameField(),

                if (catalogItem?.uses != null && catalogItem!.label == nameController.text) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Used for: ${catalogItem!.uses}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
                ],

                const SizedBox(height: 20),

                sectionLabel('Dosage'),

                TextFormField(
                  controller: dosageController,
                  decoration: fieldDecoration(
                    'e.g. 500 mg',
                    Icons.scale_outlined,
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) {
                      return 'Please enter the dosage';
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 20),

                sectionLabel('Pills per Dose'),

                dropdown<int>(pillsPerDose, [1, 2, 3, 4], 'Pills per dose', Icons.tag,
                    (v) => pillsPerDose = v),

                const SizedBox(height: 20),

                sectionLabel('Medicine Type'),

                dropdown<String>(
                  medicineType,
                  ['Tablet', 'Capsule', 'Syrup', 'Drops', 'Injection', 'Other'],
                  'Select medicine type',
                  Icons.category_outlined,
                  (v) => medicineType = v,
                ),

                const SizedBox(height: 20),

                sectionLabel('Frequency'),

                dropdown<String>(
                  frequency,
                  ['Once daily', 'Twice daily', 'Three times daily', 'Every week', 'As needed'],
                  'Select frequency',
                  Icons.repeat,
                  (v) => frequency = v,
                ),

                if (frequency != 'As needed') ...[
                  const SizedBox(height: 20),

                  sectionLabel('First Reminder Time'),

                  InkWell(
                    onTap: selectTime,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 15,
                        vertical: 17,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Row(
                        children: [
                          const Icon(
                            Icons.access_time,
                            color: AppColors.primary,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            formattedTime,
                            style: const TextStyle(
                              fontSize: 15,
                              color: AppColors.dark,
                            ),
                          ),
                          const Spacer(),
                          const Icon(
                            Icons.keyboard_arrow_down,
                            color: AppColors.textGrey,
                          ),
                        ],
                      ),
                    ),
                  ),

                  const SizedBox(height: 6),

                  Text(
                    'Reminders at ${scheduleTimes.join(', ')}',
                    style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
                ],

                const SizedBox(height: 20),

                sectionLabel('Instructions'),

                dropdown<String>(
                  instructions,
                  ['Before food', 'After food', 'With food', 'No specific instructions'],
                  'Select instructions',
                  Icons.restaurant_outlined,
                  (v) => instructions = v,
                ),

                const SizedBox(height: 20),

                sectionLabel('Bottle Slot'),

                buildSlotSection(),

                const SizedBox(height: 35),

                PrimaryButton(
                  text: 'Save Medicine',
                  onPressed: saveMedicine,
                  loading: saving,
                ),

                const SizedBox(height: 12),

                Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text(
                      'Cancel',
                      style: TextStyle(
                        color: AppColors.textGrey,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
