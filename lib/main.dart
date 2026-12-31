import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'config.dart';
import 'l10n/tr.dart';
import 'models/models.dart';
import 'pages/home_router.dart';
import 'pages/login_page.dart';
import 'pages/notifications_page.dart';
import 'pages/splash_page.dart';
import 'services/app_prefs.dart';
import 'services/app_session.dart';
import 'theme/app_theme.dart';
import 'widgets/common_widgets.dart';

Future<void> main() => startApp();

/// [main]; tests can start it as a release build.
@visibleForTesting
Future<void> startApp({bool release = kReleaseMode}) async {
  WidgetsFlutterBinding.ensureInitialized();
  await appPrefs.load();
  if (AppConfig.isInsecureRelease(release: release)) return runApp(const WrongBuildApp());
  session = AppSession.live();
  try {
    // Before restoring the session, so a push that launched the app is not lost.
    await session.push?.init().timeout(const Duration(seconds: 5));
  } catch (_) {
    // Firebase slow or broken: start without waiting (init finishes on its own).
  }
  runApp(const MediCueApp());
}

/// The app's languages.
const supportedLocales = [Locale('en'), Locale('ar')];

/// Puts the app's text size on top of the phone's own setting.
Widget withAppTextScale(BuildContext context, Widget? child) {
  final media = MediaQuery.of(context);
  final scale = appPrefs.textScale;
  return MediaQuery(
    data:
        scale == 1.0
            ? media
            : media.copyWith(
              textScaler: TextScaler.linear(
                (media.textScaler.scale(14) / 14 * scale).clamp(1.0, 2.0),
              ),
            ),
    child: child ?? const SizedBox.shrink(),
  );
}

/// All that a release build with an http address shows: it must not send anything.
class WrongBuildApp extends StatelessWidget {
  const WrongBuildApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: 'MediCue',
        theme: buildAppTheme(),
        locale: appPrefs.locale,
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: withAppTextScale,
        home: Scaffold(
          backgroundColor: AppColors.background,
          body: SafeArea(
            child: Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  children: [
                    const Icon(Icons.no_encryption_outlined, size: 56, color: AppColors.primary),
                    const SizedBox(height: 16),
                    Text(
                      tr('This app can\'t be used'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.bold, color: AppColors.dark),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      tr('It was built with a server address that is not secure, so your data would '
                          'not be protected. Please ask the MediCue team for the right app. Its '
                          'server address starts with https.'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 16, height: 1.45, color: AppColors.dark),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class MediCueApp extends StatefulWidget {
  const MediCueApp({super.key});

  @override
  State<MediCueApp> createState() => _MediCueAppState();
}

class _MediCueAppState extends State<MediCueApp> with WidgetsBindingObserver {
  String _language = appPrefs.language;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    appPrefs.addListener(_prefsChanged);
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
  }

  @override
  void dispose() {
    appPrefs.removeListener(_prefsChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Back in front: re-register the phone for pushes now and then (so the server keeps it while the app
  /// stays open for days), and plan the reminders again (they cover the next 7 days).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      session.push?.onResumed();
      session.syncReminders();
    }
  }

  void _prefsChanged() {
    final languageChanged = _language != appPrefs.language;
    _language = appPrefs.language;
    setState(() {});
    if (languageChanged) {
      // Texts come from tr(), which no widget listens to: rebuild everything,
      // and schedule the reminders again in the new language.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        void rebuild(Element element) {
          element.markNeedsBuild();
          element.visitChildren(rebuild);
        }

        final root = session.navigatorKey.currentContext;
        if (root is Element) {
          root.markNeedsBuild();
          root.visitChildren(rebuild);
        }
      });
      session.syncReminders();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      navigatorKey: session.navigatorKey,
      debugShowCheckedModeBanner: false,
      title: 'MediCue',
      theme: buildAppTheme(),
      locale: appPrefs.locale,
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: withAppTextScale,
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
