// Draws screens of the app to pictures, to look at them without a phone. Not part of the
// normal test run (the name does not end in _test.dart). Run it with:
//
//   flutter test test/screenshots.dart --dart-define=SCREENS_DIR=G:/somewhere
//
// The drawer in these pictures is drawn (drawer_picture.dart), not photographed.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/main.dart' show supportedLocales, withAppTextScale;
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/camera_test_page.dart';
import 'package:mediguard/pages/chat_page.dart';
import 'package:mediguard/pages/patient_dashboard.dart';
import 'package:mediguard/pages/slot_positions_page.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/theme/app_theme.dart';

import 'camera_test_page_test.dart' as camera;
import 'drawer_picture.dart';
import 'layout_smoke_test.dart' as smoke;

const outDir = String.fromEnvironment('SCREENS_DIR', defaultValue: 'build/screens');
final boundary = GlobalKey();

const _emoji = 'C:/Windows/Fonts/seguiemj.ttf';

Future<void> loadFonts() async {
  final flutter = Platform.environment['FLUTTER_ROOT']!;
  Future<ByteData> file(String path) async => ByteData.sublistView(await File(path).readAsBytes());
  final fonts = '$flutter/bin/cache/artifacts/material_fonts';
  for (final (family, files) in [
    ('Roboto', ['$fonts/Roboto-Regular.ttf', '$fonts/Roboto-Medium.ttf', '$fonts/Roboto-Bold.ttf']),
    (
      'Arabic',
      [
        'assets/fonts/IBMPlexSansArabic-Regular.ttf',
        'assets/fonts/IBMPlexSansArabic-Bold.ttf',
      ]
    ),
    ('MaterialIcons', ['$fonts/MaterialIcons-Regular.otf']),
    if (File(_emoji).existsSync()) ('Emoji', [_emoji]),
  ]) {
    final loader = FontLoader(family);
    for (final f in files) {
      loader.addFont(file(f));
    }
    await loader.load();
  }
}

void main() {
  setUpAll(() async {
    await initializeDateFormatting();
    await loadFonts();
  });

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    String language = 'en',
    double textScale = 1,
    Size size = const Size(360, 740),
    Future<http.Response> Function(http.Request)? backend,
  }) async {
    tester.view.physicalSize = size * 2;
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await appPrefs.setLanguage(language);
    await appPrefs.setTextScale(textScale);
    session = AppSession(MediCueApi(ApiClient(
      baseUrl: 'http://api.test/api/v1',
      tokenStore: MemoryTokenStore(),
      httpClient: MockClient(backend ?? smoke.backend),
    )));
    session.updateUser(smoke.user(1));
    final theme = buildAppTheme();
    final family = language == 'ar' ? 'Arabic' : 'Roboto';
    TextStyle? font(TextStyle? s) => s?.copyWith(fontFamily: family);
    await tester.pumpWidget(RepaintBoundary(
      key: boundary,
      child: MaterialApp(
        key: UniqueKey(),
        debugShowCheckedModeBanner: false,
        theme: theme.copyWith(
          textTheme: theme.textTheme.apply(fontFamily: family, fontFamilyFallback: ['Emoji']),
          primaryTextTheme: theme.primaryTextTheme.apply(fontFamily: family),
          appBarTheme:
              theme.appBarTheme.copyWith(titleTextStyle: font(theme.appBarTheme.titleTextStyle)),
          dialogTheme:
              theme.dialogTheme.copyWith(titleTextStyle: font(theme.dialogTheme.titleTextStyle)),
          filledButtonTheme: FilledButtonThemeData(
            style: theme.filledButtonTheme.style!.copyWith(
              textStyle: WidgetStatePropertyAll(
                  TextStyle(fontWeight: FontWeight.w600, fontFamily: family)),
            ),
          ),
        ),
        locale: Locale(language),
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: withAppTextScale,
        home: page,
      ),
    ));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      // Pictures of the app itself (logo) decode outside the test's own clock.
      await Future<void>.delayed(const Duration(milliseconds: 150));
    });
    await tester.pump();
    await tester.runAsync(() async {
      final render = boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 2);
      final png = await image.toByteData(format: ui.ImageByteFormat.png);
      final file = File('$outDir/$name.png');
      await file.parent.create(recursive: true);
      await file.writeAsBytes(png!.buffer.asUint8List());
    });
  }

  // The camera test page loads its photo from a link: put the drawn one behind that link.
  void answerPhotoLink() => PaintingBinding.instance.imageCache.putIfAbsent(
        const NetworkImage('http://api.test/snap1.jpg'),
        () => OneFrameImageStreamCompleter(Future.value(ImageInfo(image: drawDrawer()))),
      );

  final device = Device.fromJson(smoke.device);
  Map<String, dynamic> printedDrawer({List<Object>? edges, bool aligned = false, String? error}) =>
      camera.photoJson(aligned: aligned)
        ..addAll({'markers_total': 0, 'markers_found': 0, 'slot_edges': edges, 'error': error})
        ..update('slots', (slots) {
          for (final (i, slot) in (slots as List).indexed) {
            final left = aligned ? 0.115 + 0.194 * i : 0.25 * i;
            final right = left + (aligned ? 0.194 : 0.25);
            final (top, bottom) = aligned ? (0.17, 0.835) : (0.0, 1.0);
            slot['outline'] = [[left, top], [right, top], [right, bottom], [left, bottom]];
            slot['pills'] = <Object>[];
          }
          return slots;
        });

  for (final language in ['en', 'ar']) {
    group(language, () {
      testWidgets('slot positions', (tester) async {
        final photo = CameraTestPhoto.fromJson(printedDrawer());
        final picture = ReadyPicture(drawDrawer());
        Widget page() => SlotPositionsPage(device: device, photo: photo, picture: (_) => picture);
        Finder handle(int line, String end) => find.byKey(ValueKey('slot-handle-$line-$end'));
        final next = language == 'en' ? 'Next' : 'التالي';
        final save = language == 'en' ? 'Save' : 'حفظ';

        await show(tester, page(), language: language);
        await shoot(tester, 'slots-1-corners-$language');
        final finger = await tester.startGesture(tester.getCenter(handle(0, 'top')));
        await finger.moveBy(const Offset(9, -2));
        await tester.pump();
        await shoot(tester, 'slots-2-magnifier-$language');
        await finger.up();
        await tester.pump();
        await tester.drag(handle(0, 'bottom'), const Offset(3, -8));
        await tester.drag(handle(4, 'top'), const Offset(-1, 6));
        await tester.drag(handle(4, 'bottom'), const Offset(-7, 0));
        await tester.pump();
        await tester.tap(find.text(next));
        await tester.pump();
        await shoot(tester, 'slots-3-walls-$language');
        await tester.tap(find.byIcon(Icons.zoom_in_rounded));
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await shoot(tester, 'slots-4-zoomed-$language');
        await tester.tap(find.byIcon(Icons.zoom_out_rounded));
        await tester.pump();
        await tester.drag(handle(1, 'top'), const Offset(150, 0));
        await tester.pump();
        await tester.tap(find.text(save));
        await tester.pump();
        await shoot(tester, 'slots-5-crossed-$language');

        await show(tester, page(), language: language, textScale: 1.6);
        await shoot(tester, 'slots-6-large-text-$language');
        await show(tester, page(), language: language, size: const Size(740, 360));
        await shoot(tester, 'slots-7-landscape-$language');
      });

      testWidgets('home and chat', (tester) async {
        await show(tester, const PatientDashboard(), language: language);
        await shoot(tester, 'home-$language');

        final ar = language == 'ar';
        Future<http.Response> answer(http.Request r) async {
          final question = (jsonDecode(r.body) as Map)['message'] as String;
          Map<String, Object?> body(String kind, String text,
                  {List<Object> sources = const [], String? number}) =>
              {
                'kind': kind,
                'language': language,
                'answer': text,
                'sources': sources,
                'emergency_number': number,
              };
          final reply = switch (question.characters.first) {
            '1' => body(
                'own_data',
                ar
                    ? 'جرعتك القادمة: Concor 5 mg، الساعة 8:00 م، من الخانة 2.'
                    : 'Your next dose is Concor 5 mg at 8:00 PM, from slot 2.'),
            '2' => body(
                'medicine_info',
                ar
                    ? 'الباراسيتامول يُستخدم لتخفيف الألم وخفض الحرارة.'
                    : 'Paracetamol is used to ease pain and to bring down a fever.',
                sources: [
                  {'title': 'MedlinePlus: Acetaminophen', 'url': 'https://medlineplus.gov/x'},
                  {'title': 'FDA label', 'url': null},
                ]),
            '3' => body(
                'refusal',
                ar
                    ? 'لا أستطيع أن أقول لك أن تغيّر جرعتك. طبيبك أو الصيدلي يعرف حالتك.'
                    : 'I can\'t tell you to change your dose. Your doctor or pharmacist knows your '
                        'treatment.'),
            // The shape of the server's own answers from the patient's data.
            '5' => body(
                'own_data',
                ar
                    ? 'كان موعد Concor 5 mg اليوم الساعة 09:00 ولم يتم تأكيد الجرعة بعد.\n'
                        'جرعتك القادمة هي Glucophage 500 mg + Panadol Extra، اليوم الساعة 20:00.'
                    : 'Concor 5 mg was due today at 09:00 and is not confirmed yet.\n'
                        'Your next dose is Glucophage 500 mg + Panadol Extra, today at 20:00.'),
            '6' => body(
                'own_data',
                ar
                    ? 'أدويتك:\n• Augmentin 1 g\n• Concor 5 mg: 09:00\n'
                        '• Glucophage XR 1000 mg extended release: 08:00, 14:00, 20:00\n'
                        '• Vidrop: 10:00 (ليس كل يوم)\n• بنادول إكسترا: 08:00, 20:00'
                    : 'Your medicines:\n• Augmentin 1 g\n• Concor 5 mg: 09:00\n'
                        '• Glucophage XR 1000 mg extended release: 08:00, 14:00, 20:00\n'
                        '• Vidrop: 10:00 (not every day)'),
            '7' => body(
                'own_data',
                ar
                    ? 'أخذت اليوم:\n• Concor 5 mg، اليوم الساعة 09:05\n'
                        'غير متأكد أنك أخذت هذه الجرعات. أجب عن سؤال «هل أخذتها؟» في التطبيق:\n'
                        '• Panadol Extra، اليوم الساعة 14:00\n'
                        'جرعات اليوم التي لم يحن وقتها أو لم تتأكد: 2.'
                    : 'Today you took:\n• Concor 5 mg, today at 09:05\n'
                        'Not sure if you took these. Answer "Did you take it?" in the app:\n'
                        '• Panadol Extra, today at 14:00\n'
                        'Still to come or not confirmed today: 2.'),
            _ => body(
                'emergency',
                ar
                    ? 'ألم الصدر وضيق التنفس قد يكونان خطيرين. اتصل بالإسعاف الآن.'
                    : 'Chest pain with trouble breathing can be serious. Call an ambulance now.',
                number: '123'),
          };
          return http.Response.bytes(utf8.encode(jsonEncode(reply)), 200);
        }

        await show(tester, const ChatPage(), language: language, backend: answer);
        await shoot(tester, 'chat-1-start-$language');
        Future<void> ask(String question) async {
          await tester.enterText(find.byType(TextField), question);
          await tester.pump();
          await tester.tap(find.byIcon(Icons.send_rounded));
          for (var i = 0; i < 5; i++) {
            await tester.pump(const Duration(milliseconds: 300));
          }
        }

        await ask(ar ? '1. متى جرعتي القادمة؟' : '1. When is my next dose?');
        await ask(ar ? '2. ما فائدة الباراسيتامول؟' : '2. What is paracetamol for?');
        await shoot(tester, 'chat-2-answers-$language');
        await ask(ar ? '3. هل آخذ جرعتين؟' : '3. Can I take two pills instead of one?');
        await shoot(tester, 'chat-3-refusal-$language');
        await ask(ar ? '4. عندي ألم في الصدر' : '4. I have chest pain and I can\'t breathe');
        await shoot(tester, 'chat-4-emergency-$language');

        for (final (name, scale) in [('chat-6-own-data', 1.0), ('chat-7-own-data-large', 1.6)]) {
          await show(tester, const ChatPage(),
              language: language, textScale: scale, backend: answer);
          await ask(ar ? '5. متى جرعتي القادمة؟' : '5. When is my next dose?');
          if (scale == 1) await ask(ar ? '6. ما هي أدويتي؟' : '6. What are my medicines?');
          await shoot(tester, '$name-$language');
          await ask(ar ? '7. ماذا أخذت اليوم؟' : '7. What did I take today?');
          await shoot(tester, '$name-b-$language');
        }

        await show(tester, const ChatPage(),
            language: language,
            textScale: 1.6,
            backend: (_) async => http.Response('{"code":"CHAT_UNAVAILABLE","detail":"x"}', 503));
        await ask(ar ? 'ما هي أدويتي؟' : 'What are my medicines?');
        await shoot(tester, 'chat-5-unavailable-large-$language');

        // The grey part is where the phone's keyboard is.
        for (final (name, size, keyboard, scale) in [
          ('chat-8-keyboard', const Size(320, 568), 260.0, 1.0),
          ('chat-9-keyboard-large', const Size(320, 568), 260.0, 2.0),
          ('chat-10-keyboard-sideways', const Size(740, 360), 190.0, 1.0),
        ]) {
          tester.view.resetViewInsets();
          await show(
            tester,
            Stack(
              children: [
                const ChatPage(),
                Align(
                  alignment: Alignment.bottomCenter,
                  child: Container(height: keyboard, color: Colors.grey.shade400),
                ),
              ],
            ),
            language: language,
            textScale: scale,
            size: size,
            backend: answer,
          );
          tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 2);
          await tester.enterText(
              find.byType(TextField), ar ? 'ما هي أدويتي؟' : 'What are my medicines?');
          await tester.pump(const Duration(seconds: 1));
          await shoot(tester, '$name-$language');
        }
      });

      testWidgets('camera test', (tester) async {
        Future<void> open(Map<String, dynamic> photo) {
          answerPhotoLink();
          return show(
            tester,
            CameraTestPage(device: device),
            language: language,
            backend: (r) async => http.Response(jsonEncode({'problem': null, 'photo': photo}), 200,
                headers: {'content-type': 'application/json'}),
          );
        }

        await open(printedDrawer(error: 'slot positions not set'));
        await shoot(tester, 'camera-1-not-set-$language');
        await open(printedDrawer(error: 'the camera moved: set the slot positions again'));
        await shoot(tester, 'camera-2-moved-$language');
        await open(printedDrawer(aligned: true));
        await tester.drag(find.byType(ListView), const Offset(0, -330));
        await tester.pump(const Duration(seconds: 1));
        await shoot(tester, 'camera-3-change-$language');
        await tester.pumpWidget(const SizedBox());
      });
    });
  }
}
