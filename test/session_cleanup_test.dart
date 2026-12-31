import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/pages/profile_widgets.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/services/google_identity.dart';
import 'package:mediguard/services/reminders.dart';

import 'layout_smoke_test.dart' as smoke;

/// Signing out has to take this person's dose reminders off the phone and leave
/// them off. A reminder names the medicine, so one left behind would tell
/// whoever picks the phone up next what the last person takes.
///
/// The scheduling itself cannot run here: the notifications plugin only exists
/// on a real phone. What these tests hold in place is the guard around it —
/// clearing marks a sync already running as belonging to a session that has
/// ended — and that every way of leaving an account clears.

MediCueApi _api({http.Response Function(http.Request request)? answer}) => MediCueApi(
  ApiClient(
    baseUrl: 'http://api.test/api/v1',
    tokenStore: MemoryTokenStore(),
    httpClient: MockClient((request) async => answer?.call(request) ?? http.Response('', 204)),
  ),
);

class _SilentGoogle implements GoogleIdentity {
  int signOuts = 0;
  @override
  Future<String?> idToken() async => null;
  @override
  Future<void> signOut() async => signOuts++;
}

class _RecordingReminders extends NoPhoneReminders {
  int clears = 0;
  @override
  Future<void> clear() async => clears++;
}

class _BrokenReminders extends NoPhoneReminders {
  @override
  Future<void> clear() async => throw StateError('notifications are broken');
}

/// Forgets nothing: the phone's secure storage is broken.
class _BrokenTokenStore extends MemoryTokenStore {
  @override
  Future<void> clear() async => throw StateError('storage is broken');
}

class _FailingSession extends AppSession {
  _FailingSession(super.api);
  @override
  Future<void> deleteAccount() async => throw StateError('not an answer from the server');
}

void main() {
  group('a sync still running when the person signs out', () {
    test('is marked as belonging to the session that ended', () {
      final reminders = LocalPhoneReminders();
      final started = reminders.session;
      expect(reminders.signedOutDuringSync(started), isFalse);

      reminders.clear(); // not awaited, the way the expired-session path leaves it

      expect(
        reminders.signedOutDuringSync(started),
        isTrue,
        reason: 'the guard has to close before clear() first waits on anything, '
            'or a sync already in flight puts the reminders back',
      );
    });

    test('a sync starting after the sign-out is not marked', () async {
      final reminders = LocalPhoneReminders();
      await reminders.clear();

      expect(reminders.signedOutDuringSync(reminders.session), isFalse);
    });

    test('each sign-out closes the one before it', () async {
      final reminders = LocalPhoneReminders();
      final first = reminders.session;
      await reminders.clear();
      final second = reminders.session;
      await reminders.clear();

      expect(reminders.signedOutDuringSync(first), isTrue);
      expect(reminders.signedOutDuringSync(second), isTrue);
    });
  });

  group('leaving an account', () {
    test('logging out clears the reminders', () async {
      final reminders = _RecordingReminders();
      final session = AppSession(_api(), reminders: reminders);

      await session.logout();

      expect(reminders.clears, 1);
      expect(session.user, isNull);
    });

    test('deleting the account clears them and signs out of Google', () async {
      final google = _SilentGoogle();
      final reminders = _RecordingReminders();
      final session = AppSession(_api(), google: google, reminders: reminders);

      await session.deleteAccount();

      expect(reminders.clears, 1);
      expect(
        google.signOuts,
        1,
        reason: 'otherwise the next "Continue with Google" signs straight back '
            'into the account that was just deleted',
      );
      expect(session.user, isNull);
    });

    for (final (name, leave) in [
      ('logging out', (AppSession s) => s.logout()),
      ('deleting the account', (AppSession s) => s.deleteAccount()),
    ]) {
      test('$name reaches the login screen even when the cleanup fails', () async {
        final google = _SilentGoogle();
        final session = AppSession(
          MediCueApi(
            ApiClient(
              baseUrl: 'http://api.test/api/v1',
              tokenStore: _BrokenTokenStore(),
              httpClient: MockClient((_) async => http.Response('', 204)),
            ),
          ),
          google: google,
          reminders: _BrokenReminders(),
        );
        var loggedOut = 0;
        session.onLoggedOut = () => loggedOut++;

        await leave(session);

        expect(loggedOut, 1);
        expect(google.signOuts, 1);
        expect(session.user, isNull);
      });
    }

    testWidgets('a failed account deletion closes the waiting circle', (tester) async {
      session = _FailingSession(_api());
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => confirmDeleteAccount(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      await tester.tap(find.text('Delete forever'));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('open').hitTestable(), findsOneWidget);
    });

    testWidgets('deleting with a session that ended leaves the login page', (tester) async {
      session = AppSession(
        _api(answer: (_) => http.Response(jsonEncode({'code': 'INVALID_TOKEN'}), 401)),
      );
      session.onLoggedOut = () => session.navigatorKey.currentState?.pushAndRemoveUntil(
            MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Text('login page'))),
            (_) => false,
          );
      await session.api.client.setTokens('a', 'r');
      session.updateUser(smoke.user(1));
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: session.navigatorKey,
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => confirmDeleteAccount(context),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'DELETE');
      await tester.pump();
      await tester.tap(find.text('Delete forever'));
      await tester.pumpAndSettle();

      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.text('login page').hitTestable(), findsOneWidget);
    });

    test('a refresh token that died clears them too', () async {
      final reminders = _RecordingReminders();
      var signedIn = true;
      final api = _api(
        answer: (request) {
          final path = request.url.path;
          if (path.endsWith('/auth/login')) {
            return http.Response(
              jsonEncode({
                'access_token': 'a',
                'refresh_token': 'r',
                'token_type': 'bearer',
              }),
              200,
            );
          }
          if (path.endsWith('/users/me')) {
            return http.Response(
              jsonEncode({
                'id': 'u1',
                'email': 'patient@medicue.test',
                'full_name': 'Patient',
                'timezone': 'Africa/Cairo',
                'role': 1,
                'phone_number': null,
                'photo_consent_at': null,
              }),
              200,
            );
          }
          // Once the server has forgotten this session, every call fails the
          // same way: the request with 401, and the refresh that follows it.
          if (!signedIn) return http.Response(jsonEncode({'code': 'INVALID_TOKEN'}), 401);
          return http.Response('[]', 200);
        },
      );
      final session = AppSession(api, reminders: reminders);
      session.onLoggedOut = () {};
      await session.login('patient@medicue.test', 'pw');
      expect(session.user, isNotNull);

      signedIn = false;
      await expectLater(api.medicines(), throwsA(isA<ApiException>()));

      expect(session.user, isNull);
      expect(
        reminders.clears,
        1,
        reason: 'an expired session leaves the phone just as a logout does, or '
            'the reminders keep firing for someone who is no longer signed in',
      );
    });
  });
}
