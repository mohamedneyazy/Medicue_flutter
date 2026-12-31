import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../services/app_session.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';
import '../l10n/tr.dart';

// Pieces shared by the camera screens: dose badges, the "Did you take it?"
// prompt, the refill guide and the slot-count summary.

/// Colours for camera states: (background, foreground).
class CameraColors {
  static const verified = (Color(0xFFE5F7EF), Color(0xFF239B68));
  static const bottle = (Color(0xFFEAF3FF), Color(0xFF2F6FD0));
  static const confirm = (Color(0xFFFFF4E5), Color(0xFFB8741A));
  static const warning = (Color(0xFFFFEDE3), Color(0xFFC2410C));
  static const danger = (Color(0xFFFDECEC), Color(0xFFC63B3B));
}

/// One colour per slot: 1 red, 2 blue, 3 orange, 4 purple.
const slotColors = [
  Color(0xFFE53935),
  Color(0xFF1E88E5),
  Color(0xFFFB8C00),
  Color(0xFF8E24AA),
];

Color slotColor(int slotNumber) => slotColors[(slotNumber - 1) % slotColors.length];

/// A small pill-shaped label with an icon.
class InfoChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final (Color, Color) colors;
  const InfoChip({super.key, required this.icon, required this.label, required this.colors});

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: fg),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg)),
          ),
        ],
      ),
    );
  }
}

/// How a dose was confirmed: "Verified by camera", "Taken • by bottle" or
/// "Needs confirming". Nothing for doses the app or the server recorded.
class DoseVerificationBadge extends StatelessWidget {
  final Dose dose;
  const DoseVerificationBadge(this.dose, {super.key});

  /// Whether [DoseVerificationBadge] shows anything for [dose].
  static bool showsFor(Dose dose) =>
      dose.needsConfirmation || (dose.isDone && dose.takenByBottle);

  @override
  Widget build(BuildContext context) {
    if (dose.needsConfirmation) {
      return InfoChip(
        icon: Icons.help_outline,
        label: tr('Needs confirming'),
        colors: CameraColors.confirm,
      );
    }
    if (!dose.isDone) return const SizedBox.shrink();
    if (dose.verifiedBy == VerifiedBy.camera) {
      return InfoChip(
        icon: Icons.photo_camera_outlined,
        label: tr('Verified by camera'),
        colors: CameraColors.verified,
      );
    }
    if (dose.verifiedBy == VerifiedBy.device) {
      return InfoChip(
        icon: Icons.medication_liquid_outlined,
        label: tr('Taken • by bottle'),
        colors: CameraColors.bottle,
      );
    }
    return const SizedBox.shrink();
  }
}

/// The prominent "Did you take your `<medicine>`?" card with Yes / No.
class ConfirmDoseCard extends StatelessWidget {
  final Dose dose;
  final bool busy;
  final ValueChanged<bool> onAnswer;
  final VoidCallback? onSeePhoto;

  const ConfirmDoseCard({
    super.key,
    required this.dose,
    required this.onAnswer,
    this.busy = false,
    this.onSeePhoto,
  });

  @override
  Widget build(BuildContext context) {
    final (bg, fg) = CameraColors.confirm;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(Icons.help_outline, color: fg, background: Colors.white),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Did you take your {medicine}?', {'medicine': dose.medicineName}),
                      style: const TextStyle(
                          fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr("Your bottle isn't sure. Slot {slot} • {time}",
                          {'slot': dose.slotNumber, 'time': formatDayTime(dose.scheduledAt)}),
                      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: busy ? null : () => onAnswer(true),
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.check_circle_outline),
                  label: Text(tr('Yes, I took it')),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: busy ? null : () => onAnswer(false),
                style: OutlinedButton.styleFrom(
                  backgroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13, horizontal: 18),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(tr('No')),
              ),
            ],
          ),
          if (onSeePhoto != null)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onSeePhoto,
                icon: const Icon(Icons.photo_outlined, size: 18),
                label: Text(tr('See photo')),
              ),
            ),
        ],
      ),
    );
  }
}

/// Sends the answer to "Did you take it?". Shows what happened and returns
/// true when the dose changed (or was already answered), so callers reload.
Future<bool> sendDoseConfirmation(BuildContext context, String doseId, {required bool taken}) async {
  try {
    final dose = await session.api.confirmDose(doseId, taken: taken);
    if (context.mounted) {
      showInfo(
        context,
        taken
            ? tr('Thanks! {medicine} is recorded as taken.', {'medicine': dose.medicineName})
            : dose.isPending
                ? tr('OK. {medicine} is still due: take it when you can.',
                    {'medicine': dose.medicineName})
                : tr('OK. {medicine} is recorded as missed.', {'medicine': dose.medicineName}),
      );
    }
    return true;
  } on ApiException catch (e) {
    if (e.code == 'DOSE_CONFIRMATION_NOT_NEEDED') {
      if (context.mounted) showInfo(context, tr('This dose was already answered.'));
      return true;
    }
    if (context.mounted) showError(context, e);
    return false;
  } catch (e) {
    if (context.mounted) showError(context, e);
    return false;
  }
}

/// A dialog asking "Did you take your `<medicine>`?". Returns the answer, or
/// null when the patient closes it.
Future<bool?> askDidYouTake(BuildContext context, String? medicineName) {
  final medicine = medicineName ?? tr('medicine');
  return showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      icon: Icon(Icons.help_outline, color: CameraColors.confirm.$2, size: 36),
      title: Text(tr('Did you take your {medicine}?', {'medicine': medicine})),
      content: Text(
        tr('Your bottle saw the drawer open but isn\'t sure the pill was taken.'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('Later'))),
        OutlinedButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('No'))),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('Yes, I took it'))),
      ],
    ),
  );
}

/// Short refill instructions for the drawer bottle.
class RefillGuide extends StatelessWidget {
  final bool compact;
  const RefillGuide({super.key, this.compact = false});

  static const steps = [
    (Icons.looks_one_outlined, 'One strip piece per slot.'),
    (Icons.bubble_chart_outlined, 'Bubbles up, foil underneath.'),
    (Icons.door_sliding_outlined, 'Close the drawer fully: the camera counts the pills.'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 10 : 14),
      decoration: BoxDecoration(
        color: AppColors.lightBlue,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Filling the drawer'),
            style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.dark, fontSize: 13),
          ),
          const SizedBox(height: 6),
          for (final (icon, text) in steps)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 17, color: AppColors.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(tr(text), style: const TextStyle(fontSize: 12.5, color: AppColors.dark)),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// After saving a slot: what is in each slot of the bottle now.
Future<void> showSlotCounts(
  BuildContext context, {
  required String bottleName,
  required List<Slot> slots,
  required bool cameraOn,
}) {
  final sorted = [...slots]..sort((a, b) => a.slotNumber.compareTo(b.slotNumber));
  return showDialog<void>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(tr('{bottle} now', {'bottle': bottleName})),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final slot in sorted)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: AppColors.lightBlue,
                    child: Text('${slot.slotNumber}',
                        style: const TextStyle(
                            color: AppColors.primary, fontWeight: FontWeight.bold, fontSize: 12)),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      slot.isEmpty
                          ? tr('Empty')
                          : '${slot.medicineName ?? tr('Medicine')} • ${trCount(slot.pillsRemaining, '{n} pill', '{n} pills')}',
                      style: TextStyle(color: slot.isEmpty ? AppColors.textGrey : AppColors.dark),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 10),
          Text(
            cameraOn
                ? tr('Close the drawer fully. The camera then counts the pills and corrects these numbers.')
                : tr('Close the drawer fully.'),
            style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
          ),
        ],
      ),
      actions: [
        FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('OK'))),
      ],
    ),
  );
}

/// "bubbles up" / "foil up" / ... for a strip side.
String stripSideLabel(String side) => switch (side) {
      StripSide.front => tr('bubbles up'),
      StripSide.back => tr('foil up'),
      StripSide.mixed => tr('partly turned over'),
      _ => tr('no strip seen'),
    };

/// "Slot 1 · 9 pills left · bubbles up", or "Slot 1 · unreadable".
String readingLabel(PhotoReading r) {
  final slot = tr('Slot {slot}', {'slot': r.slotNumber});
  if (!r.isReadable) return '$slot · ${tr('unreadable')}';
  final pills = trCount(r.pillsLeft ?? 0, '{n} pill left', '{n} pills left');
  return '$slot · $pills · ${stripSideLabel(r.stripSide)}';
}

/// The camera state of one bottle, as the app can know it.
enum CameraState { noConsent, offForBottle, on }

CameraState cameraStateFor(AppUser? user, Device device) {
  if (!(user?.hasPhotoConsent ?? false)) return CameraState.noConsent;
  if (!device.cameraEnabled) return CameraState.offForBottle;
  return CameraState.on;
}

String cameraStateLabel(CameraState state) => switch (state) {
      CameraState.noConsent => tr('Turn on photo consent to use the camera'),
      CameraState.offForBottle => tr('Camera off for this bottle'),
      CameraState.on => tr('Camera on'),
    };
