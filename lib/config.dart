import 'package:flutter/foundation.dart';

/// Where the MediCue backend lives.
///
/// Override at build/run time:
///   flutter run --dart-define=API_BASE_URL=http://192.168.1.20:8000/api/v1
///
/// Defaults: the Android emulator reaches the host machine at 10.0.2.2;
/// web, desktop and the iOS simulator use localhost.
class AppConfig {
  static const String _fromEnv = String.fromEnvironment('API_BASE_URL');

  static String get apiBaseUrl {
    if (_fromEnv.isNotEmpty) return _fromEnv;
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      return 'http://10.0.2.2:8000/api/v1';
    }
    return 'http://127.0.0.1:8000/api/v1';
  }

  /// Whether this is a release for phones with an address that isn't https. Such an app would send
  /// passwords and medicines unencrypted: Android's own block of plain http doesn't cover Dart's
  /// connections. The laptop build (docs/LAPTOP_SERVER.md) is a profile build, not a release.
  static bool isInsecureRelease({
    bool release = kReleaseMode,
    bool web = kIsWeb,
    String? address,
  }) {
    final phone = !web &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    return release && phone && Uri.tryParse(address ?? apiBaseUrl)?.scheme != 'https';
  }

  /// The Web OAuth client ID of the Google Cloud project (medicue-dbcc1).
  /// It is public, not a secret; the backend must list the same ID in
  /// GOOGLE_CLIENT_IDS. Override with --dart-define=GOOGLE_WEB_CLIENT_ID=...
  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
    defaultValue: '935235117920-6obmo98nrrjb0l3vop1485dlkclqspuh.apps.googleusercontent.com',
  );
}
