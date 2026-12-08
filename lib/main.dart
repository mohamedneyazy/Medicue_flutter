import 'package:flutter/material.dart';

import 'models/models.dart';
import 'pages/home_router.dart';
import 'pages/login_page.dart';
import 'pages/notifications_page.dart';
import 'pages/splash_page.dart';
import 'services/app_session.dart';
import 'widgets/common_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  session = AppSession.live();
  try {
    // Before restoring the session, so a push that launched the app is not lost.
    await session.push?.init().timeout(const Duration(seconds: 5));
  } catch (_) {
    // Firebase slow or broken: start without waiting (init finishes on its own).
  }
  runApp(const DoseIQApp());
}

class DoseIQApp extends StatefulWidget {
  const DoseIQApp({super.key});

  @override
  State<DoseIQApp> createState() => _DoseIQAppState();
}

class _DoseIQAppState extends State<DoseIQApp> with WidgetsBindingObserver {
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
    // A tapped push: show the alert feed on top of the home screen (only one).
    session.push?.onOpen = (_) {
      final navigator = session.navigatorKey.currentState;
      if (navigator == null) return;
      navigator.popUntil((route) => route.isFirst);
      navigator.push(MaterialPageRoute(builder: (_) => const NotificationsPage()));
    };
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Re-register now and then, so the server keeps this phone while the app stays open for days.
    if (state == AppLifecycleState.resumed) session.push?.onResumed();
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

/// Shows the splash screen while signing back in with the saved refresh
/// token, then opens the home page (or keeps the splash if signed out).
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
        // The splash shows while the saved session is checked, so the app
        // opens straight into it; the button appears once we know the user
        // is signed out.
        if (snapshot.connectionState != ConnectionState.done) {
          return const SplashPage(showActions: false);
        }
        final user = snapshot.data;
        if (user == null) return const SplashPage();
        openPendingPushAfterFrame();
        return homeFor(user);
      },
    );
  }
}
