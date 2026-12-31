import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/config.dart';
import 'package:mediguard/main.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Android's own block of plain http doesn't cover Dart, so the app has to refuse it itself.
void main() {
  test('only a release for phones needs https', () {
    bool stops(String address, {bool release = true, bool web = false}) =>
        AppConfig.isInsecureRelease(address: address, release: release, web: web);
    expect(stops('http://192.168.137.1:8000/api/v1'), isTrue);
    expect(stops('HTTP://medicue.example/api/v1'), isTrue);
    expect(stops('medicue.example/api/v1'), isTrue);
    expect(stops('https://medicue.example/api/v1'), isFalse);
    expect(stops('HTTPS://medicue.example/api/v1'), isFalse);
    // The laptop build is a profile build.
    expect(stops('http://192.168.137.1:8000/api/v1', release: false), isFalse);
    expect(stops('http://127.0.0.1:8000/api/v1', web: true), isFalse);
  });

  for (final (language, title) in [
    ('en', 'This app can\'t be used'),
    ('ar', 'لا يمكن استخدام هذا التطبيق'),
  ]) {
    testWidgets('a release build with an http address stops, $language', (tester) async {
      // Without --dart-define the address is http://10.0.2.2:8000.
      SharedPreferences.setMockInitialValues({'language': language});
      addTearDown(() => appPrefs.setLanguage('en'));
      await tester.binding.setSurfaceSize(const Size(320, 568));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      startApp(release: true); // not awaited: a normal start waits for Firebase first
      for (var i = 0; i < 8; i++) {
        await tester.pump(const Duration(seconds: 1));
      }

      expect(find.text(title), findsOneWidget);
      expect(find.textContaining('https'), findsOneWidget);
      expect(find.byType(MediCueApp), findsNothing);
    });
  }
}
