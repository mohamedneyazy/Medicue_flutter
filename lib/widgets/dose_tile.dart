import 'package:flutter/material.dart';

import '../models/models.dart';
import 'camera_widgets.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';
import '../l10n/tr.dart';

/// One dose in a list: medicine, time, slot, how it was confirmed and its
/// status. [onSeePhoto] adds "See photo" where the bottle may have a photo
/// (patients only). [caregiverView] explains doses waiting for the patient.
class DoseTile extends StatelessWidget {
  final Dose dose;
  final bool showDay;
  final VoidCallback? onSeePhoto;
  final bool caregiverView;

  const DoseTile(
    this.dose, {
    super.key,
    this.showDay = false,
    this.onSeePhoto,
    this.caregiverView = false,
  });

  static IconData iconFor(String status) => switch (status) {
    DoseStatus.taken => Icons.check_circle_rounded,
    DoseStatus.late => Icons.schedule_rounded,
    DoseStatus.missed => Icons.cancel_rounded,
    DoseStatus.skipped => Icons.remove_circle_outline_rounded,
    _ => Icons.medication_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final canSeePhoto =
        onSeePhoto != null && ((dose.isDone && dose.takenByBottle) || dose.needsConfirmation);
    final (bg, fg) = statusColors(dose.status);
    return CardBox(
      child: Row(
        children: [
          IconTile(
            iconFor(dose.status),
            color: dose.isPending ? AppColors.primary : fg,
            background: dose.isPending ? AppColors.lightBlue : bg,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  dose.medicineName,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  [
                    showDay ? formatDayTime(dose.scheduledAt) : formatTime(dose.scheduledAt),
                    tr('Slot {slot}', {'slot': dose.slotNumber}),
                    if (dose.takenAt != null) tr('taken {time}', {'time': formatTime(dose.takenAt!)}),
                    // Older servers: no verified_by, only the source.
                    if (dose.verifiedBy == null && dose.source == 'device') tr('by bottle'),
                  ].join(' • '),
                  style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                ),
                if (DoseVerificationBadge.showsFor(dose) || canSeePhoto) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (DoseVerificationBadge.showsFor(dose)) DoseVerificationBadge(dose),
                      if (canSeePhoto)
                        InkWell(
                          onTap: onSeePhoto,
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.photo_outlined, size: 15, color: AppColors.primary),
                                SizedBox(width: 3),
                                Flexible(
                                  child: Text(
                                  tr('See photo'),
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ],
                if (caregiverView && dose.needsConfirmation)
                  Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Text(
                      tr('Waiting for the patient to confirm in the app.'),
                      style: TextStyle(fontSize: 11, color: AppColors.textGrey),
                    ),
                  ),
              ],
            ),
          ),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 300),
            transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
            child: ConstrainedBox(
              key: ValueKey(dose.status),
              constraints: const BoxConstraints(maxWidth: 96),
              child: StatusBadge(dose.status),
            ),
          ),
        ],
      ),
    );
  }
}
