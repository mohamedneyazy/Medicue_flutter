import 'package:flutter/material.dart';

import 'models/models.dart';
import 'pages/home_router.dart';
import 'pages/login_page.dart';
import 'pages/splash_page.dart';
import 'services/app_session.dart';
import 'widgets/common_widgets.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  session = AppSession.live();
  runApp(const DoseIQApp());
}

class DoseIQApp extends StatefulWidget {
  const DoseIQApp({super.key});

  @override
  State<DoseIQApp> createState() => _DoseIQAppState();
}

class _DoseIQAppState extends State<DoseIQApp> {
  @override
  void initState() {
    super.initState();
    // Log out, or a refresh token that expired: back to the login screen.
    session.onLoggedOut = () {
      session.navigatorKey.currentState?.pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    };
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: session.navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'MediCue',
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: Colors.white,
        colorScheme: ColorScheme.fromSeed(
          seedColor: AppColors.primary,
        ),
      ),
      home: const StartupGate(),
    );
  }
}

/// Signs back in with the saved refresh token, or shows the splash screen.
class StartupGate extends StatefulWidget {
  const StartupGate({super.key});

  @override
  State<StartupGate> createState() => _StartupGateState();
}

class _StartupGateState extends State<StartupGate> {
  late final Future<AppUser?> _restoring = session.restore();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppUser?>(
      future: _restoring,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            backgroundColor: AppColors.background,
            body: Center(child: CircularProgressIndicator(color: AppColors.primary)),
          );
        }
        final user = snapshot.data;
        return user == null ? const SplashPage() : homeFor(user);
      },
    );
  }
}
