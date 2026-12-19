
import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/schedule_editor.dart';
import '../widgets/ui_helpers.dart';
import 'devices_page.dart';
import '../l10n/tr.dart';

/// Strength of one pill, picked from a list instead of typed.
const strengthAmounts = [
  '0.125', '0.25', '0.5', '1', '2', '2.5', '3', '4', '5', '6.25', '7.5', '8', '10', '12.5',
  '15', '16', '20', '25', '30', '32', '40', '50', '60', '62.5', '75', '80', '88', '100', '112',
  '120', '125', '137', '150', '160', '175', '200', '250', '300', '320', '400', '500', '600',
  '750', '850', '1000',
];
const strengthUnits = ['mg', 'mcg', 'g'];

/// The bottle holds pills on blister strips, so only these forms.
const pillTypes = ['Tablet', 'Capsule'];

/// "500 mg" -> ('500', 'mg'), "50/1000 mg" -> ('50/1000', 'mg'); null if it doesn't fit.
(String, String)? parseStrength(String? text) {
  final m = RegExp(r'^\s*([0-9.]+(?:\s*/\s*[0-9.]+)*)\s*(mg|mcg|µg|g)\b', caseSensitive: false)
      .firstMatch(text ?? '');
  if (m == null) return null;
  final unit = m.group(2)!.toLowerCase();
  return (m.group(1)!.replaceAll(' ', ''), unit == 'µg' ? 'mcg' : unit);
}

/// "2 pills × 500 mg = 1000 mg per dose". Combination strengths ("50/1000") aren't multiplied.
String doseTotalText(int pills, String amount, String unit) {
  final each = '$amount $unit';
  if (pills == 1) return tr('1 pill of {each} per dose', {'each': each});
  final value = double.tryParse(amount);
  if (value == null) return tr('{n} pills of {each} per dose', {'n': pills, 'each': each});
  final total = value * pills;
  final shown = total == total.roundToDouble() ? total.round().toString() : '${double.parse(total.toStringAsFixed(3))}';
  return tr('{n} pills × {each} = {total} per dose', {'n': pills, 'each': each, 'total': '$shown $unit'});
}

/// A free bottle slot the new medicine can go into.
class _SlotChoice {
  final Device device;
  final Slot slot;
  const _SlotChoice(this.device, this.slot);
  String get label => tr('{device} • Slot {slot}', {'device': device.name, 'slot': slot.slotNumber});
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
  final pillsInSlotController = TextEditingController(text: '30');
  final nameFocus = FocusNode();

  String medicineType = 'Tablet';

  /// Strength of one pill, e.g. '500' + 'mg'. Picked, never typed.
  String? strengthAmount;
  String strengthUnit = 'mg';

  /// Catalog strengths that aren't in [strengthAmounts], e.g. '50/1000'.
  final extraAmounts = <String>[];
  String instructions = 'After food';
  int pillsPerDose = 1;

  /// Set when the name was picked from the catalog suggestions.
  CatalogItem? catalogItem;

  /// false = "as needed": the medicine is saved without reminders.
  bool remind = true;

  /// Reminder times, repeat and course dates.
  final ScheduleDraft schedule = ScheduleDraft();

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

  Future<void> saveMedicine() async {
    if (!formKey.currentState!.validate()) {
      return;
    }

    final wantsReminders = remind;
    final problem = wantsReminders ? schedule.validate() : null;
    if (problem != null) {
      showError(context, ApiException(0, 'INVALID_SCHEDULE', problem));
      return;
    }
    if (wantsReminders && selectedSlot == null) {
      final saveAnyway = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('No bottle slot')),
          content: Text(hasBottle
              ? tr('All your bottle slots are in use, so this medicine will be saved without reminders.')
              : tr('Reminders come from your MediCue bottle. Pair it first, or save this medicine without reminders.')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Save without reminders'))),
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
        notes: ['$strengthAmount $strengthUnit', medicineType, instructions]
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
            times: schedule.timeStrings,
            daysOfWeek: schedule.daysOfWeek,
            everyNDays: schedule.everyN,
            startDate: schedule.startDate,
            endDate: schedule.endDate,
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
      hintText: tr(hint),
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
        tr(text),
        style: const TextStyle(
          color: AppColors.dark,
          fontSize: 14,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget dropdown<T>(T value, List<T> items, String hint, IconData icon, ValueChanged<T> onChanged,
      {String Function(T)? label, Key? key}) {
    return DropdownButtonFormField<T>(
      key: key,
      initialValue: value,
      isExpanded: true,
      decoration: fieldDecoration(hint, icon),
      items: items
          .map((item) => DropdownMenuItem(value: item, child: Text(label?.call(item) ?? tr('$item'))))
          .toList(),
      onChanged: (v) {
        if (v != null) setState(() => onChanged(v));
      },
    );
  }

  /// Strength of one pill: an amount and a unit, both picked from lists.
  Widget _strengthPicker() {
    final amounts = [...extraAmounts, ...strengthAmounts];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          flex: 3,
          child: DropdownButtonFormField<String>(
            key: ValueKey('strength-amount-$strengthAmount'),
            initialValue: strengthAmount,
            isExpanded: true,
            menuMaxHeight: 320,
            decoration: fieldDecoration('Choose', Icons.scale_outlined),
            items: [for (final a in amounts) DropdownMenuItem(value: a, child: Text(a))],
            validator: (v) => v == null ? tr('Choose the strength') : null,
            onChanged: (v) => setState(() => strengthAmount = v),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<String>(
            key: ValueKey('strength-unit-$strengthUnit'),
            initialValue: strengthUnit,
            isExpanded: true,
            decoration: fieldDecoration('Unit', Icons.straighten_outlined),
            items: [for (final u in strengthUnits) DropdownMenuItem(value: u, child: Text(u))],
            onChanged: (v) {
              if (v != null) setState(() => strengthUnit = v);
            },
          ),
        ),
      ],
    );
  }

  /// What the catalog says the medicine is for, its warnings, and that this is
  /// general information only.
  Widget _catalogInfo(CatalogItem item) {
    const small = TextStyle(fontSize: 12, color: AppColors.textGrey, height: 1.35);
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (item.uses != null) Text(tr('Used for: {uses}', {'uses': item.uses}), style: small),
          if (item.warnings != null) ...[
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(Icons.warning_amber_rounded, size: 16, color: Color(0xFFB26A00)),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    item.warnings!,
                    key: const Key('catalog-warnings'),
                    style: small.copyWith(color: AppColors.dark),
                  ),
                ),
              ],
            ),
          ],
          const SizedBox(height: 6),
          Text(tr(medicalDisclaimer), style: small),
        ],
      ),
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
          final parsed = parseStrength(item.strength);
          if (parsed != null) {
            final (amount, unit) = parsed;
            if (!strengthAmounts.contains(amount) && !extraAmounts.contains(amount)) {
              extraAmounts.add(amount);
            }
            strengthAmount = amount;
            strengthUnit = unit;
          }
          final form = item.form?.toLowerCase() ?? '';
          medicineType = form.contains('capsule') ? 'Capsule' : 'Tablet';
        }),
        fieldViewBuilder: (context, controller, focusNode, onSubmit) => TextFormField(
          controller: controller,
          focusNode: focusNode,
          decoration: fieldDecoration('e.g. Glucophage', Icons.medication_outlined),
          validator: (value) {
            if (value == null || value.trim().isEmpty) {
              return tr('Please enter the medicine name');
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
                    ? tr('All bottle slots are in use. Stop a medicine to free one.')
                    : tr('Pair your MediCue bottle to get reminders.'),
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
                child: Text(tr('Pair')),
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
            if (n == null || n < 0 || n > 1000) return tr('Enter a number from 0 to 1000');
            return null;
          },
        ),
        const SizedBox(height: 12),
        const RefillGuide(),
      ],
    );
  }

  /// Reminders on/off, and when on: times, repeat and course dates.
  Widget _remindCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
      ),
      // the switch paints its tap effect on the nearest Material
      child: Material(
        type: MaterialType.transparency,
        child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: remind,
            onChanged: (v) => setState(() => remind = v),
            title: Text(tr('Remind me'),
                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark)),
            subtitle: Text(
              remind ? schedule.summary : tr('As needed: no reminders'),
              style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: remind
                ? Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: ScheduleEditor(draft: schedule, onChanged: () => setState(() {})),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      )),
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
        title: Text(
          tr('Add Medicine'),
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
                FadeSlideIn(child: Text(
                  tr('Add a New Medicine'),
                  style: TextStyle(
                    fontSize: 23,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                )),

                const SizedBox(height: 8),

                Text(
                  tr('Enter your medication details, reminders and how long the course lasts.'),
                  style: TextStyle(
                    fontSize: 14,
                    color: AppColors.textGrey,
                  ),
                ),

                const SizedBox(height: 28),

                sectionLabel('Medicine Name'),

                buildNameField(),

                if (catalogItem != null && catalogItem!.label == nameController.text)
                  _catalogInfo(catalogItem!),

                const SizedBox(height: 20),

                sectionLabel('Strength of one pill'),

                _strengthPicker(),

                const SizedBox(height: 20),

                sectionLabel('Pills per Dose'),

                dropdown<int>(pillsPerDose, [1, 2, 3, 4], 'Pills per dose', Icons.tag,
                    (v) => pillsPerDose = v),

                if (strengthAmount != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    doseTotalText(pillsPerDose, strengthAmount!, strengthUnit),
                    key: const Key('dose-total'),
                    style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
                ],

                const SizedBox(height: 20),

                sectionLabel('Medicine Type'),

                dropdown<String>(
                  medicineType,
                  pillTypes,
                  'Select medicine type',
                  Icons.category_outlined,
                  (v) => medicineType = v,
                  key: ValueKey('type-$medicineType'),
                ),

                const SizedBox(height: 6),

                Text(
                  tr('The MediCue bottle holds tablets and capsules only.'),
                  style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                ),

                const SizedBox(height: 20),

                _remindCard(),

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
                  text: tr('Save Medicine'),
                  onPressed: saveMedicine,
                  loading: saving,
                ),

                const SizedBox(height: 12),

                Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      tr('Cancel'),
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
