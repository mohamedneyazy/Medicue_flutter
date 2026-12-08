import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../pages/home_router.dart';
import '../services/app_session.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';

/// "Continue with Google" for the login and register pages.
///
/// Opens Google's account picker and signs in with POST /auth/google. The
/// first time, the server needs a role and consent, so a sheet asks for them
/// and the same Google token is sent again.
class GoogleSignInButton extends StatefulWidget {
  /// Keep the user signed in after the app closes (the login page's
  /// "Remember me").
  final bool remember;

  /// What to do once signed in; defaults to opening the user's home screen.
  final void Function(BuildContext context, AppUser user) onSignedIn;

  const GoogleSignInButton({super.key, this.remember = true, this.onSignedIn = goHome});

  @override
  State<GoogleSignInButton> createState() => _GoogleSignInButtonState();
}

class _GoogleSignInButtonState extends State<GoogleSignInButton> {
  bool loading = false;

  Future<void> _signIn() async {
    final google = session.google;
    if (google == null) return;
    setState(() => loading = true);
    try {
      final token = await google.idToken();
      if (token == null || !mounted) return; // closed the picker
      AppUser user;
      try {
        user = await session.loginWithGoogle(token, remember: widget.remember);
      } on ApiException catch (e) {
        if (e.code != 'GOOGLE_SIGNUP_REQUIRED' || !mounted) rethrow;
        setState(() => loading = false); // no spinner behind the sheet
        final role = await showGoogleSignupSheet(context);
        if (role == null || !mounted) {
          await google.signOut(); // so the next tap offers the account picker again
          return;
        }
        setState(() => loading = true);
        user = await session.loginWithGoogle(token, role: role, consent: true, remember: widget.remember);
      }
      if (mounted) widget.onSignedIn(context, user);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: double.infinity,
      height: 53,
      child: OutlinedButton.icon(
        onPressed: loading ? null : _signIn,
        icon: loading
            ? const SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
              )
            : const Icon(Icons.g_mobiledata, size: 30, color: AppColors.dark),
        label: const Text(
          'Continue with Google',
          style: TextStyle(color: AppColors.dark, fontSize: 14, fontWeight: FontWeight.w600),
        ),
        style: OutlinedButton.styleFrom(
          side: const BorderSide(color: AppColors.border),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }
}

/// Asks someone new to MediCue for their role and consent. Returns
/// [UserRole.patient] or [UserRole.caregiver], or null if they backed out.
Future<int?> showGoogleSignupSheet(BuildContext context) {
  return showModalBottomSheet<int>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => const _GoogleSignupSheet(),
  );
}

class _GoogleSignupSheet extends StatefulWidget {
  const _GoogleSignupSheet();

  @override
  State<_GoogleSignupSheet> createState() => _GoogleSignupSheetState();
}

class _GoogleSignupSheetState extends State<_GoogleSignupSheet> {
  int role = UserRole.patient;
  bool consent = false;
  bool askedWithoutConsent = false;

  Widget _roleCard(int value, String title, IconData icon, String description) {
    final selected = role == value;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() => role = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 8),
          decoration: BoxDecoration(
            color: selected ? AppColors.lightBlue : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? AppColors.primary : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(icon, color: AppColors.primary, size: 30),
              const SizedBox(height: 6),
              Text(title,
                  style: const TextStyle(color: AppColors.dark, fontWeight: FontWeight.bold, fontSize: 14)),
              const SizedBox(height: 4),
              Text(description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textGrey, fontSize: 11)),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Finish creating your account',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
            ),
            const SizedBox(height: 6),
            const Text(
              'This is your first time here with this Google account.',
              style: TextStyle(fontSize: 13, color: AppColors.textGrey),
            ),
            const SizedBox(height: 18),
            const FieldLabel('Choose your role'),
            const SizedBox(height: 10),
            Row(
              children: [
                _roleCard(UserRole.patient, 'Patient', Icons.person_outline, 'Manage your medicines'),
                const SizedBox(width: 12),
                _roleCard(UserRole.caregiver, 'Caregiver', Icons.people_outline, 'Monitor connected patients'),
              ],
            ),
            const SizedBox(height: 14),
            // Consent (required by the backend: Egypt's Law 151/2020); same wording as the register page.
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  value: consent,
                  activeColor: AppColors.primary,
                  onChanged: (value) => setState(() {
                    consent = value ?? false;
                    if (consent) askedWithoutConsent = false;
                  }),
                ),
                const Expanded(
                  child: Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'I agree that MediCue stores my medicine and dose data to send '
                      'reminders. MediCue gives information only and does not replace '
                      'a doctor or pharmacist.',
                      style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                    ),
                  ),
                ),
              ],
            ),
            if (askedWithoutConsent)
              Padding(
                padding: const EdgeInsets.only(left: 12, top: 4),
                child: Text(
                  'Please accept to create your account.',
                  style: TextStyle(fontSize: 12, color: Colors.red.shade700),
                ),
              ),
            const SizedBox(height: 14),
            PrimaryButton(
              text: 'Create Account',
              onPressed: () {
                if (!consent) {
                  setState(() => askedWithoutConsent = true);
                  return;
                }
                Navigator.pop(context, role);
              },
            ),
          ],
        ),
      ),
    );
  }
}
