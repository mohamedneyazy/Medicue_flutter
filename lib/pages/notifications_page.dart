import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_prefs.dart';
import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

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
      NotificationType.caregiverInvite => (Icons.person_add_alt_1_outlined, AppColors.primary, AppColors.lightBlue),
      NotificationType.caregiverAccepted => (Icons.how_to_reg_outlined, AppColors.primary, AppColors.lightBlue),
      _ => (Icons.notifications_none, AppColors.primary, AppColors.lightBlue),
    };

/// What a patient should do after a missed dose, in general terms.
const missedDoseAdvice =
    "Don't take a double dose to make up for it. Check the leaflet or ask your pharmacist what to do.";

/// The text to show. In English: the server's `message`, with "Your patient"
/// replaced by the patient's name on caregiver copies. In Arabic, and for
/// servers that don't send `message`, the app writes the text itself.
String notificationText(AppNotification n, {String? patientName}) {
  final message = n.message;
  if (!appPrefs.isArabic && message != null && message.isNotEmpty) {
    if (patientName != null && n.patientId != null) {
      return message.replaceFirst('Your patient', patientName);
    }
    // Older servers send only "You missed X."; add what to do next.
    if (n.type == NotificationType.doseMissed && !message.contains('double dose')) {
      return '$message $missedDoseAdvice';
    }
    return message;
  }
  final med = n.medicineName ?? tr('a medicine');
  final ownMed = n.medicineName ?? tr('your medicine');
  final patient = patientName ?? tr('Your patient');
  final slot = n.slotNumber;
  final time = n.scheduledAt == null ? null : formatTime(n.scheduledAt!);
  return switch (n.type) {
    NotificationType.doseMissed =>
      '${time == null ? tr('You missed {medicine}.', {'medicine': med}) : tr('You missed {medicine} at {time}.', {'medicine': med, 'time': time})} ${tr(missedDoseAdvice)}',
    NotificationType.caregiverMissed => time == null
        ? tr('{patient} missed {medicine}.', {'patient': patient, 'medicine': med})
        : tr('{patient} missed {medicine} at {time}.',
            {'patient': patient, 'medicine': med, 'time': time}),
    NotificationType.lowSupply when n.supplyReason == SupplyReason.stripEmpty => slot == null
        ? tr('A slot looks empty. Please check it and add a new strip of {medicine}.',
            {'medicine': ownMed})
        : tr('Slot {slot} looks empty. Please check it and add a new strip of {medicine}.',
            {'medicine': ownMed, 'slot': slot}),
    NotificationType.lowSupply when n.supplyReason == SupplyReason.stripLastPill => slot == null
        ? tr('A slot looks like it has only one pill left. Please check it and add a new strip of {medicine} soon.',
            {'medicine': ownMed})
        : tr('Slot {slot} looks like it has only one pill left. Please check it and add a new strip of {medicine} soon.',
            {'medicine': ownMed, 'slot': slot}),
    NotificationType.lowSupply => slot == null
        ? tr('{medicine} is running low. Refill soon.', {'medicine': med})
        : tr('{medicine} is running low in slot {slot}. Refill soon.',
            {'medicine': med, 'slot': slot}),
    NotificationType.deviceOffline => tr('Your MediCue bottle is offline. Check its power and Wi-Fi.'),
    NotificationType.doseDue => slot == null
        ? tr("It's time to take {medicine}.", {'medicine': med})
        : tr("It's time to take {medicine} in slot {slot}.", {'medicine': med, 'slot': slot}),
    NotificationType.doseUnconfirmed => tr('Did you take your {medicine}? Tap to confirm.',
        {'medicine': n.medicineName ?? tr('medicine')}),
    NotificationType.wrongSlot => n.dueMedicineName != null && n.dueSlotNumber != null
        ? tr('You took {medicine}, but {due} in slot {dueSlot} is due.',
            {'medicine': med, 'due': n.dueMedicineName, 'dueSlot': n.dueSlotNumber})
        : tr("You took {medicine}, but it isn't due now. Check which medicine is due.",
            {'medicine': med}),
    NotificationType.stripUnreadable => slot == null
        ? tr('Turn the {medicine} strip bubbles up, then close the drawer.', {'medicine': med})
        : tr('Turn the {medicine} strip in slot {slot} bubbles up, then close the drawer.',
            {'medicine': med, 'slot': slot}),
    NotificationType.possibleDoubleDose => n.patientId != null
        ? tr('{patient} may have taken a double dose of {medicine}.',
            {'patient': patient, 'medicine': med})
        : tr('More {medicine} than one dose left the bottle. If you took extra, call your doctor or pharmacist.',
            {'medicine': med}),
    NotificationType.caregiverInvite => tr('{name} asked you to be their caregiver. Accept or decline.',
        {'name': n.personName ?? tr('A patient')}),
    NotificationType.caregiverAccepted => tr('{name} accepted your invite and can now see your doses.',
        {'name': n.personName ?? tr('Your caregiver')}),
    _ => message ?? tr('New notification.'),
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
  bool unreadOnly = false;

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
      case NotificationType.wrongSlot:
        await markRead(n);
        if (mounted) await showWrongSlot(n);
      case NotificationType.possibleDoubleDose:
        await markRead(n);
        if (mounted) await showDoubleDose(n);
      case NotificationType.caregiverInvite:
        await markRead(n);
        if (mounted) await answerInvite(n);
      default:
        await markRead(n);
    }
    if (mounted) await load();
  }

  Future<void> showStripGuidance(AppNotification n) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.flip_outlined, color: CameraColors.bottle.$2, size: 36),
          title: Text(tr("The camera couldn't count a strip")),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  if (n.medicineName != null) n.medicineName!,
                  if (n.slotNumber != null) tr('Slot {slot}', {'slot': n.slotNumber}),
                ].join(' • '),
                style: const TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
              ),
              const SizedBox(height: 8),
              Text(
                tr('Turn the strip bubbles up, then close the drawer.'),
                style: TextStyle(fontSize: 15, color: AppColors.dark),
              ),
              const SizedBox(height: 12),
              const RefillGuide(compact: true),
            ],
          ),
          actions: [
            FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK'))),
          ],
        ),
      );

  /// Which slot was opened and which one was due, as four slot boxes.
  Future<void> showWrongSlot(AppNotification n) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.swap_horiz_rounded, color: CameraColors.warning.$2, size: 36),
          title: Text(tr('Wrong slot opened')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(notificationText(n, patientName: patientNames[n.patientId]),
                  style: const TextStyle(color: AppColors.dark, height: 1.35)),
              const SizedBox(height: 16),
              SlotMap(taken: n.slotNumber, due: n.dueSlotNumber),
              const SizedBox(height: 12),
              if (n.dueMedicineName != null)
                Text(
                  n.dueSlotNumber == null
                      ? tr('Due now: {medicine}.', {'medicine': n.dueMedicineName})
                      : tr('Due now: {medicine} in slot {slot}.',
                          {'medicine': n.dueMedicineName, 'slot': n.dueSlotNumber}),
                  style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFF239B68)),
                )
              else
                Text(tr('Nothing else was due at that time.'),
                    style: TextStyle(color: AppColors.textGrey)),
            ],
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Got it')))],
        ),
      );

  /// A caregiver_invite notification: accept or decline here, if the invite
  /// is still open.
  Future<void> answerInvite(AppNotification n) async {
    List<CareLink> open;
    try {
      open = await session.api.myInvites();
    } catch (e) {
      if (mounted) showError(context, e);
      return;
    }
    final invite = open.where((l) => l.id == n.linkId).firstOrNull;
    if (!mounted) return;
    if (invite == null) {
      showInfo(context, tr('This invite was already answered.'));
      return;
    }
    final accept = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.person_add_alt_1_outlined, color: AppColors.primary, size: 36),
        title: Text(tr('{name} invited you', {'name': invite.person.fullName})),
        content: Text(tr('If you accept, you can see their doses and adherence and get an alert when '
            'they miss a dose.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Decline'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Accept'))),
        ],
      ),
    );
    if (accept == null || !mounted) return;
    try {
      if (accept) {
        await session.api.acceptInvite(invite.id);
      } else {
        await session.api.removeCareLink(invite.id);
      }
      if (!mounted) return;
      showInfo(
        context,
        accept
            ? tr('You now look after {name}.', {'name': invite.person.fullName})
            : tr('Invite declined.'),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    }
  }

  Future<void> showDoubleDose(AppNotification n) => showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: Icon(Icons.warning_amber_rounded, color: CameraColors.danger.$2, size: 36),
          title: Text(tr('Possible double dose')),
          content: Text(
            '${notificationText(n, patientName: patientNames[n.patientId])}\n\n'
            '${tr('If extra pills were taken, call a doctor or pharmacist. '
                'In an emergency, call your local emergency number.')}',
            style: const TextStyle(height: 1.4),
          ),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK')))],
        ),
      );

  /// Small facts under the message: patient, medicine, slot, dose time and,
  /// for wrong_slot, the slot that was due.
  List<Widget> detailChips(AppNotification n) {
    final patient = patientNames[n.patientId];
    return [
      if (isCaregiver && patient != null)
        InfoChip(icon: Icons.person_outline, label: patient, colors: CameraColors.bottle),
      if (n.medicineName != null && n.type != NotificationType.wrongSlot)
        InfoChip(
            icon: Icons.medication_outlined,
            label: n.medicineName!,
            colors: (AppColors.lightBlue, AppColors.dark)),
      if (n.slotNumber != null)
        InfoChip(
            icon: Icons.grid_view_rounded,
            label: n.type == NotificationType.wrongSlot
                ? tr('Opened slot {slot}', {'slot': n.slotNumber})
                : tr('Slot {slot}', {'slot': n.slotNumber}),
            colors: n.type == NotificationType.wrongSlot
                ? CameraColors.warning
                : (AppColors.lightBlue, AppColors.dark)),
      if (n.type == NotificationType.wrongSlot && n.dueMedicineName != null)
        InfoChip(
          icon: Icons.check_circle_outline,
          label: n.dueSlotNumber == null
              ? tr('Due: {medicine}', {'medicine': n.dueMedicineName})
              : tr('Due: {medicine} • slot {slot}',
                  {'medicine': n.dueMedicineName, 'slot': n.dueSlotNumber}),
          colors: CameraColors.verified,
        ),
      if (n.scheduledAt != null)
        InfoChip(
            icon: Icons.schedule,
            label: tr('Dose at {time}', {'time': formatTime(n.scheduledAt!)}),
            colors: (const Color(0xFFF0F2F5), AppColors.textGrey)),
    ];
  }

  Widget notificationCard(AppNotification n) {
    final (icon, color, background) = notificationStyle(n.type);
    final text = notificationText(n, patientName: patientNames[n.patientId]);
    final actionHint = switch (n.type) {
      NotificationType.doseUnconfirmed when !isCaregiver => tr('Tap to answer'),
      NotificationType.stripUnreadable => tr('Tap for help'),
      NotificationType.wrongSlot => tr('Tap to see the slots'),
      NotificationType.possibleDoubleDose => tr('Tap for advice'),
      NotificationType.caregiverInvite => tr('Tap to answer'),
      _ => null,
    };
    final chips = detailChips(n);
    return Pressable(
      onTap: () => open(n),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 300),
        margin: const EdgeInsets.only(bottom: 10),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: n.isRead ? Colors.white : const Color(0xFFF2FBFD),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
              color: n.isRead ? AppColors.border : AppColors.primary.withValues(alpha: 0.35)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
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
                          fontWeight: n.isRead ? FontWeight.normal : FontWeight.bold)),
                  if (chips.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Wrap(spacing: 6, runSpacing: 6, children: chips),
                  ],
                  const SizedBox(height: 6),
                  Text(
                    [
                      formatDayTime(n.createdAt),
                      if (actionHint != null) actionHint,
                    ].join(' • '),
                    style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                  ),
                ],
              ),
            ),
            AnimatedOpacity(
              opacity: n.isRead ? 0 : 1,
              duration: const Duration(milliseconds: 300),
              child: const Padding(
                padding: EdgeInsets.only(top: 4, left: 4),
                child: Icon(Icons.circle, size: 9, color: AppColors.primary),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        title: Text(tr('Notifications')),
        actions: [
          if (items.any((n) => !n.isRead))
            TextButton(onPressed: markAll, child: Text(tr('Mark all read'))),
          if (session.push?.isAvailable ?? false)
            PopupMenuButton<void>(
              tooltip: tr('More'),
              itemBuilder: (_) => [
                PopupMenuItem(onTap: sendTestPush, child: Text(tr('Send test notification'))),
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
                  color: AppColors.primary,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                    children: [
                      Wrap(
                        spacing: 0,
                        runSpacing: 8,
                        children: [
                          ChoiceChip(
                            label: Text(tr('All')),
                            selected: !unreadOnly,
                            onSelected: (_) => setState(() => unreadOnly = false),
                          ),
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text(tr('Unread {n}', {'n': items.where((n) => !n.isRead).length})),
                            selected: unreadOnly,
                            onSelected: (_) => setState(() => unreadOnly = true),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ...() {
                        final shown = items.where((n) => !unreadOnly || !n.isRead).toList();
                        if (shown.isEmpty) {
                          return [
                            EmptyState(
                              icon: Icons.notifications_none_rounded,
                              title: unreadOnly ? tr('You’re all caught up') : tr('No notifications'),
                              message: tr('Reminders, missed doses and bottle alerts show up here.'),
                            ),
                          ];
                        }
                        final out = <Widget>[];
                        String? lastGroup;
                        for (final (i, n) in shown.indexed) {
                          final group = dayLabel(n.createdAt.toLocal());
                          if (group != lastGroup) {
                            lastGroup = group;
                            out.add(Padding(
                              padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                              child: Text(group,
                                  style: const TextStyle(
                                      fontWeight: FontWeight.bold, color: AppColors.textGrey)),
                            ));
                          }
                          out.add(FadeSlideIn(
                            key: ValueKey('n-${n.id}'),
                            index: i,
                            child: notificationCard(n),
                          ));
                        }
                        return out;
                      }(),
                    ],
                  ),
                ),
    );
  }
}

/// The bottle's four slots in a row: the one opened by mistake in orange,
/// the one that was due in green.
class SlotMap extends StatelessWidget {
  final int? taken;
  final int? due;
  final int slots;
  const SlotMap({super.key, this.taken, this.due, this.slots = 4});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (var n = 1; n <= slots; n++)
          Expanded(
            child: () {
              final isDue = n == due;
              final isTaken = n == taken;
              final (bg, fg) = isDue
                  ? CameraColors.verified
                  : isTaken
                      ? CameraColors.warning
                      : (AppColors.background, AppColors.textGrey);
              return TweenAnimationBuilder<double>(
                tween: Tween(begin: isDue || isTaken ? 0.7 : 1, end: 1),
                duration: Duration(milliseconds: 500 + n * 80),
                curve: Curves.elasticOut,
                builder: (context, s, child) => Transform.scale(scale: s, child: child),
                child: Container(
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  padding: const EdgeInsets.symmetric(vertical: 10),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: isDue || isTaken ? fg : AppColors.border,
                      width: isDue || isTaken ? 2 : 1,
                    ),
                  ),
                  child: Column(
                    children: [
                      Icon(
                        isDue
                            ? Icons.check_circle
                            : isTaken
                                ? Icons.error_outline
                                : Icons.crop_square,
                        color: fg,
                        size: 20,
                      ),
                      const SizedBox(height: 4),
                      Text(tr('Slot {slot}', {'slot': n}),
                          style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
                    ],
                  ),
                ),
              );
            }(),
          ),
      ],
    );
  }
}
