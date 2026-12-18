import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/phone_settings.dart';
import '../widgets/states.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

/// LED colours offered for the bottle. The backend takes any lower-case
/// colour name; these are the ones we expect the firmware to know.
const ledColors = <(String, Color)>[
  ('blue', Color(0xFF3B82F6)),
  ('cyan', Color(0xFF06B6D4)),
  ('green', Color(0xFF22C55E)),
  ('yellow', Color(0xFFFACC15)),
  ('orange', Color(0xFFF97316)),
  ('red', Color(0xFFEF4444)),
  ('pink', Color(0xFFEC4899)),
  ('purple', Color(0xFFA855F7)),
  ('white', Color(0xFFE5E7EB)),
];

/// The colour's name for people, e.g. "Blue" or "أزرق".
String ledColorName(String name) =>
    name.isEmpty ? name : tr('${name[0].toUpperCase()}${name.substring(1)}');

Color ledColorFor(String name) =>
    ledColors.where((c) => c.$1 == name).map((c) => c.$2).firstOrNull ??
    AppColors.primary;

/// Reminder and bottle settings (GET/PUT /users/me/settings): snooze,
/// missed-after time, low-supply level, buzzer, LED colour and quiet hours.
class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  UserSettings? saved;
  bool loading = true;
  bool saving = false;
  Object? error;

  // Edited values
  int snooze = 10;
  int missedAfter = 60;
  int lowSupply = 5;
  bool buzzer = true;
  String led = 'blue';
  bool quiet = false;
  TimeOfDay quietStart = const TimeOfDay(hour: 22, minute: 0);
  TimeOfDay quietEnd = const TimeOfDay(hour: 7, minute: 0);

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    // Back to loading while nothing has ever arrived: otherwise "Try again"
    // renders the hard-coded defaults as if they were this patient's settings,
    // and the Save bar stays hidden, so anything they change is dropped.
    setState(() {
      error = null;
      loading = saved == null;
    });
    try {
      final s = await session.api.settings();
      if (!mounted) return;
      setState(() {
        _apply(s);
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

  void _apply(UserSettings s) {
    saved = s;
    snooze = s.snoozeMin;
    missedAfter = s.missedAfterMin;
    lowSupply = s.lowSupplyPills;
    buzzer = s.buzzer;
    led = s.ledColor;
    quiet = s.hasQuietHours;
    if (s.quietHoursStart != null) quietStart = _parse(s.quietHoursStart!);
    if (s.quietHoursEnd != null) quietEnd = _parse(s.quietHoursEnd!);
  }

  static TimeOfDay _parse(String t) {
    final p = t.split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  static String _hhmm(TimeOfDay t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  bool get dirty {
    final s = saved;
    if (s == null) return false;
    return s.snoozeMin != snooze ||
        s.missedAfterMin != missedAfter ||
        s.lowSupplyPills != lowSupply ||
        s.buzzer != buzzer ||
        s.ledColor != led ||
        s.hasQuietHours != quiet ||
        (quiet &&
            (s.quietHoursStart == null ||
                _hhmm(_parse(s.quietHoursStart!)) != _hhmm(quietStart) ||
                s.quietHoursEnd == null ||
                _hhmm(_parse(s.quietHoursEnd!)) != _hhmm(quietEnd)));
  }

  Future<void> save() async {
    setState(() => saving = true);
    try {
      final s = await session.api.updateSettings(
        snoozeMin: snooze,
        missedAfterMin: missedAfter,
        lowSupplyPills: lowSupply,
        buzzer: buzzer,
        ledColor: led,
        quietHoursStart: quiet ? _hhmm(quietStart) : null,
        quietHoursEnd: quiet ? _hhmm(quietEnd) : null,
        clearQuietHours: !quiet,
      );
      if (!mounted) return;
      setState(() => _apply(s));
      showInfo(
        context,
        tr('Settings saved. Your bottle picks them up on its next sync.'),
      );
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> pickQuiet(bool start) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: start ? quietStart : quietEnd,
      helpText: start ? tr('Quiet from') : tr('Quiet until'),
    );
    if (picked == null) return;
    setState(() => start ? quietStart = picked : quietEnd = picked);
  }

  String _minutes(int m) {
    if (m < 60) return tr('{m} min', {'m': m});
    final h = m ~/ 60;
    final r = m % 60;
    return r == 0
        ? tr('{h} h', {'h': h})
        : tr('{h} h {m} min', {'h': h, 'm': r});
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(tr('Settings'))),
      // Sliding the button away would leave its height reserved: an empty strip
      // at the bottom, with the page squeezed above it. Collapse the height too.
      bottomNavigationBar: AnimatedSize(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: dirty
            ? SafeArea(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: PrimaryButton(
                    text: tr('Save changes'),
                    onPressed: save,
                    loading: saving,
                  ),
                ),
              )
            : const SizedBox(width: double.infinity),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(20, 6, 20, 30),
        children: [
          // On this phone: works even when the server can't be reached.
          _section(0, 'This phone', const [PhoneSettingsCard()]),
          if (loading)
            const SizedBox(
              height: 300,
              child: SkeletonList(count: 3, itemHeight: 90),
            )
          else if (error != null && saved == null)
            SizedBox(
              height: 360,
              child: ErrorRetry(error: error!, onRetry: load),
            )
          else ...[
            _section(0, 'Reminders', [
              _slider(
                icon: Icons.snooze_rounded,
                title: tr('Snooze'),
                help: tr('How long the bottle waits before reminding again.'),
                value: snooze,
                min: 1,
                max: 60,
                label: _minutes(snooze),
                onChanged: (v) => setState(() => snooze = v),
              ),
              const Divider(height: 26),
              _slider(
                icon: Icons.timer_off_outlined,
                title: tr('Missed after'),
                help: tr(
                  'Then the dose counts as missed and caregivers are alerted.',
                ),
                value: missedAfter,
                min: 30,
                max: 240,
                divisions: 14,
                label: _minutes(missedAfter),
                onChanged: (v) => setState(() => missedAfter = v),
              ),
            ]),
            _section(1, 'Supply', [
              _slider(
                icon: Icons.inventory_2_outlined,
                title: tr('Low-supply warning'),
                help: tr(
                  'Warn me when a slot has this many pills or fewer. Aim for at least '
                  '3 days\' worth: 1 pill 3 times a day needs 9 pills.',
                ),
                value: lowSupply,
                min: 0,
                max: 100,
                label: trCount(lowSupply, '{n} pill', '{n} pills'),
                onChanged: (v) => setState(() => lowSupply = v),
              ),
            ]),
            _section(2, 'Bottle', [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const IconTile(Icons.volume_up_outlined),
                title: Text(
                  tr('Buzzer'),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.dark,
                  ),
                ),
                subtitle: Text(
                  tr('Beep when a dose is due.'),
                  style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                ),
                value: buzzer,
                onChanged: (v) => setState(() => buzzer = v),
              ),
              const Divider(height: 26),
              Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 350),
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: ledColorFor(led),
                      boxShadow: [
                        BoxShadow(
                          color: ledColorFor(led).withValues(alpha: 0.6),
                          blurRadius: 18,
                          spreadRadius: 2,
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.lightbulb_outline,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr('LED colour'),
                          style: TextStyle(
                            fontWeight: FontWeight.w600,
                            color: AppColors.dark,
                          ),
                        ),
                        Text(
                          tr('The light shows {colour} when a dose is due.', {
                            'colour': ledColorName(led),
                          }),
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textGrey,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  for (final (name, color) in ledColors)
                    Tooltip(
                      message: ledColorName(name),
                      child: GestureDetector(
                        onTap: () => setState(() => led = name),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 200),
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color:
                                  led == name
                                      ? AppColors.dark
                                      : AppColors.border,
                              width: led == name ? 3 : 1,
                            ),
                          ),
                          child:
                              led == name
                                  ? Icon(
                                    Icons.check,
                                    size: 18,
                                    color:
                                        name == 'white' || name == 'yellow'
                                            ? AppColors.dark
                                            : Colors.white,
                                  )
                                  : null,
                        ),
                      ),
                    ),
                ],
              ),
            ]),
            _section(3, 'Quiet hours', [
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                secondary: const IconTile(Icons.bedtime_outlined),
                title: Text(
                  tr('Quiet hours'),
                  style: TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.dark,
                  ),
                ),
                subtitle: Text(
                  tr('No buzzer during these hours.'),
                  style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                ),
                value: quiet,
                onChanged: (v) => setState(() => quiet = v),
              ),
              AnimatedSize(
                duration: const Duration(milliseconds: 250),
                curve: Curves.easeOutCubic,
                child:
                    quiet
                        ? Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: _timeBox(
                                  'From',
                                  quietStart,
                                  () => pickQuiet(true),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: _timeBox(
                                  'Until',
                                  quietEnd,
                                  () => pickQuiet(false),
                                ),
                              ),
                            ],
                          ),
                        )
                        : const SizedBox(width: double.infinity),
              ),
            ]),
            _section(4, 'About', [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  IconTile(Icons.health_and_safety_outlined),
                  SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      '${tr(medicalDisclaimer)} ${tr('MediCue reminds you and records your doses; '
                      'it does not diagnose or decide your treatment. In an emergency, '
                      'call your local emergency number.')}',
                      key: Key('settings-disclaimer'),
                      style: TextStyle(
                        fontSize: 12,
                        color: AppColors.textGrey,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ]),
            const SizedBox(height: 70),
          ],
        ],
      ),
    );
  }

  Widget _section(int index, String title, List<Widget> children) =>
      FadeSlideIn(
        index: index,
        child: Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(left: 4, bottom: 8),
                child: Text(
                  tr(title).toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12,
                    letterSpacing: 0.8,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textGrey,
                  ),
                ),
              ),
              CardBox(
                margin: EdgeInsets.zero,
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: children,
                ),
              ),
            ],
          ),
        ),
      );

  Widget _slider({
    required IconData icon,
    required String title,
    required String help,
    required int value,
    required int min,
    required int max,
    int? divisions,
    required String label,
    required ValueChanged<int> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconTile(icon),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.dark,
                    ),
                  ),
                  Text(
                    help,
                    style: const TextStyle(
                      fontSize: 12,
                      color: AppColors.textGrey,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 110),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: Text(
                  label,
                  key: ValueKey(label),
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                    fontSize: 15,
                  ),
                ),
              ),
            ),
          ],
        ),
        Slider(
          value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: divisions ?? (max - min),
          label: label,
          onChanged: (v) => onChanged(v.round()),
        ),
      ],
    );
  }

  Widget _timeBox(String label, TimeOfDay t, VoidCallback onTap) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(14),
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Row(
        children: [
          const Icon(Icons.schedule, color: AppColors.primary, size: 20),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(label),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textGrey,
                  ),
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    formatHhMm(_hhmm(t)),
                    style: const TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.dark,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
