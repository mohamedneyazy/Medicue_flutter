import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../models/models.dart';
import '../pages/home_router.dart';
import '../pages/password_pages.dart';
import '../services/app_session.dart';
import '../l10n/tr.dart';
import 'common_widgets.dart';
import 'ui_helpers.dart';

/// "Continue with Google" for the login and register pages.
///
/// Opens Google's account picker and signs in with POST /auth/google. The
/// first time, the server needs a role and consent, so a sheet asks for them
/// and the same Google token is sent again. If a MediCue account with a
/// password already uses the Google email, a dialog asks for that password
/// once, to link the two.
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
        if (!mounted) rethrow;
        if (e.code == 'GOOGLE_SIGNUP_REQUIRED') {
          setState(() => loading = false); // no spinner behind the sheet
          final role = await showGoogleSignupSheet(context);
          if (role == null || !mounted) {
            await google.signOut(); // so the next tap offers the account picker again
            return;
          }
          setState(() => loading = true);
          user = await session.loginWithGoogle(
            token,
            role: role,
            consent: true,
            remember: widget.remember,
          );
        } else if (e.code == 'GOOGLE_LINK_NEEDS_PASSWORD') {
          setState(() => loading = false);
          final linked = await showGoogleLinkDialog(
            context,
            (password) =>
                session.loginWithGoogle(token, password: password, remember: widget.remember),
          );
          if (linked == null || !mounted) {
            await google.signOut();
            return;
          }
          user = linked;
        } else {
          rethrow;
        }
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
        icon:
            loading
                ? const SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5, color: AppColors.primary),
                )
                : const Icon(Icons.g_mobiledata, size: 30, color: AppColors.dark),
        label: Text(
          tr('Continue with Google'),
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

/// Asks for the password of the MediCue account that already uses the Google
/// email, and links the two with [link]. Returns the signed-in user, or null
/// if the user cancelled or went to reset their password.
Future<AppUser?> showGoogleLinkDialog(
  BuildContext context,
  Future<AppUser> Function(String password) link,
) {
  return showDialog<AppUser>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _GoogleLinkDialog(link: link),
  );
}

class _GoogleLinkDialog extends StatefulWidget {
  final Future<AppUser> Function(String password) link;

  const _GoogleLinkDialog({required this.link});

  @override
  State<_GoogleLinkDialog> createState() => _GoogleLinkDialogState();
}

class _GoogleLinkDialogState extends State<_GoogleLinkDialog> {
  final password = TextEditingController();
  bool busy = false;
  bool hidden = true;
  String? error;

  @override
  void dispose() {
    password.dispose();
    super.dispose();
  }

  Future<void> _link() async {
    if (password.text.isEmpty) {
      setState(() => error = tr('Enter your MediCue password.'));
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final user = await widget.link(password.text);
      if (mounted) Navigator.of(context).pop(user);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error =
            e.code == 'BAD_CREDENTIALS' ? tr('Wrong password. Try again, or reset it.') : e.message;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          busy = false;
          error = tr('Something went wrong. Try again.');
        });
      }
    }
  }

  void _forgot() {
    final navigator = Navigator.of(context);
    navigator.pop();
    navigator.push(MaterialPageRoute(builder: (_) => const ForgotPasswordPage()));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(tr('Link your Google account')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr(
              'You already have a MediCue account with this email. Enter its password once to link '
              'Google to it. After that, Continue with Google signs you straight in.',
            ),
            style: TextStyle(color: AppColors.textGrey, fontSize: 13),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: password,
            obscureText: hidden,
            autofocus: true,
            enabled: !busy,
            onSubmitted: (_) => _link(),
            decoration: InputDecoration(
              labelText: tr('MediCue password'),
              errorText: error,
              suffixIcon: IconButton(
                tooltip: hidden ? tr('Show password') : tr('Hide password'),
                icon: Icon(hidden ? Icons.visibility_off : Icons.visibility),
                onPressed: () => setState(() => hidden = !hidden),
              ),
            ),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: busy ? null : _forgot,
              child: Text(tr('Forgot password?')),
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: busy ? null : () => Navigator.of(context).pop(),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          onPressed: busy ? null : _link,
          child:
              busy
                  ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                  : Text(tr('Link')),
        ),
      ],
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
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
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
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.dark,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                description,
                textAlign: TextAlign.center,
                style: const TextStyle(color: AppColors.textGrey, fontSize: 11),
              ),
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
            Text(
              tr('Finish creating your account'),
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
            ),
            const SizedBox(height: 6),
            Text(
              tr('This is your first time here with this Google account.'),
              style: TextStyle(fontSize: 13, color: AppColors.textGrey),
            ),
            const SizedBox(height: 18),
            FieldLabel(tr('Choose your role')),
            const SizedBox(height: 10),
            Row(
              children: [
                _roleCard(
                  UserRole.patient,
                  tr('Patient'),
                  Icons.person_outline,
                  tr('Manage your medicines'),
                ),
                const SizedBox(width: 12),
                _roleCard(
                  UserRole.caregiver,
                  tr('Caregiver'),
                  Icons.people_outline,
                  tr('Monitor connected patients'),
                ),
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
                  onChanged:
                      (value) => setState(() {
                        consent = value ?? false;
                        if (consent) askedWithoutConsent = false;
                      }),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      tr(
                        'I agree that MediCue stores my medicine and dose data to send '
                        'reminders. MediCue gives information only and does not replace '
                        'a doctor or pharmacist.',
                      ),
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
                  tr('Please accept to create your account.'),
                  style: TextStyle(fontSize: 12, color: Colors.red.shade700),
                ),
              ),
            const SizedBox(height: 14),
            PrimaryButton(
              text: tr('Create Account'),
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
