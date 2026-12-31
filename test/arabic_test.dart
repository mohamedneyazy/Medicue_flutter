import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart' show Intl;
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/l10n/strings_ar.dart';
import 'package:mediguard/l10n/tr.dart';
import 'package:mediguard/main.dart' show withAppTextScale;
import 'package:mediguard/pages/add_medicine_page.dart';
import 'package:mediguard/pages/caregiver_dashboard.dart';
import 'package:mediguard/pages/caregivers_page.dart';
import 'package:mediguard/pages/login_page.dart';
import 'package:mediguard/pages/medicine_details_page.dart';
import 'package:mediguard/pages/notifications_page.dart';
import 'package:mediguard/pages/patient_dashboard.dart';
import 'package:mediguard/pages/register_page.dart';
import 'package:mediguard/pages/settings_page.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/theme/app_theme.dart';

import 'layout_smoke_test.dart' as smoke;

// Every main screen in Arabic, right to left, with extra-large text on a
// small phone: fails on overflow, and on any English left on screen.

/// Words that may stay in Latin letters: the brand, people, medicines and
/// other data from the server.
final allowed = RegExp(
  r'MediCue|Medi|Cue|Google|DELETE|English|Wi-Fi|Glucophage|Concor|Augmentin|extended|release|'
  r'Mohamed|Abdelrahman|Rana|Ali|Hassan|Sara|Kitchen|bottle|Africa/Cairo|[\w.]+@[\w.]+|MC-\d+|'
  r'\bmg\b|\bmcg\b|drawer-v1',
);

Future<http.Response> backend(http.Request r) async {
  final path = r.url.path.replaceFirst('/api/v1', '');
  return switch (path) {
    '/caregivers' => smoke.json([
      {
        'id': 'c1',
        'notify_on_missed': true,
        'status': 'pending',
        'created_at': '2026-12-15T10:00:00Z',
        'accepted_at': null,
        'caregiver': {'id': 'u9', 'full_name': 'Sara Ali', 'email': 'sara@example.com'},
      },
    ]),
    '/caregivers/invites' => smoke.json([
      {...smoke.patientLink, 'id': 'l9', 'status': 'pending'},
    ]),
    '/notifications' => smoke.json([
      for (final (i, type) in [
        'caregiver_invite',
        'dose_missed',
        'low_supply',
        'wrong_slot',
        'caregiver_accepted',
      ].indexed)
        {
          'id': '$type:x$i',
          'user_id': 'u1',
          'type': type,
          'created_at': '2026-12-16T0$i:00:00Z',
          'read_at': null,
          'medicine_name': 'Glucophage',
          'slot_number': 1,
          'scheduled_at': '2026-12-16T08:00:00Z',
          'patient_id': type == 'caregiver_invite' ? 'p1' : null,
          'message': 'English text from the server',
          'details': {'patient_name': 'Rana Ali Hassan', 'caregiver_name': 'Sara Ali'},
        },
      for (final reason in ['strip_empty', 'strip_last_pill'])
        {
          'id': 'low_supply:strip:$reason',
          'user_id': 'u1',
          'type': 'low_supply',
          'created_at': '2026-12-16T09:00:00Z',
          'read_at': null,
          'medicine_name': 'Glucophage',
          'slot_number': 1,
          'scheduled_at': null,
          'patient_id': null,
          'message': 'English text from the server',
          'details': {'reason': reason},
        },
    ]),
    _ => smoke.backend(r),
  };
}

void main() {
  setUpAll(() async => initializeDateFormatting());

  setUp(() async {
    await appPrefs.setLanguage('ar');
    await appPrefs.setTextScale(1.3);
    session = AppSession(
      MediCueApi(
        ApiClient(
          baseUrl: 'http://api.test/api/v1',
          tokenStore: MemoryTokenStore(),
          httpClient: MockClient(backend),
        ),
      ),
    );
  });

  tearDown(() async {
    await appPrefs.setLanguage('en');
    await appPrefs.setTextScale(1.0);
    Intl.defaultLocale = 'en';
  });

  /// All text on screen. The surface is tall so lists build every item.
  List<String> texts(WidgetTester tester) => [
    for (final e in find.byType(RichText).evaluate())
      (e.widget as RichText).text.toPlainText(),
    for (final e in find.byType(EditableText).evaluate())
      (e.widget as EditableText).controller.text,
  ];

  final leftovers = <String>{};

  void collect(WidgetTester tester, String screen) {
    for (final t in texts(tester)) {
      final rest = t.replaceAll(allowed, '');
      if (RegExp(r'[A-Za-z]{3,}').hasMatch(rest)) leftovers.add('$screen: $t');
    }
  }

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    int role = 1,
    double height = 2600,
    bool settle = true,
  }) async {
    await tester.binding.setSurfaceSize(Size(360, height));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    session.updateUser(smoke.user(role));
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: buildAppTheme(),
        locale: const Locale('ar'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: withAppTextScale,
        home: page,
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      await tester.pump(const Duration(seconds: 3));
    }
    expect(
      tester.renderObject<RenderBox>(find.byType(Scaffold).first).size.width,
      360,
    );
    expect(Directionality.of(tester.element(find.byType(Scaffold).first)), TextDirection.rtl);
  }

  testWidgets('patient screens', (tester) async {
    await show(tester, const PatientDashboard());
    collect(tester, 'home');
    for (final tab in ['الأدوية', 'السجل', 'الملف']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
      collect(tester, tab);
    }
  });

  testWidgets('patient home on a normal-height phone', (tester) async {
    await show(tester, const PatientDashboard(), height: 740);
    expect(find.byKey(const Key('language-switch')), findsNothing);
  });

  testWidgets('medicine details, add medicine, settings', (tester) async {
    await show(tester, MedicineDetailsPage(medicine: Medicine.fromJson(smoke.medicines[0])));
    collect(tester, 'details');
    await show(tester, const AddMedicinePage(), height: 3200);
    collect(tester, 'add');
    await show(tester, const SettingsPage(), height: 3000);
    collect(tester, 'settings');
  });

  testWidgets('caregiver screens, invites and notifications', (tester) async {
    await show(tester, const CaregiverDashboard(), role: 2);
    expect(find.text('قبول'), findsOneWidget);
    collect(tester, 'caregiver home');
    await tester.tap(find.text('Rana Ali Hassan').last);
    await tester.pumpAndSettle();
    collect(tester, 'patient page');
    await show(tester, const NotificationsPage(), role: 2);
    collect(tester, 'notifications');
    await show(tester, const CaregiversPage());
    expect(find.text('في انتظار قبوله'), findsOneWidget);
    collect(tester, 'my caregivers');
  });

  testWidgets('login and register', (tester) async {
    session.updateUser(smoke.user(1));
    await show(tester, const LoginPage(), settle: false);
    collect(tester, 'login');
    await show(tester, const RegisterPage(), settle: false);
    collect(tester, 'register');
  });

  test('no English left on screen', () {
    expect(leftovers.toList()..sort(), isEmpty);
  });

  test('every Arabic text keeps the placeholders of its English key', () {
    final placeholder = RegExp(r'\{(\w+)\}');
    for (final entry in arabicStrings.entries) {
      final english = placeholder.allMatches(entry.key).map((m) => m[1]).toSet();
      final arabic = placeholder.allMatches(entry.value).map((m) => m[1]).toSet();
      expect(arabic, english, reason: entry.key);
    }
  });

  test('new-strip reminders in Arabic, also without medicine or slot', () {
    String text(String? reason, {String? medicine = 'Concor', int? slot = 2}) =>
        notificationText(AppNotification.fromJson({
          'id': 'low_supply:strip:sl2:2026-12-31',
          'type': 'low_supply',
          'created_at': '2026-12-31T06:10:00Z',
          'medicine_name': medicine,
          'slot_number': slot,
          'message': 'English text from the server',
          'details': {'reason': reason},
        }));

    expect(text('strip_empty'),
        'يبدو أن الخانة 2 فارغة. من فضلك تأكد منها وأضف شريطًا جديدًا من Concor.');
    expect(text('strip_last_pill'),
        'يبدو أنه لم يتبقَّ في الخانة 2 إلا حبة واحدة. من فضلك تأكد منها وأضف شريطًا جديدًا من Concor قريبًا.');
    expect(text('strip_empty', medicine: null, slot: null),
        'يبدو أن إحدى الخانات فارغة. من فضلك تأكد منها وأضف شريطًا جديدًا من دوائك.');
    expect(text('strip_last_pill', medicine: null, slot: null),
        'يبدو أنه لم يتبقَّ في إحدى الخانات إلا حبة واحدة. من فضلك تأكد منها وأضف شريطًا جديدًا من دوائك قريبًا.');
    // The plain alert, and a reason this app doesn't know.
    for (final reason in [null, 'something_new']) {
      expect(text(reason), 'Concor قارب على النفاد في الخانة 2. أعد الملء قريبًا.');
    }
  });

  test('Arabic plurals', () async {
    await appPrefs.setLanguage('ar');
    expect(trCount(1, '{n} pill', '{n} pills'), 'حبة واحدة');
    expect(trCount(2, '{n} pill', '{n} pills'), 'حبتان');
    expect(trCount(5, '{n} pill', '{n} pills'), '5 حبات');
    expect(trCount(12, '{n} pill', '{n} pills'), '12 حبة');
    expect(tr('Slot {slot}', {'slot': 3}), 'الخانة 3');
    await appPrefs.setLanguage('en');
    expect(trCount(1, '{n} pill', '{n} pills'), '1 pill');
    expect(trCount(3, '{n} pill', '{n} pills'), '3 pills');
  });
}
