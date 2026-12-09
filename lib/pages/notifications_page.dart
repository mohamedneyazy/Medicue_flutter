import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';

/// Icon and colours per notification type; the camera types stand out.
(IconData, Color, Color) notificationStyle(String type) => switch (type) {
      NotificationType.doseMissed => (Icons.alarm_off, AppColors.primary, AppColors.lightBlue),
      NotificationType.caregiverMissed => (Icons.person_off_outlined, AppColors.primary, AppColors.lightBlue),
      NotificationType.lowSupply => (Icons.inventory_2_outlined, AppColors.primary, AppColors.lightBlue),
      NotificationType.deviceOffline => (Icons.wifi_off, AppColors.primary, AppColors.lightBlue),
      NotificationType.doseDue => (Icons.alarm, AppColors.primary, AppColors.lightBlue),
      NotificationType.doseUnconfirmed => (
          Icons.help_outline,
          CameraColors.confirm.$2,
          CameraColors.confirm.$1
        ),
      NotificationType.wrongSlot => (
          Icons.swap_horiz_rounded,
          CameraColors.warning.$2,
          CameraColors.warning.$1
        ),
      NotificationType.stripUnreadable => (
          Icons.flip_outlined,
          CameraColors.bottle.$2,
          CameraColors.bottle.$1
        ),
      NotificationType.possibleDoubleDose => (
          Icons.warning_amber_rounded,
          CameraColors.danger.$2,
          CameraColors.danger.$1
        ),
      _ => (Icons.notifications_none, AppColors.primary, AppColors.lightBlue),
    };

/// The text to show: the server's `message`, with "Your patient" replaced by
/// the patient's name on caregiver copies. Falls back to local text for
/// servers that don't send `message`.
String notificationText(AppNotification n, {String? patientName}) {
  final message = n.message;
  if (message != null && message.isNotEmpty) {
    if (patientName != null && n.patientId != null) {
      return message.replaceFirst('Your patient', patientName);
    }
    return message;
  }
  final med = n.medicineName ?? 'a medicine';
  final at = n.scheduledAt == null ? '' : ' at ${formatTime(n.scheduledAt!)}';
  final inSlot = n.slotNumber != null ? ' in slot ${n.slotNumber}' : '';
  return switch (n.type) {
    NotificationType.doseMissed => 'You missed $med$at.',
    NotificationType.caregiverMissed => '${patientName ?? 'Your patient'} missed $med$at.',
    NotificationType.lowSupply => '$med is running low$inSlot. Refill soon.',
    NotificationType.deviceOffline => 'Your MediCue bottle is offline.',
    NotificationType.doseDue => "It's time to take $med$inSlot.",
    NotificationType.doseUnconfirmed => 'Did you take your ${n.medicineName ?? 'medicine'}? Tap to confirm.',
    NotificationType.wrongSlot => 'You took $med, but it isn\'t due now. Check which medicine is due.',
    NotificationType.stripUnreadable => 'Turn the $med strip$inSlot bubbles up, then close the drawer.',
    NotificationType.possibleDoubleDose => n.patientId != null
        ? '${patientName ?? 'Your patient'} may have taken a double dose of $med.'
        : 'More $med than one dose left the bottle. If you took extra, call your doctor or pharmacist.',
    _ => 'New notification.',
  };
}

/// The in-app alert feed (GET /notifications). The same alerts also arrive as
/// phone pushes (services/push_notifications.dart); a tapped push opens this page.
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

  bool get isCaregiver => session.user?.isCaregiver ?? false;

  @override
  void initState() {
    super.initState();
    load();
    session.push?.received.addListener(load); // a push arrived: refresh
  }

  @override
  void dispose() {
    session.push?.received.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    setState(() => error = null);
    try {
      final list = await session.api.notifications();
      final names = <String, String>{};
      if (isCaregiver) {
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

  Future<void> sendTestPush() async {
    try {
      final result = await session.api.sendTestPush();
      if (!mounted) return;
      showInfo(
        context,
        result.phones == 0
            ? 'This phone is not set up for notifications. Allow notifications for MediCue, '
                'then log out and back in.'
            : result.sent > 0
                ? 'Test notification sent to ${result.sent} '
                    '${result.sent == 1 ? 'phone' : 'phones'}.'
                : 'The test notification could not be delivered. Try again later.',
      );
    } catch (e) {
      if (mounted) showError(context, e);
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

  Future<void> markRead(AppNotification n) async {
    if (n.isRead) return;
    try {
      await session.api.markRead(n.id);
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> open(AppNotification n) async {
    switch (n.type) {
      case NotificationType.doseUnconfirmed when !isCaregiver:
        final doseId = n.doseId;
        if (doseId == null) {
          // No dose to answer for here: the dashboard shows the prompt.
          await markRead(n);
          if (mounted) Navigator.pop(context);
          return;
        }
        final taken = await askDidYouTake(context, n.medicineName);
        if (taken == null || !mounted) return;
        // Answering also marks this notification read on the server.
        await sendDoseConfirmation(context, doseId, taken: taken);
      case NotificationType.stripUnreadable:
        await markRead(n);
        if (mounted) await showStripGuidance(n);
      default:
        await markRead(n);
    }
    if (mounted) await load();
  }

  Future<void> showStripGuidance(AppNotification n) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.flip_outlined, color: CameraColors.bottle.$2, size: 36),
          title: const Text("The camera couldn't count a strip"),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (n.medicineName != null) n.medicineName!,
                  if (n.slotNumber != null) 'slot ${n.slotNumber}',
                ].join(' • '),
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
              ),
              const SizedBox(height: 8),
              const Text(
                'Turn the strip bubbles up, then close the drawer.',
                style: TextStyle(fontSize: 15, color: AppColors.dark),
              ),
              const SizedBox(height: 12),
              const RefillGuide(compact: true),
            ],
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK')),
          ],
        ),
      );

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
          if (session.push?.isAvailable ?? false)
            PopupMenuButton<void>(
              tooltip: 'More',
              itemBuilder: (_) => [
                PopupMenuItem(onTap: sendTestPush, child: const Text('Send test notification')),
              ],
            ),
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
                        final (icon, color, background) = notificationStyle(n.type);
                        final text = notificationText(n, patientName: patientNames[n.patientId]);
                        final actionHint = switch (n.type) {
                          NotificationType.doseUnconfirmed when !isCaregiver => 'Tap to answer',
                          NotificationType.stripUnreadable => 'Tap for help',
                          _ => null,
                        };
                        return InkWell(
                          onTap: () => open(n),
                          child: CardBox(
                            child: Row(
                              children: [
                                IconTile(icon, color: color, background: background),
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
                                      Text(
                                        [
                                          formatDayTime(n.createdAt),
                                          if (actionHint != null) actionHint,
                                        ].join(' • '),
                                        style: const TextStyle(
                                            fontSize: 12, color: AppColors.textGrey),
                                      ),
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
