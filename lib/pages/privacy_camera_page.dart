import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../widgets/camera_widgets.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

/// "Privacy & camera": the patient's photo consent (PATCH /users/me
/// {"photo_consent": ...}). Withdrawing it deletes every stored photo.
class PrivacyCameraPage extends StatefulWidget {
  const PrivacyCameraPage({super.key});

  @override
  State<PrivacyCameraPage> createState() => _PrivacyCameraPageState();
}

class _PrivacyCameraPageState extends State<PrivacyCameraPage> {
  bool saving = false;

  bool get consent => session.user?.hasPhotoConsent ?? false;

  Future<void> setConsent(bool value) async {
    if (!value) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(tr('Turn off the camera?')),
          content: Text(
            tr('Your bottle will stop taking photos and all your stored photos will be deleted. '
            'Doses are then recorded when the drawer opens, without a pill count.'),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('Cancel'))),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: CameraColors.danger.$2),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(tr('Turn off and delete')),
            ),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => saving = true);
    try {
      session.updateUser(await session.api.setPhotoConsent(value));
      if (!mounted) return;
      showInfo(context, value ? tr('Camera allowed.') : tr('Camera off. Your photos were deleted.'));
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Widget point(IconData icon, String text) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 20, color: AppColors.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Text(tr(text), style: const TextStyle(color: AppColors.dark, fontSize: 14, height: 1.3)),
            ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final since = session.user?.photoConsentAt;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(backgroundColor: AppColors.background, title: Text(tr('Privacy & camera'))),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          CardBox(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            child: SwitchListTile(
              key: const Key('photo-consent-switch'),
              value: consent,
              onChanged: saving ? null : setConsent,
              activeThumbColor: AppColors.primary,
              secondary: const Icon(Icons.photo_camera_outlined, color: AppColors.primary),
              title: Text(
                tr('Allow the bottle\'s camera'),
                style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
              ),
              subtitle: Text(
                saving
                    ? tr('Saving…')
                    : consent
                        ? (since != null
                            ? tr('On since {time}', {'time': formatDayTime(since)})
                            : tr('On'))
                        : tr('Off: no photos are taken'),
                style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
              ),
            ),
          ),
          const SizedBox(height: 16),
          CardBox(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr('What the camera does'),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.dark),
                ),
                const SizedBox(height: 14),
                point(Icons.door_sliding_outlined,
                    'It only sees the inside of the closed drawer, never you or your room.'),
                point(Icons.medication_outlined,
                    'After you close the drawer it takes one photo and counts the pills left in each slot, '
                    'so your doses are recorded correctly.'),
                point(Icons.lock_outline, 'Only you can see the photos. Your caregivers cannot.'),
                point(Icons.auto_delete_outlined, 'Photos are kept for 7 days, then deleted.'),
                point(Icons.gavel_outlined,
                    'Photos are health data, protected under Egypt\'s Personal Data Protection Law 151/2020. '
                    'You can turn this off at any time; your photos are then deleted.'),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            tr('You can also switch the camera off for one bottle on the My Bottle page.'),
            style: TextStyle(fontSize: 12, color: AppColors.textGrey),
          ),
        ],
      ),
    );
  }
}
