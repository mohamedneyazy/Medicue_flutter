import 'dart:async';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../services/app_session.dart';
import '../widgets/common_widgets.dart';
import '../widgets/ui_helpers.dart';
import '../l10n/tr.dart';

/// How long "Resend code" stays disabled after a code was sent.
const resendCooldown = Duration(seconds: 30);

/// A user-facing message for errors of the password reset flow.
String passwordResetErrorMessage(Object error) {
  if (error is ApiException) {
    switch (error.code) {
      case 'INVALID_RESET_CODE':
        return tr('That code is wrong or has expired. Check the email, or tap "Resend code" for a new one.');
      case 'RATE_LIMITED':
        return tr('Too many attempts. Wait a minute and try again.');
    }
    return error.message;
  }
  return tr('Something went wrong. Try again.');
}

void _showResetError(BuildContext context, Object error) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(passwordResetErrorMessage(error)),
      backgroundColor: Colors.red.shade700,
    ),
  );
}

// =====================================================
// FORGOT PASSWORD PAGE
// =====================================================

/// Asks for the email and sends a reset code to it. Pops with the email once
/// the password was changed, so the login page can fill it in.
class ForgotPasswordPage extends StatefulWidget {
  final String? initialEmail;

  const ForgotPasswordPage({super.key, this.initialEmail});

  @override
  State<ForgotPasswordPage> createState() =>
      _ForgotPasswordPageState();
}

class _ForgotPasswordPageState
    extends State<ForgotPasswordPage> {
  final formKey = GlobalKey<FormState>();
  late final emailController = TextEditingController(text: widget.initialEmail);
  bool loading = false;

  @override
  void dispose() {
    emailController.dispose();
    super.dispose();
  }

  Future<void> sendCode() async {
    if (!formKey.currentState!.validate()) return;
    final email = emailController.text.trim();
    setState(() => loading = true);
    try {
      await session.api.forgotPassword(email);
      if (!mounted) return;
      final changed = await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => ResetPasswordPage(email: email)),
      );
      if (changed == true && mounted) Navigator.pop(context, email);
    } catch (e) {
      if (mounted) _showResetError(context, e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(25),
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(
                    Icons.arrow_back,
                    color: AppColors.dark,
                  ),
                ),

                const SizedBox(height: 25),

                const Center(
                  child: MediCueLogo(height: 110),
                ),

                const SizedBox(height: 30),

                const Center(
                  child: Icon(
                    Icons.lock_reset,
                    color: AppColors.primary,
                    size: 75,
                  ),
                ),

                const SizedBox(height: 20),

                Center(
                  child: Text(
                    tr('Forgot Password?'),
                    style: TextStyle(
                      color: AppColors.dark,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                Text(
                  tr('Enter your registered email address. '
                      'We will email you a 6-digit code to reset your password.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textGrey,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),

                const SizedBox(height: 35),

                const FieldLabel('Email Address'),

                const SizedBox(height: 10),

                CustomTextField(
                  hint: tr('Enter your email'),
                  icon: Icons.email_outlined,
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  validator: emailValidator,
                ),

                const SizedBox(height: 25),

                PrimaryButton(
                  text: tr('Send Code'),
                  onPressed: sendCode,
                  loading: loading,
                ),

                const SizedBox(height: 20),

                Center(
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: Text(
                      tr('Back to Login'),
                      style: TextStyle(
                        color: AppColors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// =====================================================
// RESET PASSWORD PAGE
// =====================================================

/// Enter the emailed code and a new password. Pops with true on success.
class ResetPasswordPage extends StatefulWidget {
  final String email;

  const ResetPasswordPage({
    super.key,
    required this.email,
  });

  @override
  State<ResetPasswordPage> createState() =>
      _ResetPasswordPageState();
}

class _ResetPasswordPageState
    extends State<ResetPasswordPage> {
  final formKey = GlobalKey<FormState>();

  final codeController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();

  bool hidePassword = true;
  bool hideConfirm = true;
  bool loading = false;
  bool resending = false;
  String? errorText;

  Timer? _cooldownTimer;
  int _cooldownLeft = 0;

  @override
  void initState() {
    super.initState();
    _startCooldown(); // a code was just sent by the previous page
  }

  @override
  void dispose() {
    _cooldownTimer?.cancel();
    codeController.dispose();
    passwordController.dispose();
    confirmController.dispose();
    super.dispose();
  }

  void _startCooldown() {
    _cooldownTimer?.cancel();
    setState(() => _cooldownLeft = resendCooldown.inSeconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _cooldownLeft--);
      if (_cooldownLeft <= 0) timer.cancel();
    });
  }

  Future<void> resendCode() async {
    setState(() => resending = true);
    try {
      await session.api.forgotPassword(widget.email);
      if (!mounted) return;
      setState(() => errorText = null);
      codeController.clear();
      _startCooldown();
      showInfo(context, 'A new code is on its way. Earlier codes no longer work.');
    } catch (e) {
      if (mounted) _showResetError(context, e);
    } finally {
      if (mounted) setState(() => resending = false);
    }
  }

  Future<void> resetPassword() async {
    setState(() => errorText = null);
    if (!formKey.currentState!.validate()) return;
    setState(() => loading = true);
    try {
      await session.api.resetPassword(
        email: widget.email,
        code: codeController.text.trim(),
        newPassword: passwordController.text,
      );
      if (!mounted) return;
      showInfo(context, tr('Password changed. Log in with your new password.'));
      Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      if (e is ApiException && e.code == 'INVALID_RESET_CODE') {
        setState(() => errorText = passwordResetErrorMessage(e));
      } else {
        _showResetError(context, e);
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canResend = _cooldownLeft <= 0 && !resending;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(25),
          child: Form(
            key: formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(
                    Icons.arrow_back,
                    color: AppColors.dark,
                  ),
                ),

                const SizedBox(height: 25),

                const Center(
                  child: MediCueLogo(height: 110),
                ),

                const SizedBox(height: 30),

                const Center(
                  child: Icon(
                    Icons.password,
                    color: AppColors.primary,
                    size: 75,
                  ),
                ),

                const SizedBox(height: 20),

                Center(
                  child: Text(
                    tr('Reset Password'),
                    style: TextStyle(
                      color: AppColors.dark,
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                Text(
                  tr('If this email has a MediCue account, we sent it a 6-digit code. '
                      'Enter the code and choose a new password.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textGrey,
                    fontSize: 14,
                    height: 1.5,
                  ),
                ),

                const SizedBox(height: 10),

                Center(
                  child: Text(
                    widget.email,
                    style: const TextStyle(
                      color: AppColors.primary,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),

                const SizedBox(height: 35),

                const FieldLabel('Reset Code'),

                const SizedBox(height: 10),

                CustomTextField(
                  hint: tr('6-digit code from the email'),
                  icon: Icons.pin_outlined,
                  controller: codeController,
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    if (!RegExp(r'^\d{6}$').hasMatch((value ?? '').trim())) {
                      return tr('Enter the 6-digit code from the email');
                    }
                    return null;
                  },
                ),

                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    onPressed: canResend ? resendCode : null,
                    child: Text(
                      _cooldownLeft > 0
                          ? tr('Resend code ({n}s)', {'n': _cooldownLeft})
                          : tr('Resend code'),
                      style: TextStyle(
                        color: canResend ? AppColors.primary : AppColors.textGrey,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),

                const FieldLabel('New Password'),

                const SizedBox(height: 10),

                CustomTextField(
                  hint: tr('Enter new password'),
                  icon: Icons.lock_outline,
                  controller: passwordController,
                  obscureText: hidePassword,
                  validator: passwordValidator,
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() {
                        hidePassword = !hidePassword;
                      });
                    },
                    icon: Icon(
                      hidePassword
                          ? Icons.visibility_off
                          : Icons.visibility,
                    ),
                  ),
                ),

                const SizedBox(height: 20),

                const FieldLabel('Confirm New Password'),

                const SizedBox(height: 10),

                CustomTextField(
                  hint: tr('Confirm new password'),
                  icon: Icons.lock_outline,
                  controller: confirmController,
                  obscureText: hideConfirm,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return tr('Please confirm your password');
                    }

                    if (value != passwordController.text) {
                      return tr('Passwords do not match');
                    }

                    return null;
                  },
                  suffixIcon: IconButton(
                    onPressed: () {
                      setState(() {
                        hideConfirm = !hideConfirm;
                      });
                    },
                    icon: Icon(
                      hideConfirm
                          ? Icons.visibility_off
                          : Icons.visibility,
                    ),
                  ),
                ),

                if (errorText != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    errorText!,
                    style: TextStyle(color: Colors.red.shade700, fontSize: 13),
                  ),
                ],

                const SizedBox(height: 30),

                PrimaryButton(
                  text: tr('Reset Password'),
                  onPressed: resetPassword,
                  loading: loading,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
