import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/password_pages.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/services/google_identity.dart';
import 'package:mediguard/widgets/google_sign_in_button.dart';

const base = 'http://api.test/api/v1';

http.Response json(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

const tokens = {'access_token': 'access-1', 'refresh_token': 'refresh-1', 'token_type': 'bearer'};
const signupRequired = {
  'detail': 'No MediCue account uses this Google account yet. Choose a role and accept the terms.',
  'code': 'GOOGLE_SIGNUP_REQUIRED',
};
const mismatch = {
  'detail': "This email's MediCue account is linked to a different Google account.",
  'code': 'GOOGLE_ACCOUNT_MISMATCH',
};

const needsPassword = {
  'detail': 'An account already uses this email. Enter its password once to link Google to it.',
  'code': 'GOOGLE_LINK_NEEDS_PASSWORD',
};
const badPassword = {'detail': 'Wrong password for this account.', 'code': 'BAD_CREDENTIALS'};

Map<String, dynamic> userJson({int role = UserRole.patient}) => {
      'id': 'u1',
      'email': 'rana@gmail.com',
      'full_name': 'Rana Ali',
      'timezone': 'Africa/Cairo',
      'role': role,
      'phone_number': null,
      'created_at': '2026-12-09T10:00:00Z',
      'photo_consent_at': null,
    };

class FakeGoogle implements GoogleIdentity {
  String? token;
  int pickerOpened = 0;
  int signedOut = 0;

  FakeGoogle([this.token = 'google-id-token']);

  @override
  Future<String?> idToken() async {
    pickerOpened++;
    return token;
  }

  @override
  Future<void> signOut() async => signedOut++;
}

void main() {
  late List<http.Request> requests;
  late FakeGoogle google;
  late MemoryTokenStore store;

  ApiClient clientWith(Future<http.Response> Function(http.Request) handler) {
    requests = [];
    store = MemoryTokenStore();
    return ApiClient(
      baseUrl: base,
      tokenStore: store,
      httpClient: MockClient((r) {
        requests.add(r);
        return handler(r);
      }),
    );
  }

  List<Map<String, dynamic>> googleBodies() => [
        for (final r in requests)
          if (r.url.path.endsWith('/auth/google')) jsonDecode(r.body) as Map<String, dynamic>,
      ];

  /// The button inside a page; records who it signed in.
  Future<List<AppUser>> pumpButton(WidgetTester tester, {bool remember = true}) async {
    final signedIn = <AppUser>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: GoogleSignInButton(remember: remember, onSignedIn: (_, user) => signedIn.add(user)),
        ),
      ),
    ));
    return signedIn;
  }

  // No timezone plugin in tests: answer like a phone without one, so the app
  // falls back to Africa/Cairo.
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('flutter_timezone'),
      (call) async => null,
    );
  });

  group('API', () {
    test('googleSignIn posts the token without a bearer token and saves the session', () async {
      final api = MediCueApi(clientWith((r) async => json(tokens)));
      await api.googleSignIn('tok', timezone: 'Africa/Cairo');

      final r = requests.single;
      expect(r.method, 'POST');
      expect(r.url.toString(), '$base/auth/google');
      expect(r.headers['authorization'], isNull);
      expect(jsonDecode(r.body), {'id_token': 'tok', 'consent': false, 'timezone': 'Africa/Cairo'});
      expect(await store.readRefreshToken(), 'refresh-1');
    });

    test('linking sends the password of the existing account', () async {
      final api = MediCueApi(clientWith((r) async => json(tokens)));
      await api.googleSignIn('tok', password: 'my-password', timezone: 'UTC');
      expect(jsonDecode(requests.single.body),
          {'id_token': 'tok', 'consent': false, 'timezone': 'UTC', 'password': 'my-password'});
    });

    test('a new account sends the role and consent', () async {
      final api = MediCueApi(clientWith((r) async => json(tokens)));
      await api.googleSignIn('tok', role: UserRole.caregiver, consent: true, timezone: 'UTC');
      expect(jsonDecode(requests.single.body), {'id_token': 'tok', 'role': 2, 'consent': true, 'timezone': 'UTC'});
    });
  });

  group('Continue with Google', () {
    setUp(() => google = FakeGoogle());

    testWidgets('a returning user is signed straight in', (tester) async {
      session = AppSession(
        MediCueApi(clientWith((r) async => r.url.path.endsWith('/users/me') ? json(userJson()) : json(tokens))),
        google: google,
      );
      final signedIn = await pumpButton(tester);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(signedIn.single.email, 'rana@gmail.com');
      expect(googleBodies().single, {'id_token': 'google-id-token', 'consent': false, 'timezone': 'Africa/Cairo'});
      expect(find.text('Finish creating your account'), findsNothing);
    });

    testWidgets('someone new picks a role and accepts before the account is made', (tester) async {
      session = AppSession(
        MediCueApi(clientWith((r) async {
          if (r.url.path.endsWith('/users/me')) return json(userJson(role: UserRole.caregiver));
          final body = jsonDecode(r.body) as Map<String, dynamic>;
          return body['consent'] == true ? json(tokens) : json(signupRequired, 400);
        })),
        google: google,
      );
      final signedIn = await pumpButton(tester);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      expect(find.text('Finish creating your account'), findsOneWidget);

      // Not accepted yet: the sheet stays and says why.
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();
      expect(find.text('Please accept to create your account.'), findsOneWidget);
      expect(googleBodies(), hasLength(1));

      await tester.tap(find.text('Caregiver'));
      await tester.tap(find.byType(Checkbox));
      await tester.pumpAndSettle();
      expect(find.text('Please accept to create your account.'), findsNothing);
      await tester.tap(find.text('Create Account'));
      await tester.pumpAndSettle();

      expect(google.pickerOpened, 1, reason: 'the same Google token is sent again');
      expect(googleBodies().last,
          {'id_token': 'google-id-token', 'role': 2, 'consent': true, 'timezone': 'Africa/Cairo'});
      expect(signedIn.single.isCaregiver, isTrue);
    });

    testWidgets('backing out of the sign-up sheet makes no account', (tester) async {
      session = AppSession(MediCueApi(clientWith((r) async => json(signupRequired, 400))), google: google);
      final signedIn = await pumpButton(tester);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(10, 10)); // outside the sheet
      await tester.pumpAndSettle();

      expect(find.text('Finish creating your account'), findsNothing);
      expect(googleBodies(), hasLength(1));
      expect(signedIn, isEmpty);
      expect(google.signedOut, 1, reason: 'next tap shows the account picker again');
    });

    group('an email that already has a password account', () {
      ApiClient linkServer() => clientWith((r) async {
            if (r.url.path.endsWith('/users/me')) return json(userJson());
            final body = jsonDecode(r.body) as Map<String, dynamic>;
            if (!body.containsKey('password')) return json(needsPassword, 409);
            return body['password'] == 'right-password' ? json(tokens) : json(badPassword, 401);
          });

      testWidgets('asks for its password once and links', (tester) async {
        session = AppSession(MediCueApi(linkServer()), google: google);
        final signedIn = await pumpButton(tester);

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();
        expect(find.text('Link your Google account'), findsOneWidget);

        await tester.enterText(find.byType(TextField), 'wrong-password');
        await tester.tap(find.text('Link'));
        await tester.pumpAndSettle();
        expect(find.text('Wrong password. Try again, or reset it.'), findsOneWidget);
        expect(signedIn, isEmpty);

        await tester.enterText(find.byType(TextField), 'right-password');
        await tester.tap(find.text('Link'));
        await tester.pumpAndSettle();

        expect(find.text('Link your Google account'), findsNothing);
        expect(signedIn.single.email, 'rana@gmail.com');
        expect(google.pickerOpened, 1, reason: 'the same Google token is sent again');
        expect(googleBodies().last['password'], 'right-password');
      });

      testWidgets('an empty password is not sent', (tester) async {
        session = AppSession(MediCueApi(linkServer()), google: google);
        await pumpButton(tester);

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Link'));
        await tester.pumpAndSettle();

        expect(find.text('Enter your MediCue password.'), findsOneWidget);
        expect(googleBodies(), hasLength(1));
      });

      testWidgets('cancelling links nothing', (tester) async {
        session = AppSession(MediCueApi(linkServer()), google: google);
        final signedIn = await pumpButton(tester);

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.text('Link your Google account'), findsNothing);
        expect(signedIn, isEmpty);
        expect(google.signedOut, 1, reason: 'next tap shows the account picker again');
      });

      testWidgets('"Forgot password?" opens the reset page', (tester) async {
        session = AppSession(MediCueApi(linkServer()), google: google);
        await pumpButton(tester);

        await tester.tap(find.text('Continue with Google'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Forgot password?'));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1)); // the logo animates forever: no pumpAndSettle

        expect(find.text('Link your Google account'), findsNothing);
        expect(find.byType(ForgotPasswordPage), findsOneWidget);
      });
    });

    testWidgets('closing the Google picker does nothing', (tester) async {
      google.token = null;
      session = AppSession(MediCueApi(clientWith((r) async => json(tokens))), google: google);
      final signedIn = await pumpButton(tester);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(requests, isEmpty);
      expect(signedIn, isEmpty);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('a server refusal is shown to the user', (tester) async {
      session = AppSession(MediCueApi(clientWith((r) async => json(mismatch, 409))), google: google);
      final signedIn = await pumpButton(tester);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(find.text(mismatch['detail']!), findsOneWidget);
      expect(signedIn, isEmpty);
    });

    testWidgets('without "Remember me" the session is not saved on the phone', (tester) async {
      session = AppSession(
        MediCueApi(clientWith((r) async => r.url.path.endsWith('/users/me') ? json(userJson()) : json(tokens))),
        google: google,
      );
      await pumpButton(tester, remember: false);

      await tester.tap(find.text('Continue with Google'));
      await tester.pumpAndSettle();

      expect(await store.readRefreshToken(), isNull);
    });
  });

  test('logging out forgets the Google account too', () async {
    google = FakeGoogle();
    session = AppSession(
      MediCueApi(clientWith((r) async {
        if (r.url.path.endsWith('/users/me')) return json(userJson());
        if (r.url.path.endsWith('/auth/logout')) return http.Response('', 204);
        return json(tokens);
      })),
      google: google,
    );
    await session.loginWithGoogle('tok');
    await session.logout();
    expect(google.signedOut, 1);
    expect(session.isLoggedIn, isFalse);
  });
}
