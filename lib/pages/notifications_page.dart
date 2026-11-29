import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';

/// The in-app alert feed (GET /notifications). Push notifications come in Term 2.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  List<AppNotification> items = [];
  Map<String, String> patientNames = {};
  bool loading = true;
  Object? error;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final list = await session.api.notifications();
      final names = <String, String>{};
      if (session.user?.isCaregiver ?? false) {
        for (final link in await session.api.myPatients()) {
          names[link.person.id] = link.person.fullName;
        }
      }
      if (!mounted) return;
      setState(() {
        items = list;
        patientNames = names;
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

  Future<void> markAll() async {
    try {
      await session.api.markAllRead();
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> open(AppNotification n) async {
    if (n.isRead) return;
    try {
      await session.api.markRead(n.id);
      await load();
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  (IconData, String) describe(AppNotification n) {
    final med = n.medicineName ?? 'a medicine';
    final at = n.scheduledAt == null ? '' : ' at ${formatTime(n.scheduledAt!)}';
    return switch (n.type) {
      'dose_missed' => (Icons.alarm_off, 'You missed $med$at.'),
      'caregiver_missed' => (
          Icons.person_off_outlined,
          '${patientNames[n.patientId] ?? 'Your patient'} missed $med$at.'
        ),
      'low_supply' => (
          Icons.inventory_2_outlined,
          '$med is running low${n.slotNumber != null ? ' in slot ${n.slotNumber}' : ''}. Refill soon.'
        ),
      'device_offline' => (Icons.wifi_off, 'Your MediCue bottle is offline.'),
      _ => (Icons.notifications_none, 'New notification.'),
    };
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: const Text('Notifications'),
        actions: [
          if (items.any((n) => !n.isRead))
            TextButton(onPressed: markAll, child: const Text('Mark all read')),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator(color: AppColors.primary))
          : error != null && items.isEmpty
              ? ErrorRetry(error: error!, onRetry: load)
              : RefreshIndicator(
                  onRefresh: load,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (items.isEmpty)
                        const CardBox(
                          padding: EdgeInsets.all(18),
                          child: Text('No notifications.', style: TextStyle(color: AppColors.dark)),
                        ),
                      ...items.map((n) {
                        final (icon, text) = describe(n);
                        return InkWell(
                          onTap: () => open(n),
                          child: CardBox(
                            child: Row(
                              children: [
                                IconTile(icon),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(text,
                                          style: TextStyle(
                                              color: AppColors.dark,
                                              fontWeight:
                                                  n.isRead ? FontWeight.normal : FontWeight.bold)),
                                      const SizedBox(height: 4),
                                      Text(formatDayTime(n.createdAt),
                                          style: const TextStyle(
                                              fontSize: 12, color: AppColors.textGrey)),
                                    ],
                                  ),
                                ),
                                if (!n.isRead)
                                  const Icon(Icons.circle, size: 9, color: AppColors.primary),
                              ],
                            ),
                          ),
                        );
                      }),
                    ],
                  ),
                ),
    );
  }
}
