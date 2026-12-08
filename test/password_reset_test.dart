import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/pages/password_pages.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/widgets/common_widgets.dart';

const base = 'http://api.test/api/v1';

http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

const forgotOk = {'message': 'If an account exists for this email, we have sent it a password reset code.'};
const invalidCode = {
  'detail': 'The reset code is wrong or has expired. Check the email or ask for a new code.',
  'code': 'INVALID_RESET_CODE',
};
const rateLimited = {'detail': 'Too many attempts (5 per 1 minute). Try again in a minute.', 'code': 'RATE_LIMITED'};

void main() {
  late List<http.Request> requests;

  ApiClient clientWith(Future<http.Response> Function(http.Request) handler) {
    requests = [];
    return ApiClient(
      baseUrl: base,
      tokenStore: MemoryTokenStore(),
      httpClient: MockClient((r) {
        requests.add(r);
        return handler(r);
      }),
    );
  }

  group('API calls', () {
    test('forgotPassword posts the email without a token', () async {
      final client = clientWith((r) async => json(forgotOk, 202));
      await client.setTokens('access-1', 'refresh-1', persist: false); // even when signed in
      await MediCueApi(client).forgotPassword('rana@example.com');

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), '$base/auth/forgot-password');
      expect(jsonDecode(request.body), {'email': 'rana@example.com'});
      expect(request.headers.containsKey('Authorization'), isFalse);
    });

    test('resetPassword sends email, code and new password and accepts 204', () async {
      final client = clientWith((r) async => http.Response('', 204));
      await MediCueApi(client).resetPassword(
        email: 'rana@example.com',
        code: '123456',
        newPassword: 'brand-new-secret',
      );

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), '$base/auth/reset-password');
      expect(jsonDecode(request.body), {
        'email': 'rana@example.com',
        'code': '123456',
        'new_password': 'brand-new-secret',
      });
      expect(request.headers.containsKey('Authorization'), isFalse);
    });

    test('a wrong code becomes INVALID_RESET_CODE', () async {
      final client = clientWith((r) async => json(invalidCode, 400));
      await expectLater(
        MediCueApi(client).resetPassword(email: 'a@example.com', code: '000000', newPassword: 'x' * 8),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'INVALID_RESET_CODE')),
      );
    });

    test('too many requests become RATE_LIMITED', () async {
      final client = clientWith((r) async => json(rateLimited, 429));
      await expectLater(
        MediCueApi(client).forgotPassword('a@example.com'),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'RATE_LIMITED')),
      );
    });

    test('error messages for the reset flow', () {
      expect(passwordResetErrorMessage(const ApiException(400, 'INVALID_RESET_CODE', 'x')),
          contains('Resend code'));
      expect(passwordResetErrorMessage(const ApiException(429, 'RATE_LIMITED', 'x')),
          contains('Too many attempts'));
      expect(passwordResetErrorMessage(const ApiException(0, 'NETWORK_ERROR', 'No connection.')),
          'No connection.');
      expect(passwordResetErrorMessage(StateError('boom')), 'Something went wrong. Try again.');
    });

    test('passwordValidator follows the backend rules', () {
      expect(passwordValidator('short'), isNotNull);
      expect(passwordValidator('long-enough'), isNull);
      expect(passwordValidator('a' * 72), isNull);
      expect(passwordValidator('ب' * 37), 'Password is too long'); // 74 bytes
    });
  });

  group('pages', () {
    String? popped;

    Future<void> settle(WidgetTester tester) async {
      await tester.pump();
      await tester.pump(const Duration(seconds: 1)); // the logo animates forever: no pumpAndSettle
    }

    Future<void> openForgotPage(WidgetTester tester, Future<http.Response> Function(http.Request) handler) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      popped = null;
      session = AppSession(MediCueApi(clientWith(handler)));
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async {
                popped = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(builder: (_) => const ForgotPasswordPage()),
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
    }

    Finder field(int index) => find.byType(TextFormField).at(index);

    Future<void> goToResetPage(WidgetTester tester) async {
      await tester.enterText(field(0), ' rana@example.com ');
      await tester.tap(find.text('Send Code'));
      await settle(tester);
    }

    Future<void> fillReset(WidgetTester tester, {String code = '123456', String confirm = 'brand-new-secret'}) async {
      await tester.enterText(field(0), code);
      await tester.enterText(field(1), 'brand-new-secret');
      await tester.enterText(field(2), confirm);
      await tester.tap(find.widgetWithText(ElevatedButton, 'Reset Password'));
      await settle(tester);
    }

    Future<void> closeAll(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox()); // disposes the pages and their timers
    }

    testWidgets('an empty email is not sent', (tester) async {
      await openForgotPage(tester, (r) async => json(forgotOk, 202));
      await tester.tap(find.text('Send Code'));
      await settle(tester);
      expect(find.text('Please enter your email'), findsOneWidget);
      expect(requests, isEmpty);
      await closeAll(tester);
    });

    testWidgets('full flow: send code, reset, back to login with the email', (tester) async {
      await openForgotPage(tester, (r) async {
        if (r.url.path.endsWith('/forgot-password')) return json(forgotOk, 202);
        return http.Response('', 204);
      });
      await goToResetPage(tester);

      expect(jsonDecode(requests.single.body), {'email': 'rana@example.com'});
      expect(find.text('rana@example.com'), findsOneWidget);
      expect(find.textContaining(RegExp(r'^Resend code \(\d+s\)$')), findsOneWidget);

      await fillReset(tester);

      expect(requests, hasLength(2));
      expect(jsonDecode(requests.last.body), {
        'email': 'rana@example.com',
        'code': '123456',
        'new_password': 'brand-new-secret',
      });
      expect(popped, 'rana@example.com');
      expect(find.text('open'), findsOneWidget); // both pages are gone
      expect(find.text('Password changed. Log in with your new password.'), findsOneWidget);
      await closeAll(tester);
    });

    testWidgets('a wrong code shows a clear message and stays on the page', (tester) async {
      await openForgotPage(tester, (r) async {
        if (r.url.path.endsWith('/forgot-password')) return json(forgotOk, 202);
        return json(invalidCode, 400);
      });
      await goToResetPage(tester);
      await fillReset(tester);

      expect(find.textContaining('That code is wrong or has expired'), findsOneWidget);
      expect(find.widgetWithText(ElevatedButton, 'Reset Password'), findsOneWidget);
      expect(popped, isNull);
      await closeAll(tester);
    });

    testWidgets('form checks the code and the confirmation before calling the API', (tester) async {
      await openForgotPage(tester, (r) async => json(forgotOk, 202));
      await goToResetPage(tester);
      await fillReset(tester, code: '12ab', confirm: 'something-else');

      expect(find.text('Enter the 6-digit code from the email'), findsOneWidget);
      expect(find.text('Passwords do not match'), findsOneWidget);
      expect(requests, hasLength(1)); // only the forgot-password call
      await closeAll(tester);
    });

    testWidgets('"Resend code" waits for the cooldown, then sends again', (tester) async {
      await openForgotPage(tester, (r) async => json(forgotOk, 202));
      await goToResetPage(tester);

      await tester.tap(find.textContaining('Resend code ('));
      await tester.pump();
      expect(requests, hasLength(1)); // disabled during the cooldown

      await tester.pump(resendCooldown);
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('Resend code'), findsOneWidget);

      await tester.tap(find.text('Resend code'));
      await settle(tester);
      expect(requests, hasLength(2));
      expect(requests.last.url.path, endsWith('/auth/forgot-password'));
      expect(find.textContaining('A new code is on its way'), findsOneWidget);
      expect(find.textContaining('Resend code ('), findsOneWidget); // cooldown restarted
      await closeAll(tester);
    });

    testWidgets('rate limiting is explained', (tester) async {
      await openForgotPage(tester, (r) async => json(rateLimited, 429));
      await goToResetPage(tester);

      expect(find.text('Too many attempts. Wait a minute and try again.'), findsOneWidget);
      expect(find.text('Send Code'), findsOneWidget); // still on the first page
      await closeAll(tester);
    });
  });
}
