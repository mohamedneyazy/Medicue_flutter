import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/main.dart' show supportedLocales;
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/chat_page.dart';
import 'package:mediguard/pages/patient_dashboard.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/services/open_link.dart';
import 'package:mediguard/theme/app_theme.dart';

import 'layout_smoke_test.dart' as smoke;

http.Response reply(Object body, [int status = 200]) => http.Response.bytes(
    utf8.encode(jsonEncode(body)), status,
    headers: {'content-type': 'application/json'});

Map<String, Object?> answer(
  String kind,
  String text, {
  List<Object> sources = const [],
  String? number,
  String? language = 'en',
}) =>
    {
      'kind': kind,
      'language': language,
      'answer': text,
      'sources': sources,
      'emergency_number': number,
    };

void main() {
  late List<String> questions;
  late Future<http.Response> Function() server;
  late List<Uri> opened;
  late bool canOpen;

  setUp(() {
    questions = [];
    opened = [];
    canOpen = true;
    final real = openOutside;
    openOutside = (link) async {
      opened.add(link);
      return canOpen;
    };
    addTearDown(() => openOutside = real);
    server = () async => reply(answer('own_data', 'Your next dose is at 8:00 PM.'));
    session = AppSession(MediCueApi(ApiClient(
      baseUrl: 'http://api.test/api/v1',
      tokenStore: MemoryTokenStore(),
      httpClient: MockClient((r) {
        if (r.url.path != '/api/v1/chat') return smoke.backend(r);
        expect(r.method, 'POST');
        questions.add((jsonDecode(r.body) as Map)['message'] as String);
        return server();
      }),
    )));
    session.updateUser(smoke.user(1));
  });

  Future<void> open(
    WidgetTester tester, {
    Widget page = const ChatPage(),
    Size size = const Size(360, 740),
    String language = 'en',
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await appPrefs.setLanguage(language);
    addTearDown(() => appPrefs.setLanguage('en'));
    await tester.pumpWidget(MaterialApp(
      theme: buildAppTheme(),
      locale: Locale(language),
      supportedLocales: supportedLocales,
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => MediaQuery.withClampedTextScaling(
        minScaleFactor: textScale,
        maxScaleFactor: textScale,
        child: child!,
      ),
      home: page,
    ));
    await tester.pumpAndSettle();
  }

  Future<void> ask(WidgetTester tester, String question) async {
    await tester.enterText(find.byType(TextField), question);
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pumpAndSettle();
  }

  bool canSend(WidgetTester tester) =>
      tester
          .widget<IconButton>(find.ancestor(
              of: find.byIcon(Icons.send_rounded), matching: find.byType(IconButton)))
          .onPressed !=
      null;

  testWidgets('the home page leads to the chat', (tester) async {
    await open(tester, page: const PatientDashboard());
    await tester.ensureVisible(find.text('Ask MediCue'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ask MediCue'));
    await tester.pumpAndSettle();
    expect(find.byType(ChatPage), findsOneWidget);
  });

  testWidgets('a suggested question is sent as shown', (tester) async {
    await open(tester);
    expect(find.textContaining('This is not a doctor'), findsOneWidget);
    await tester.tap(find.text('When is my next dose?'));
    await tester.pumpAndSettle();
    expect(questions, ['When is my next dose?']);
    expect(find.text('Your next dose is at 8:00 PM.'), findsOneWidget);
    expect(find.textContaining('This is not a doctor'), findsOneWidget);
    expect(find.text('What are my medicines?'), findsNothing);
  });

  testWidgets('an answer reads in the language of the server, not of the names in it',
      (tester) async {
    TextDirection direction(String text) =>
        Directionality.of(tester.element(find.textContaining(text)));
    await open(tester, language: 'ar');

    const list = 'أدويتك:\n• Concor 5 mg: 09:00\n• Glucophage 500 mg: 08:00, 20:00';
    server = () async => reply(answer('own_data', list, language: 'ar'));
    await ask(tester, 'ما هي أدويتي؟');
    expect(direction('أدويتك:'), TextDirection.rtl);
    expect(direction('Glucophage 500 mg: 08:00, 20:00'), TextDirection.rtl);
    expect(direction('ما هي أدويتي؟'), TextDirection.rtl);

    const english = 'Your medicines:\n• كونكور ٥ مجم: 09:00\n• جلوكوفاج ٥٠٠ مجم: 08:00, 20:00';
    server = () async => reply(answer('own_data', english));
    await ask(tester, 'My medicines');
    expect(direction('Your medicines:'), TextDirection.ltr);
    // The mark after the colon keeps the times in their order after an Arabic name.
    expect(direction('جلوكوفاج ٥٠٠ مجم:\u200E 08:00, 20:00'), TextDirection.ltr);
    expect(direction('My medicines'), TextDirection.ltr);

    server = () async => reply(answer('own_data', 'أدويتك كلها', language: null));
    await ask(tester, 'Again');
    expect(direction('أدويتك كلها'), TextDirection.rtl, reason: 'no language: guess it');
  });

  testWidgets('waits up to a minute and takes one question at a time', (tester) async {
    final done = Completer<http.Response>();
    server = () => done.future;
    await open(tester);
    await tester.enterText(find.byType(TextField), 'What is Concor for?');
    await tester.pump();
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump(const Duration(seconds: 40)); // other calls give up after 15 seconds
    expect(find.textContaining('Looking for the answer'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Another one');
    await tester.pump();
    expect(canSend(tester), isFalse);
    done.complete(reply(answer('medicine_info', 'For the heart.')));
    await tester.pumpAndSettle();
    expect(find.text('For the heart.'), findsOneWidget);
    expect(canSend(tester), isTrue);
    expect(questions, hasLength(1));
  });

  testWidgets('sources: web pages open, anything else is only text', (tester) async {
    server = () async => reply(answer('medicine_info', 'It eases pain.', sources: [
          {'title': 'MedlinePlus', 'url': 'https://medlineplus.gov/druginfo'},
          {'title': 'A label', 'url': null},
          {'title': 'Strange', 'url': 'intent://scan/#Intent;end'},
        ]));
    await open(tester);
    await ask(tester, 'What is Panadol for?');
    await tester.tap(find.text('MedlinePlus'));
    await tester.tap(find.text('A label'));
    await tester.tap(find.text('Strange'));
    await tester.pumpAndSettle();
    expect(opened, [Uri.parse('https://medlineplus.gov/druginfo')]);
  });

  testWidgets('emergency: opens the dialler only when the user taps', (tester) async {
    server = () async => reply(answer('emergency', 'Get help now.', number: '123'));
    await open(tester);
    await ask(tester, 'I have chest pain');
    expect(find.byKey(const Key('chat-answer-emergency')), findsOneWidget);
    expect(find.text('This may be an emergency'), findsOneWidget);
    expect(opened, isEmpty);
    await tester.tap(find.text('Call 123'));
    await tester.pumpAndSettle();
    expect(opened.single.toString(), 'tel:123');

    canOpen = false; // a tablet without a phone app
    await tester.tap(find.text('Call 123'));
    await tester.pump();
    expect(find.text("Couldn't open the phone app. Call 123 yourself."), findsOneWidget);
  });

  testWidgets('a refusal is calm: no call button, no red', (tester) async {
    server = () async => reply(answer('refusal', 'I can not change your dose.'));
    await open(tester);
    await ask(tester, 'Can I take two?');
    expect(find.text('Ask your doctor or pharmacist'), findsOneWidget);
    expect(find.byIcon(Icons.call_rounded), findsNothing);
    expect(find.text('This may be an emergency'), findsNothing);
  });

  for (final (name, failure, text) in <(String, Future<http.Response> Function(), String)>[
    (
      '429',
      () async => reply({'detail': 'x', 'code': 'RATE_LIMITED'}, 429),
      'You asked many questions'
    ),
    (
      '503',
      () async => reply({'detail': 'x', 'code': 'CHAT_UNAVAILABLE'}, 503),
      "The assistant isn't available right now. Your doses and reminders still work."
    ),
    ('no internet', () async => throw http.ClientException('offline'), 'No connection to MediCue'),
  ]) {
    testWidgets('$name is explained, and "Try again" asks again', (tester) async {
      server = failure;
      await open(tester);
      await ask(tester, 'When is my next dose?');
      expect(find.textContaining(text), findsOneWidget);
      server = () async => reply(answer('own_data', 'At 8:00 PM.'));
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('At 8:00 PM.'), findsOneWidget);
      expect(find.textContaining(text), findsNothing);
      expect(questions, ['When is my next dose?', 'When is my next dose?']);
    });
  }

  testWidgets('more than 500 characters can not be sent and are not cut', (tester) async {
    await open(tester);
    // Counted as the server does: this letter is 2 units in Dart but 1 character.
    await tester.enterText(find.byType(TextField), '😀' * 500);
    await tester.pump();
    expect(find.text('500 of 500 characters'), findsOneWidget);
    expect(canSend(tester), isTrue);
    await tester.enterText(find.byType(TextField), 'ب' * 501);
    await tester.pump();
    expect(find.textContaining('501 of 500 characters. Please make'), findsOneWidget);
    expect(canSend(tester), isFalse);
    await tester.testTextInput.receiveAction(TextInputAction.send);
    await tester.pump();
    expect(questions, isEmpty);
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pump();
    expect(canSend(tester), isFalse);
  });

  testWidgets('stays while the app is open, can be cleared', (tester) async {
    await open(tester);
    await ask(tester, 'When is my next dose?');
    await tester.pumpWidget(const SizedBox());
    await open(tester);
    expect(find.text('Your next dose is at 8:00 PM.'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear the conversation'));
    await tester.pumpAndSettle();
    expect(find.text('Your next dose is at 8:00 PM.'), findsNothing);
    expect(find.text('What would you like to know?'), findsOneWidget);
  });

  group('signing out', () {
    for (final (name, leave) in [
      ('log out', (AppSession s) => s.logout()),
      ('delete the account', (AppSession s) => s.deleteAccount()),
    ]) {
      test('$name: the conversation is gone', () async {
        await session.chat.ask('When is my next dose?');
        expect(session.chat.turns.single.answer?.kind, ChatKind.ownData);
        await leave(session);
        expect(session.chat.turns, isEmpty);
      });
    }

    test('an answer that arrives afterwards is dropped', () async {
      final done = Completer<http.Response>();
      server = () => done.future;
      final asking = session.chat.ask('When is my next dose?');
      await session.logout();
      done.complete(reply(answer('own_data', 'Private.')));
      await asking;
      expect(session.chat.turns, isEmpty);
    });

    test('a session that ended clears it too', () async {
      await session.chat.ask('When is my next dose?');
      session.api.client.onSessionExpired!();
      expect(session.chat.turns, isEmpty);
    });
  });

  for (final language in ['en', 'ar']) {
    for (final (size, scale) in [
      (const Size(320, 568), 1.3),
      (const Size(360, 740), 1.0),
      (const Size(360, 740), 2.0),
    ]) {
      testWidgets('fits ${size.width.round()} wide, text x$scale, $language', (tester) async {
        await open(tester, size: size, language: language, textScale: scale);
        server = () async => reply(answer('emergency', 'نص الإجابة ' * 12, number: '123', sources: [
              {'title': 'A long title of a page ' * 4, 'url': 'https://example.com'},
            ]));
        await ask(tester, 'سؤال طويل ' * 10);
        server = () async => reply({'code': 'CHAT_UNAVAILABLE'}, 503);
        await ask(tester, 'سؤال');
        if (language == 'ar') {
          final english = [
            for (final e in find.byType(RichText).evaluate())
              (e.widget as RichText).text.toPlainText(),
          ].where((t) => RegExp('[A-Za-z]{3,}').hasMatch(
              t.replaceAll('MediCue', '').replaceAll('A long title of a page', '')));
          expect(english, isEmpty);
        }
      });
    }
  }

  for (final (size, scale, keyboard) in [
    (const Size(740, 360), 1.0, 190.0),
    (const Size(360, 740), 2.0, 320.0),
  ]) {
    testWidgets('fits with the keyboard open, ${size.width.round()} wide, x$scale', (tester) async {
      await open(tester, size: size, textScale: scale);
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard * tester.view.devicePixelRatio);
      addTearDown(tester.view.resetViewInsets);
      await tester.enterText(find.byType(TextField), 'A long question ' * 12);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.send_rounded).hitTestable(), findsOneWidget);
      expect(find.textContaining('This is not a doctor'), findsOneWidget);
    });
  }

  group('the emergency line', () {
    const texts = {
      'en': 'In an emergency call 123',
      'ar': 'في حالة الطوارئ اتصل بـ 123',
    };

    testWidgets('is there before and after an answer, and only opens the dialler', (tester) async {
      await open(tester);
      final line = find.widgetWithText(OutlinedButton, texts['en']!);
      expect(line.hitTestable(), findsOneWidget);
      server = () async => reply(answer('own_data', 'A long answer.\n' * 60));
      await ask(tester, 'I feel strange');
      expect(line.hitTestable(), findsOneWidget);
      await tester.drag(find.byType(SingleChildScrollView).first, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(line.hitTestable(), findsOneWidget);
      expect(opened, isEmpty);
      await tester.tap(line);
      await tester.pumpAndSettle();
      expect(opened.single.toString(), 'tel:123');
      expect(questions, ['I feel strange']);
    });

    testWidgets('has a name for screen readers', (tester) async {
      final semantics = tester.ensureSemantics();
      await open(tester);
      expect(
        tester.getSemantics(find.widgetWithText(OutlinedButton, texts['en']!)),
        isSemantics(label: texts['en'], isButton: true, hasTapAction: true),
      );
      semantics.dispose();
    });

    for (final language in ['en', 'ar']) {
      for (final (size, keyboard) in [
        (const Size(320, 568), 0.0),
        (const Size(320, 568), 260.0),
        (const Size(740, 360), 190.0),
        (const Size(568, 320), 160.0),
      ]) {
        for (final scale in [1.0, 1.3, 2.0]) {
          testWidgets(
              '${size.width.round()}x${size.height.round()}, keyboard ${keyboard.round()}, '
              'text x$scale, $language', (tester) async {
            await open(tester, size: size, language: language, textScale: scale);
            tester.view.viewInsets =
                FakeViewPadding(bottom: keyboard * tester.view.devicePixelRatio);
            addTearDown(tester.view.resetViewInsets);
            final line = find.widgetWithText(OutlinedButton, texts[language]!);
            // Also with a text that is too long, which adds a warning under the field.
            for (final text in ['', 'A long question ' * 40]) {
              await tester.enterText(find.byType(TextField), text);
              await tester.pumpAndSettle();
              expect(line.hitTestable(), findsOneWidget);
              expect(find.byIcon(Icons.send_rounded).hitTestable(), findsOneWidget);
              final box = tester.getRect(line);
              expect(box.height, greaterThanOrEqualTo(48));
              expect(box.bottom, lessThanOrEqualTo(size.height - keyboard));
              expect(box.left, greaterThanOrEqualTo(0));
              expect(box.right, lessThanOrEqualTo(size.width));
            }
          });
        }
      }
    }
  });

  testWidgets('labels and touch targets', (tester) async {
    final semantics = tester.ensureSemantics();
    server = () async => reply(answer('emergency', 'Get help.', number: '123', sources: [
          {'title': 'MedlinePlus', 'url': 'https://medlineplus.gov'},
        ]));
    await open(tester);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    await ask(tester, 'Help');
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    expect(tester.getSize(find.widgetWithText(FilledButton, 'Call 123')).height,
        greaterThanOrEqualTo(48));
    expect(tester.getSize(find.widgetWithText(InkWell, 'MedlinePlus')).height,
        greaterThanOrEqualTo(48));
    semantics.dispose();
  });
}
