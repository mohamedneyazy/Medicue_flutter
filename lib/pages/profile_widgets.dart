import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../widgets/animations.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

// Pieces shared by the patient's and the caregiver's profile pages.

/// Avatar with initials, name, a subtitle and a row of small stats.
class ProfileHeader extends StatelessWidget {
  final String name;
  final String subtitle;
  final List<(String, String)> stats;

  const ProfileHeader({
    super.key,
    required this.name,
    required this.subtitle,
    this.stats = const [],
  });

  String get initials {
    final parts = name.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
    if (parts.isEmpty) return '?';
    return (parts.first[0] + (parts.length > 1 ? parts.last[0] : '')).toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    return FadeSlideIn(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [AppColors.primary, Color(0xFF087F91)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(24),
          boxShadow: [
            BoxShadow(
              color: AppColors.primary.withValues(alpha: 0.22),
              blurRadius: 18,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Column(
          children: [
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0.5, end: 1),
              duration: const Duration(milliseconds: 800),
              curve: Curves.elasticOut,
              builder: (context, s, child) => Transform.scale(scale: s, child: child),
              child: Container(
                width: 84,
                height: 84,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white,
                  border: Border.all(color: Colors.white.withValues(alpha: 0.5), width: 4),
                ),
                alignment: Alignment.center,
                child: Text(
                  initials,
                  style: const TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.bold,
                    color: AppColors.primary,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              name,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 13),
            ),
            if (stats.isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  children: [
                    for (final (label, value) in stats)
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              value,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 17,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              tr(label),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 11,
                              ),
                            ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A row in the profile list.
class ProfileOption extends StatelessWidget {
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final Color color;
  final String? subtitle;

  const ProfileOption(
    this.icon,
    this.title,
    this.onTap, {
    super.key,
    this.color = AppColors.primary,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Pressable(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Ink(
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, color: color, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        tr(title),
                        style: TextStyle(
                          color: color == AppColors.primary ? AppColors.dark : color,
                          fontWeight: FontWeight.w600,
                          fontSize: 14,
                        ),
                      ),
                      if (subtitle != null)
                        Text(
                          tr(subtitle!),
                          style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                    ],
                  ),
                ),
                const Icon(Icons.arrow_forward_ios, size: 14, color: AppColors.textGrey),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Name and phone number. Saves through PATCH /users/me.
Future<void> showPersonalInfoSheet(BuildContext context) async {
  final user = session.user;
  if (user == null) return;
  final saved = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _PersonalInfoSheet(),
  );
  if (saved == true && context.mounted) showInfo(context, tr('Profile updated.'));
}

class _PersonalInfoSheet extends StatefulWidget {
  const _PersonalInfoSheet();

  @override
  State<_PersonalInfoSheet> createState() => _PersonalInfoSheetState();
}

class _PersonalInfoSheetState extends State<_PersonalInfoSheet> {
  final formKey = GlobalKey<FormState>();
  late final name = TextEditingController(text: session.user?.fullName ?? '');
  late final phone = TextEditingController(text: session.user?.phoneNumber ?? '');
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final p = phone.text.trim();
      final user = await session.api.updateMe(
        fullName: name.text.trim(),
        phoneNumber: p.isEmpty ? null : p,
      );
      session.updateUser(user);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(22, 0, 22, 22 + MediaQuery.of(context).viewInsets.bottom),
      child: Form(
        key: formKey,
        // Scrolls, or the keyboard pushes Save off the bottom and the edit
        // cannot be saved at all: worst at the larger text sizes, which are
        // exactly the ones a patient who needs them is using.
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr('Personal information'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
            ),
            const SizedBox(height: 4),
            Text(
              session.user?.email ?? '',
              style: const TextStyle(color: AppColors.textGrey, fontSize: 13),
            ),
            const SizedBox(height: 18),
            TextFormField(
              controller: name,
              maxLength: 120,
              decoration: InputDecoration(
                labelText: tr('Full name'),
                prefixIcon: Icon(Icons.person_outline, color: AppColors.primary),
              ),
              validator: (v) => v == null || v.trim().isEmpty ? tr('Please enter your name') : null,
            ),
            const SizedBox(height: 6),
            TextFormField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: tr('Phone number (optional)'),
                hintText: '+201001234567',
                prefixIcon: Icon(Icons.phone_outlined, color: AppColors.primary),
              ),
              validator: (v) {
                final t = v?.trim() ?? '';
                if (t.isEmpty) return null;
                return RegExp(r'^\+?[0-9]{7,15}$').hasMatch(t)
                    ? null
                    : tr('Use digits only, 7 to 15, with an optional +');
              },
            ),
            const SizedBox(height: 20),
            PrimaryButton(text: tr('Save'), onPressed: save, loading: saving),
          ],
          ),
        ),
      ),
    );
  }
}

/// Log out and delete account, at the bottom of a profile page.
class AccountActions extends StatelessWidget {
  const AccountActions({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ProfileOption(Icons.logout, 'Log out', () => session.logout()),
        const SizedBox(height: 6),
        TextButton.icon(
          onPressed: () => confirmDeleteAccount(context),
          style: TextButton.styleFrom(foregroundColor: Colors.red.shade600),
          icon: const Icon(Icons.delete_forever_outlined, size: 20),
          label: Text(tr('Delete my account')),
        ),
      ],
    );
  }
}

/// Explains what deleting removes, asks the user to type DELETE, then
/// deletes the account and returns to the login screen.
Future<void> confirmDeleteAccount(BuildContext context) async {
  final isCaregiver = session.user?.isCaregiver ?? false;
  final controller = TextEditingController();
  final confirmed = await showDialog<bool>(
    context: context,
    builder:
        (ctx) => StatefulBuilder(
          builder:
              (ctx, setDialog) => AlertDialog(
                icon: Icon(Icons.warning_amber_rounded, color: Colors.red.shade600, size: 38),
                title: Text(tr('Delete your account?')),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isCaregiver
                            ? tr('Your account and your links to patients are deleted. '
                                'This cannot be undone.')
                            : tr('Your account and all of its data are deleted: medicines, schedules, '
                                'dose history, bottle photos and caregiver links. Your bottles are '
                                'unpaired. This cannot be undone.'),
                        style: const TextStyle(height: 1.4),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        tr('Type DELETE to confirm.'),
                        style: TextStyle(fontWeight: FontWeight.w600, color: AppColors.dark),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: controller,
                        autofocus: true,
                        textCapitalization: TextCapitalization.characters,
                        onChanged: (_) => setDialog(() {}),
                        decoration: InputDecoration(hintText: tr('DELETE')),
                      ),
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: Text(tr('Cancel')),
                  ),
                  FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: Colors.red.shade600),
                    onPressed:
                        controller.text.trim().toUpperCase() == 'DELETE'
                            ? () => Navigator.pop(ctx, true)
                            : null,
                    child: Text(tr('Delete forever')),
                  ),
                ],
              ),
        ),
  );
  if (confirmed != true || !context.mounted) return;

  final navigator = Navigator.of(context, rootNavigator: true);
  final waiting = DialogRoute<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator(color: Colors.white)),
  );
  navigator.push(waiting);
  try {
    await session.deleteAccount(); // returns to the login screen
  } catch (e) {
    // Whatever went wrong, close the waiting circle: it can't be closed by hand. Only the circle: if
    // the session ended, the login page has already replaced it.
    if (context.mounted && waiting.isActive) {
      navigator.removeRoute(waiting);
      showError(context, e);
    }
  }
}
