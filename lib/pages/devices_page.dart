import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';

/// "My Bottle": pair a MediCue bottle, see its slots, refill or unpair.
class DevicesPage extends StatefulWidget {
  const DevicesPage({super.key});

  @override
  State<DevicesPage> createState() => _DevicesPageState();
}

class _DevicesPageState extends State<DevicesPage> {
  List<Device> devices = [];
  Map<String, List<Slot>> slots = {};
  bool loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() {
      loading = devices.isEmpty;
      error = null;
    });
    try {
      final list = await session.api.devices();
      final bySlot = <String, List<Slot>>{};
      for (final d in list) {
        bySlot[d.id] = await session.api.slots(d.id);
      }
      if (!mounted) return;
      setState(() {
        devices = list;
        slots = bySlot;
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

  Future<void> pair() async {
    final serial = TextEditingController(text: 'MC-');
    final code = TextEditingController();
    final name = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Pair your bottle'),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'Enter the serial number and the 6-digit code shown on the bottle.',
                style: TextStyle(fontSize: 13, color: AppColors.textGrey),
              ),
              TextFormField(
                controller: serial,
                decoration: const InputDecoration(labelText: 'Serial number'),
                validator: (v) => (v == null || v.trim().length < 2) ? 'Enter the serial' : null,
              ),
              TextFormField(
                controller: code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: const InputDecoration(labelText: 'Pairing code'),
                validator: (v) =>
                    RegExp(r'^[0-9]{6}$').hasMatch(v?.trim() ?? '') ? null : 'Enter the 6 digits',
              ),
              TextFormField(
                controller: name,
                decoration: const InputDecoration(labelText: 'Name (optional)', hintText: "e.g. Dad's bottle"),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Pair'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      final device = await session.api.pairDevice(
        serial.text.trim().toUpperCase(),
        code.text.trim(),
        name: name.text.trim(),
      );
      if (!mounted) return;
      showInfo(context, '${device.name} paired.');
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> refill(Device device, Slot slot) async {
    final value = await promptText(
      context,
      title: 'Refill slot ${slot.slotNumber}',
      label: 'Pills now in the slot',
      initial: '${slot.pillsRemaining}',
      keyboardType: TextInputType.number,
      action: 'Refill',
      validator: (v) {
        final n = int.tryParse(v?.trim() ?? '');
        return (n == null || n < 0 || n > 1000) ? 'Enter a number from 0 to 1000' : null;
      },
    );
    if (value == null) return;
    try {
      await session.api.refillSlot(device.id, slot.slotNumber, int.parse(value));
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> unpair(Device device) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Unpair ${device.name}?'),
        content: const Text(
          'Its slots are emptied and their reminders stop. Your dose history is kept.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Unpair')),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await session.api.unpairDevice(device.id);
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Widget buildDevice(Device device) {
    final deviceSlots = slots[device.id] ?? const <Slot>[];
    return CardBox(
      padding: const EdgeInsets.all(16),
      margin: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(Icons.medication_liquid_outlined),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(device.name,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark)),
                    const SizedBox(height: 3),
                    Text(
                      '${device.serialNumber} • ${device.isOnline ? 'Online' : 'Offline'}'
                      '${device.lastSeenAt != null ? ' • seen ${formatDayTime(device.lastSeenAt!)}' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
              Icon(Icons.circle, size: 10, color: device.isOnline ? Colors.green : Colors.grey),
              PopupMenuButton<String>(
                onSelected: (_) => unpair(device),
                itemBuilder: (_) => const [PopupMenuItem(value: 'unpair', child: Text('Unpair'))],
              ),
            ],
          ),
          const Divider(height: 24),
          ...deviceSlots.map(
            (slot) => ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              leading: CircleAvatar(
                radius: 15,
                backgroundColor: AppColors.lightBlue,
                child: Text('${slot.slotNumber}',
                    style: const TextStyle(color: AppColors.primary, fontWeight: FontWeight.bold)),
              ),
              title: Text(slot.medicineName ?? 'Empty',
                  style: TextStyle(
                      color: slot.isEmpty ? AppColors.textGrey : AppColors.dark,
                      fontWeight: FontWeight.w600)),
              subtitle: slot.isEmpty ? null : Text('${slot.pillsRemaining} pills left'),
              trailing: slot.isEmpty
                  ? null
                  : TextButton(onPressed: () => refill(device, slot), child: const Text('Refill')),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: const Text('My Bottle')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: pair,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_link),
        label: const Text('Pair bottle'),
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : error != null && devices.isEmpty
              ? ErrorRetry(error: error!, onRetry: load)
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(20, 10, 20, 90),
                    children: [
                      if (devices.isEmpty)
                        const CardBox(
                          padding: EdgeInsets.all(18),
                          child: Text(
                            'No bottle paired yet. Tap "Pair bottle" and enter the serial '
                            'number and code shown on your MediCue bottle.',
                            style: TextStyle(color: AppColors.dark),
                          ),
                        ),
                      ...devices.map(buildDevice),
                    ],
                  ),
                ),
    );
  }
}
