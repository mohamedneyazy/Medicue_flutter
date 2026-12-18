import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../l10n/tr.dart';
import '../services/app_prefs.dart';
import '../services/app_session.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';

/// Settings kept on this phone: language, text size and, for patients, phone
/// reminders. They work without the server.
class PhoneSettingsCard extends StatefulWidget {
  /// Patients get the phone-reminder switch; caregivers take no doses.
  final bool showReminders;

  const PhoneSettingsCard({super.key, this.showReminders = true});

  @override
  State<PhoneSettingsCard> createState() => _PhoneSettingsCardState();
}

class _PhoneSettingsCardState extends State<PhoneSettingsCard> {
  bool? exactAllowed;

  @override
  void initState() {
    super.initState();
    appPrefs.addListener(_changed);
    _checkExact();
  }

  @override
  void dispose() {
    appPrefs.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _checkExact() async {
    if (!widget.showReminders || kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    try {
      final allowed = await session.reminders.exactTimesAllowed();
      if (mounted) setState(() => exactAllowed = allowed);
    } catch (_) {}
  }

  Future<void> _setReminders(bool on) async {
    await appPrefs.setPhoneReminders(on);
    if (on) await session.reminders.requestPermission();
    session.syncReminders();
    if (mounted) {
      showInfo(context, on ? tr('Phone reminders are on.') : tr('Phone reminders are off.'));
    }
  }

  Future<void> _setReminderNames(bool on) async {
    await appPrefs.setReminderNames(on);
    // Turning it off: take the named reminders off the phone first. Scheduling
    // them again needs the server, and if that cannot be reached the ones
    // already waiting would keep showing the medicine after the patient asked
    // them not to. Without reminders until the next sync is the safe way to
    // fail; with the name still on the lock screen is not.
    if (!on) await session.reminders.clearDoseReminders();
    session.syncReminders();
    if (mounted) {
      showInfo(
        context,
        on
            ? tr('Reminders will name the medicine.')
            : tr('Reminders will not name the medicine.'),
      );
    }
  }

  static const _titleStyle = TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark);
  static const _helpStyle = TextStyle(fontSize: 12, color: AppColors.textGrey);

  @override
  Widget build(BuildContext context) {
    final sizes = <(double, String)>[
      (AppPrefs.textScales[0], tr('Normal')),
      (AppPrefs.textScales[1], tr('Large')),
      (AppPrefs.textScales[2], tr('Extra large')),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const IconTile(Icons.translate_rounded),
            const SizedBox(width: 14),
            Expanded(child: Text(tr('Language'), style: _titleStyle)),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            key: const Key('language-switch'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 'en', label: Text('English')),
              ButtonSegment(value: 'ar', label: Text('العربية')),
            ],
            selected: {appPrefs.language},
            onSelectionChanged: (v) => appPrefs.setLanguage(v.first),
          ),
        ),
        const Divider(height: 28),
        Row(
          children: [
            const IconTile(Icons.text_increase_rounded),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Text size'), style: _titleStyle),
                  Text(tr('Bigger text is easier to read.'), style: _helpStyle),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<double>(
            key: const Key('text-size-switch'),
            showSelectedIcon: false,
            segments: [
              for (final (scale, label) in sizes)
                ButtonSegment(
                  value: scale,
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
                ),
            ],
            selected: {appPrefs.textScale},
            onSelectionChanged: (v) => appPrefs.setTextScale(v.first),
          ),
        ),
        if (widget.showReminders) ...[
          const Divider(height: 28),
          SwitchListTile(
            key: const Key('phone-reminders-switch'),
            contentPadding: EdgeInsets.zero,
            secondary: const IconTile(Icons.notifications_active_outlined),
            title: Text(tr('Phone reminders'), style: _titleStyle),
            subtitle: Text(
              tr('A notification at each dose time, with "Snooze 10 min".'),
              style: _helpStyle,
            ),
            value: appPrefs.phoneReminders,
            onChanged: _setReminders,
          ),
          if (appPrefs.phoneReminders) ...[
            SwitchListTile(
              key: const Key('reminder-names-switch'),
              contentPadding: EdgeInsets.zero,
              secondary: const IconTile(Icons.visibility_outlined),
              title: Text(tr('Show the medicine name'), style: _titleStyle),
              subtitle: Text(
                tr(
                  'A reminder can be read on the lock screen. Turn this off and it says '
                  'only that a dose is due.',
                ),
                style: _helpStyle,
              ),
              value: appPrefs.reminderNames,
              onChanged: _setReminderNames,
            ),
            if (exactAllowed == false)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: InfoBanner(
                  icon: Icons.alarm_rounded,
                  text: tr(
                    'Android may show reminders a few minutes late. Allow exact times so '
                    'they come on time.',
                  ),
                  action: tr('Allow'),
                  onAction: () async {
                    await session.reminders.requestExactTimes();
                    await _checkExact();
                    session.syncReminders();
                  },
                ),
              ),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: TextButton.icon(
                onPressed: () async {
                  await session.reminders.showTest();
                  if (context.mounted) showInfo(context, tr('Test reminder sent.'));
                },
                icon: const Icon(Icons.notifications_outlined),
                label: Text(tr('Send a test reminder')),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

/// A light blue note with an icon and an optional action button.
class InfoBanner extends StatelessWidget {
  final IconData icon;
  final String text;
  final String? action;
  final VoidCallback? onAction;

  const InfoBanner({super.key, required this.icon, required this.text, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(color: AppColors.lightBlue, borderRadius: BorderRadius.circular(12)),
    child: Row(
      children: [
        Icon(icon, color: AppColors.primary, size: 22),
        const SizedBox(width: 10),
        Expanded(child: Text(text, style: const TextStyle(fontSize: 12.5, color: AppColors.dark))),
        if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
      ],
    ),
  );
}

/// Language and text size on their own page (caregivers, and before login).
class AppearancePage extends StatelessWidget {
  const AppearancePage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.background,
    appBar: AppBar(title: Text(tr('Language and text size'))),
    body: ListView(
      padding: const EdgeInsets.all(20),
      children: const [
        CardBox(
          margin: EdgeInsets.zero,
          padding: EdgeInsets.all(16),
          child: PhoneSettingsCard(showReminders: false),
        ),
      ],
    ),
  );
}

/// A small "العربية / English" switch for the start screens.
class LanguageToggle extends StatefulWidget {
  final Color color;
  const LanguageToggle({super.key, this.color = AppColors.primary});

  @override
  State<LanguageToggle> createState() => _LanguageToggleState();
}

class _LanguageToggleState extends State<LanguageToggle> {
  @override
  void initState() {
    super.initState();
    appPrefs.addListener(_changed);
  }

  @override
  void dispose() {
    appPrefs.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) => TextButton.icon(
    key: const Key('language-toggle'),
    onPressed: () => appPrefs.setLanguage(appPrefs.isArabic ? tr('en') : tr('ar')),
    icon: Icon(Icons.translate_rounded, size: 18, color: widget.color),
    label: Text(
      appPrefs.isArabic ? 'English' : 'العربية',
      style: TextStyle(color: widget.color, fontWeight: FontWeight.w600),
    ),
  );
}
