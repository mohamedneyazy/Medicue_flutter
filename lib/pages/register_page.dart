import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/app_session.dart';
import '../widgets/common_widgets.dart';
import '../widgets/google_sign_in_button.dart';
import '../widgets/ui_helpers.dart';
import 'home_router.dart';
import 'login_page.dart';
import '../l10n/tr.dart';

class RegisterPage extends StatefulWidget {
  const RegisterPage({super.key});

  @override
  State<RegisterPage> createState() => _RegisterPageState();
}

class _RegisterPageState extends State<RegisterPage> {
  final formKey = GlobalKey<FormState>();

  final nameController = TextEditingController();
  final emailController = TextEditingController();
  final passwordController = TextEditingController();
  final confirmController = TextEditingController();

  String? selectedRole;

  bool hidePassword = true;
  bool hideConfirm = true;
  bool consent = false;
  bool loading = false;

  @override
  void dispose() {
    nameController.dispose();
    emailController.dispose();
    passwordController.dispose();
    confirmController.dispose();
    super.dispose();
  }

  Future<void> register() async {
    if (selectedRole == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr('Please choose Patient or Caregiver'),
          ),
        ),
      );
      return;
    }

    if (!formKey.currentState!.validate()) return;

    if (!consent) {
      showInfo(context, tr('Please accept how MediCue stores your health data.'));
      return;
    }

    setState(() => loading = true);
    try {
      final user = await session.register(
        email: emailController.text.trim(),
        password: passwordController.text,
        fullName: nameController.text.trim(),
        role: selectedRole == 'Caregiver' ? UserRole.caregiver : UserRole.patient,
      );
      if (mounted) goHome(context, user);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  // ROLE CARD

  Widget roleCard(
      String role,
      IconData icon,
      String description,
      ) {
    bool selected = selectedRole == role;

    return Expanded(
      child: GestureDetector(
        onTap: () {
          setState(() {
            selectedRole = role;
          });
        },
        child: Container(
          padding: const EdgeInsets.symmetric(
            vertical: 18,
            horizontal: 8,
          ),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.lightBlue
                : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? AppColors.primary
                  : AppColors.border,
              width: selected ? 2 : 1,
            ),
          ),
          child: Column(
            children: [
              Icon(
                icon,
                color: AppColors.primary,
                size: 32,
              ),

              const SizedBox(height: 8),

              Text(
                tr(role),
                style: const TextStyle(
                  color: AppColors.dark,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),

              const SizedBox(height: 5),

              Text(
                tr(description),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: 10,
                  color: AppColors.textGrey,
                ),
              ),

              const SizedBox(height: 8),

              Icon(
                selected
                    ? Icons.check_circle
                    : Icons.circle_outlined,
                color: selected
                    ? AppColors.primary
                    : AppColors.textGrey,
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: 25,
            vertical: 15,
          ),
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

                const Center(
                  child: MediCueLogo(height: 85),
                ),

                const SizedBox(height: 10),

                Text(
                  tr('Create Account'),
                  style: TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                    color: AppColors.dark,
                  ),
                ),

                const SizedBox(height: 5),

                Text(
                  tr('Join MediCue and take control of your health.'),
                  style: TextStyle(
                    color: AppColors.textGrey,
                    fontSize: 13,
                  ),
                ),

                const SizedBox(height: 22),

                const FieldLabel('Choose your role'),

                const SizedBox(height: 10),

                Row(
                  children: [
                    roleCard(
                      'Patient',
                      Icons.person_outline,
                      'Manage your medicines',
                    ),

                    const SizedBox(width: 12),

                    roleCard(
                      'Caregiver',
                      Icons.people_outline,
                      'Monitor connected patients',
                    ),
                  ],
                ),

                const SizedBox(height: 22),

                const FieldLabel('Full Name'),

                const SizedBox(height: 8),

                CustomTextField(
                  hint: tr('Enter your full name'),
                  icon: Icons.person_outline,
                  controller: nameController,
                  validator: (value) {
                    if (value == null ||
                        value.trim().isEmpty) {
                      return tr('Please enter your name');
                    }
                    return null;
                  },
                ),

                const SizedBox(height: 17),

                const FieldLabel('Email Address'),

                const SizedBox(height: 8),

                CustomTextField(
                  hint: tr('Enter your email'),
                  icon: Icons.email_outlined,
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  validator: emailValidator,
                ),

                const SizedBox(height: 17),

                const FieldLabel('Password'),

                const SizedBox(height: 8),

                CustomTextField(
                  hint: tr('Create a password'),
                  icon: Icons.lock_outline,
                  controller: passwordController,
                  obscureText: hidePassword,
                  validator: (value) {
                    if (value == null || value.length < 8) {
                      return tr('Password must be at least 8 characters');
                    }
                    return null;
                  },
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
                      color: AppColors.textGrey,
                    ),
                  ),
                ),

                const SizedBox(height: 17),

                const FieldLabel('Confirm Password'),

                const SizedBox(height: 8),

                CustomTextField(
                  hint: tr('Confirm your password'),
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
                      color: AppColors.textGrey,
                    ),
                  ),
                ),

                const SizedBox(height: 14),

                // Consent (required by the backend: Egypt's Law 151/2020)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Checkbox(
                      value: consent,
                      activeColor: AppColors.primary,
                      onChanged: (value) => setState(() => consent = value ?? false),
                    ),
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(top: 12),
                        child: Text(
                          tr('I agree that MediCue stores my medicine and dose data to send '
                          'reminders. MediCue gives information only and does not replace '
                          'a doctor or pharmacist.'),
                          style: TextStyle(fontSize: 12, color: AppColors.textGrey),
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 14),

                PrimaryButton(
                  text: tr('Create Account'),
                  onPressed: register,
                  loading: loading,
                ),

                const SizedBox(height: 18),

                Row(
                  children: [
                    Expanded(child: Divider(color: AppColors.border)),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 15),
                      child: Text(tr('or'), style: TextStyle(color: AppColors.textGrey, fontSize: 13)),
                    ),
                    Expanded(child: Divider(color: AppColors.border)),
                  ],
                ),

                const SizedBox(height: 18),

                const GoogleSignInButton(),

                const SizedBox(height: 10),

                Wrap(
                  alignment: WrapAlignment.center,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      tr('Already have an account?'),
                      style: TextStyle(
                        color: AppColors.dark,
                        fontSize: 13,
                      ),
                    ),

                    TextButton(
                      onPressed: () => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const LoginPage())),
                      child: Text(
                        tr('Log In'),
                        style: TextStyle(
                          color: AppColors.primary,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}