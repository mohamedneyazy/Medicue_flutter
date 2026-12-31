import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import 'camera_test_page.dart';
import 'privacy_camera_page.dart';
import '../l10n/tr.dart';

/// "My Bottle": pair a MediCue bottle, see its slots, refill or unpair, and
/// switch its camera on or off.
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
  final Set<String> savingCamera = {};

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
    final serial = TextEditingController(text: tr('MC-'));
    final code = TextEditingController();
    final name = TextEditingController();
    final formKey = GlobalKey<FormState>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Pair your bottle')),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                tr('Enter the serial number and the 6-digit code you got with the bottle.'),
                style: TextStyle(fontSize: 13, color: AppColors.textGrey),
              ),
              TextFormField(
                controller: serial,
                decoration: InputDecoration(labelText: tr('Serial number')),
                validator: (v) => (v == null || v.trim().length < 2) ? tr('Enter the serial') : null,
              ),
              TextFormField(
                controller: code,
                keyboardType: TextInputType.number,
                maxLength: 6,
                decoration: InputDecoration(labelText: tr('Pairing code')),
                validator: (v) =>
                    RegExp(r'^[0-9]{6}$').hasMatch(v?.trim() ?? '') ? null : tr('Enter the 6 digits'),
              ),
              TextFormField(
                controller: name,
                decoration: InputDecoration(labelText: tr('Name (optional)'), hintText: tr("e.g. Dad's bottle")),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: Text(tr('Pair')),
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
      showInfo(context, tr('{name} paired.', {'name': device.name}));
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> refill(Device device, Slot slot) async {
    final value = await promptText(
      context,
      title: tr('Refill slot {slot}', {'slot': slot.slotNumber}),
      label: tr('Pills now in the slot'),
      initial: '${slot.pillsRemaining}',
      keyboardType: TextInputType.number,
      action: tr('Refill'),
      intro: const RefillGuide(compact: true),
      validator: (v) {
        final n = int.tryParse(v?.trim() ?? '');
        return (n == null || n < 0 || n > 1000) ? tr('Enter a number from 0 to 1000') : null;
      },
    );
    if (value == null) return;
    try {
      await session.api.refillSlot(device.id, slot.slotNumber, int.parse(value));
      await load();
      if (!mounted) return;
      final current = devices.where((d) => d.id == device.id).firstOrNull ?? device;
      await showSlotCounts(
        context,
        bottleName: current.name,
        slots: slots[device.id] ?? const [],
        cameraOn: cameraStateFor(session.user, current) == CameraState.on,
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> setCamera(Device device, bool enabled) async {
    setState(() => savingCamera.add(device.id));
    try {
      final updated = await session.api.setCameraEnabled(device.id, enabled);
      if (!mounted) return;
      setState(() {
        devices = [for (final d in devices) d.id == updated.id ? updated : d];
      });
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => savingCamera.remove(device.id));
    }
  }

  Future<void> openConsent() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const PrivacyCameraPage()));
    if (mounted) setState(() {}); // consent may have changed (session.user)
  }

  Widget buildCamera(Device device) {
    final state = cameraStateFor(session.user, device);
    final saving = savingCamera.contains(device.id);
    final (bg, fg) = switch (state) {
      CameraState.on => CameraColors.verified,
      CameraState.offForBottle => (const Color(0xFFF0F2F5), AppColors.textGrey),
      CameraState.noConsent => CameraColors.confirm,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                state == CameraState.on
                    ? Icons.photo_camera_outlined
                    : Icons.no_photography_outlined,
                color: fg,
                size: 20,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr('Camera'),
                        style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark)),
                    Text(
                      cameraStateLabel(state),
                      key: Key('camera-status-${device.id}'),
                      style: TextStyle(fontSize: 12, color: fg),
                    ),
                  ],
                ),
              ),
              if (saving)
                const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                      width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2)),
                )
              else
                Switch(
                  key: Key('camera-switch-${device.id}'),
                  value: device.cameraEnabled,
                  activeThumbColor: AppColors.primary,
                  onChanged: (v) => setCamera(device, v),
                ),
            ],
          ),
          if (state == CameraState.noConsent)
            Padding(
              padding: const EdgeInsets.only(left: 22),
              child: TextButton(
                onPressed: openConsent,
                child: Text(tr('Turn on photo consent')),
              ),
            ),
        ],
      ),
    );
  }

  Future<void> unpair(Device device) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Unpair {name}?', {'name': device.name})),
        content: Text(
          tr('Its slots are emptied and their reminders stop. Your dose history is kept.'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Unpair'))),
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
                      '${device.serialNumber} • ${device.isOnline ? tr('Online') : tr('Offline')}'
                      '${device.lastSeenAt != null ? ' • ${tr('seen {time}', {'time': formatDayTime(device.lastSeenAt!)})}' : ''}',
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
              Icon(Icons.circle, size: 10, color: device.isOnline ? Colors.green : Colors.grey),
              PopupMenuButton<String>(
                onSelected: (_) => unpair(device),
                itemBuilder: (_) => [PopupMenuItem(value: 'unpair', child: Text(tr('Unpair')))],
              ),
            ],
          ),
          const SizedBox(height: 12),
          buildCamera(device),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton.icon(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => CameraTestPage(device: device)),
              ),
              icon: const Icon(Icons.center_focus_strong_outlined, size: 18),
              label: Text(tr('Camera test')),
            ),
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
              title: Text(slot.medicineName ?? tr('Empty'),
                  style: TextStyle(
                      color: slot.isEmpty ? AppColors.textGrey : AppColors.dark,
                      fontWeight: FontWeight.w600)),
              subtitle: slot.isEmpty ? null : Text(trCount(slot.pillsRemaining, '{n} pill left', '{n} pills left')),
              trailing: slot.isEmpty
                  ? null
                  : TextButton(onPressed: () => refill(device, slot), child: Text(tr('Refill'))),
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
      appBar: AppBar(backgroundColor: AppColors.background, title: Text(tr('My Bottle'))),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: pair,
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_link),
        label: Text(tr('Pair bottle')),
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
                        CardBox(
                          padding: EdgeInsets.all(18),
                          child: Text(
                            tr('No bottle paired yet. Tap "Pair bottle" and enter the serial '
                            'number and the 6-digit code you got with the bottle.'),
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
