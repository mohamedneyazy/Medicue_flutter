
import 'package:flutter/material.dart';

import '../services/app_session.dart';
import '../widgets/common_widgets.dart';
import '../widgets/google_sign_in_button.dart';
import '../widgets/ui_helpers.dart';
import 'home_router.dart';
import 'register_page.dart';
import 'password_pages.dart';
import 'splash_page.dart';
import '../l10n/tr.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final formKey = GlobalKey<FormState>();

  final emailController = TextEditingController();
  final passwordController = TextEditingController();

  bool hidePassword = true;
  bool rememberMe = true;
  bool loading = false;

  @override
  void dispose() {
    emailController.dispose();
    passwordController.dispose();
    super.dispose();
  }

  Future<void> login() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => loading = true);
    try {
      final user = await session.login(
        emailController.text.trim(),
        passwordController.text,
        remember: rememberMe,
      );
      if (mounted) goHome(context, user);
    } catch (e) {
      if (mounted) showError(context, e);
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,

      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: 25,
            vertical: 20,
          ),

          child: Form(
            key: formKey,

            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [

                // Back Button

                IconButton(
                  onPressed: () {
                    if (Navigator.canPop(context)) {
                      Navigator.pop(context);
                    } else {
                      Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const SplashPage()));
                    }
                  },
                  icon: const Icon(
                    Icons.arrow_back_ios_new,
                    color: AppColors.dark,
                  ),
                ),

                const SizedBox(height: 15),

                // Logo

                const Center(
                  child: MediCueLogo(height: 105),
                ),

                const SizedBox(height: 25),

                // Title

                Center(
                  child: Text(
                    tr('Welcome Back'),
                    style: TextStyle(
                      fontSize: 27,
                      fontWeight: FontWeight.bold,
                      color: AppColors.dark,
                    ),
                  ),
                ),

                const SizedBox(height: 8),

                Center(
                  child: Text(
                    tr('Sign in to your account'),
                    style: TextStyle(
                      fontSize: 15,
                      color: AppColors.textGrey,
                    ),
                  ),
                ),

                const SizedBox(height: 35),

                // Email

                const FieldLabel('Email Address'),

                const SizedBox(height: 9),

                CustomTextField(
                  hint: tr('Enter your email'),
                  icon: Icons.email_outlined,
                  controller: emailController,
                  keyboardType: TextInputType.emailAddress,
                  validator: emailValidator,
                ),

                const SizedBox(height: 20),

                // Password

                const FieldLabel('Password'),

                const SizedBox(height: 9),

                CustomTextField(
                  hint: tr('Enter your password'),
                  icon: Icons.lock_outline,
                  controller: passwordController,
                  obscureText: hidePassword,
                  validator: (value) {
                    if (value == null || value.isEmpty) {
                      return tr('Please enter your password');
                    }

                    if (value.length < 6) {
                      return tr('Password must be at least 6 characters');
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
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      color: AppColors.textGrey,
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                // Remember Me and Forgot Password

                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [

                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Checkbox(
                          value: rememberMe,
                          activeColor: AppColors.primary,
                          onChanged: (value) {
                            setState(() {
                              rememberMe = value ?? false;
                            });
                          },
                        ),

                        Text(
                          tr('Remember me'),
                          style: TextStyle(
                            fontSize: 13,
                            color: AppColors.textGrey,
                          ),
                        ),
                      ],
                    ),

                    TextButton(
                      onPressed: () async {
                        // Pops with the email once the password was reset.
                        final email = await Navigator.push<String>(
                          context,
                          MaterialPageRoute(
                            builder: (context) => ForgotPasswordPage(
                              initialEmail: emailController.text.trim(),
                            ),
                          ),
                        );
                        if (email != null && mounted) {
                          emailController.text = email;
                          passwordController.clear();
                        }
                      },
                      child: Text(
                        tr('Forgot password?'),
                        style: TextStyle(
                          color: AppColors.primary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // Login Button

                PrimaryButton(
                  text: tr('Log In'),
                  onPressed: login,
                  loading: loading,
                ),

                const SizedBox(height: 27),

                // Divider

                Row(
                  children: [
                    const Expanded(
                      child: Divider(color: AppColors.border),
                    ),

                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 15),
                      child: Text(
                        tr('or'),
                        style: TextStyle(
                          color: AppColors.textGrey,
                          fontSize: 13,
                        ),
                      ),
                    ),

                    const Expanded(
                      child: Divider(color: AppColors.border),
                    ),
                  ],
                ),

                const SizedBox(height: 20),

                // Google Button

                GoogleSignInButton(remember: rememberMe),

                const SizedBox(height: 25),

                // Create Account

                Center(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        tr("Don't have an account? "),
                        style: TextStyle(
                          color: AppColors.textGrey,
                          fontSize: 13,
                        ),
                      ),

                      GestureDetector(
                        onTap: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (context) => const RegisterPage(),
                            ),
                          );
                        },
                        child: Text(
                          tr('Create Account'),
                          style: TextStyle(
                            color: AppColors.primary,
                            fontSize: 13,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
