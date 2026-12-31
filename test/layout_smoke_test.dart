import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/add_medicine_page.dart';
import 'package:mediguard/pages/caregiver_dashboard.dart';
import 'package:mediguard/pages/medicine_details_page.dart';
import 'package:mediguard/pages/notifications_page.dart';
import 'package:mediguard/pages/patient_dashboard.dart';
import 'package:mediguard/pages/settings_page.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:mediguard/main.dart' show supportedLocales;
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/theme/app_theme.dart';

// Every main screen on a small phone (360 x 740) with realistic data:
// fails on any overflow or build error.

http.Response json(Object? body) =>
    http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});

final now = DateTime.now().toUtc();
String iso(DateTime d) => d.toIso8601String();
String day(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

Map<String, dynamic> dose(String id, String status, int hoursFromNow, {String med = 'm1'}) => {
  'id': id,
  'schedule_id': 'sc1',
  'medicine_id': med,
  'medicine_name': med == 'm1' ? 'Glucophage 500 mg extended release' : 'Concor 5 mg',
  'slot_number': med == 'm1' ? 1 : 2,
  'scheduled_at': iso(now.add(Duration(hours: hoursFromNow))),
  'window_end': iso(now.add(Duration(hours: hoursFromNow + 2))),
  'taken_at': status == 'taken' || status == 'late' ? iso(now) : null,
  'status': status,
  'source': status == 'taken' ? 'device' : null,
  'verified_by': status == 'taken' ? 'camera' : null,
  'confidence': status == 'taken' ? 0.9 : null,
  'needs_confirmation': false,
};

final medicines = [
  {
    'id': 'm1',
    'catalog_id': null,
    'name': 'Glucophage 500 mg extended release',
    'pills_amount_taken': 2,
    'notes': '500 mg • Tablet • After food',
    'is_active': true,
    'archived_at': null,
  },
  {
    'id': 'm2',
    'catalog_id': null,
    'name': 'Concor 5 mg',
    'pills_amount_taken': 1,
    'notes': null,
    'is_active': true,
    'archived_at': null,
  },
  {
    'id': 'm3',
    'catalog_id': null,
    'name': 'Augmentin 1 g',
    'pills_amount_taken': 1,
    'notes': null,
    'is_active': false,
    'archived_at': '2026-11-20T10:00:00Z',
  },
];

final schedule = {
  'id': 'sc1',
  'medicine_id': 'm1',
  'slot_id': 'sl1',
  'times': ['08:00', '14:00', '20:00'],
  'days_of_week': [1, 3, 5],
  'start_date': day(now.subtract(const Duration(days: 3))),
  'end_date': day(now.add(const Duration(days: 10))),
  'every_n_days': 2,
  'is_active': true,
};

final adherence = {
  'taken': 20,
  'late': 3,
  'missed': 2,
  'skipped': 1,
  'pending': 1,
  'total': 26,
  'adherence_percent': 88.5,
  'on_time_percent': 76.9,
  'start_day': day(now.subtract(const Duration(days: 6))),
  'end_day': day(now),
  'by_medicine': [
    {
      'medicine_id': 'm1',
      'medicine_name': 'Glucophage 500 mg extended release',
      'taken': 12,
      'late': 2,
      'missed': 1,
      'skipped': 0,
      'pending': 1,
      'total': 15,
      'adherence_percent': 93.3,
      'on_time_percent': 80.0,
    },
    {
      'medicine_id': 'm2',
      'medicine_name': 'Concor 5 mg',
      'taken': 8,
      'late': 1,
      'missed': 1,
      'skipped': 1,
      'pending': 0,
      'total': 11,
      'adherence_percent': 81.8,
      'on_time_percent': 72.7,
    },
  ],
};

final device = {
  'id': 'dev1',
  'serial_number': 'MC-0001',
  'name': 'Kitchen bottle',
  'firmware_version': '1.0',
  'last_seen_at': null,
  'is_online': true,
  'hardware_version': 'drawer-v1',
  'camera_enabled': true,
};

final slots = [
  {
    'id': 'sl1',
    'slot_number': 1,
    'medicine_id': 'm1',
    'medicine_name': 'Glucophage',
    'pills_remaining': 20,
  },
  {'id': 'sl2', 'slot_number': 2, 'medicine_id': null, 'medicine_name': null, 'pills_remaining': 0},
];

final patientLink = {
  'id': 'l1',
  'notify_on_missed': true,
  'patient': {
    'id': 'p1',
    'full_name': 'Rana Ali Hassan',
    'email': 'rana.ali.hassan@example.com',
    'phone_number': '+201001234567',
    'timezone': 'Africa/Cairo',
  },
};

Future<http.Response> backend(http.Request r) async {
  final path = r.url.path.replaceFirst('/api/v1', '');
  return switch (path) {
    '/doses/today' || '/caregivers/patients/p1/doses/today' => json([
      dose('t1', 'taken', -5),
      dose('t2', 'pending', 2),
      dose('t3', 'pending', 6, med: 'm2'),
    ]),
    '/doses' || '/caregivers/patients/p1/doses' => json([
      for (var i = 1; i < 8; i++) ...[
        dose('h$i', i == 3 ? 'missed' : 'taken', -24 * i),
        dose('g$i', i == 5 ? 'late' : 'taken', -24 * i + 3, med: 'm2'),
      ],
    ]),
    '/doses/adherence' || '/caregivers/patients/p1/adherence' => json(adherence),
    '/medicines' => json(medicines),
    '/medicines/m1' => json(medicines[0]),
    '/schedules' => json([schedule]),
    '/devices' => json([device]),
    '/devices/dev1/slots' => json(slots),
    '/notifications/unread-count' => json({'unread': 3}),
    '/notifications' => json([
      for (final reason in ['strip_empty', 'strip_last_pill'])
        {
          'id': 'low_supply:strip:$reason',
          'user_id': 'u1',
          'type': 'low_supply',
          'created_at': iso(now),
          // Read, so the bar has no "Mark all read": the wide test font can't fit it in Arabic at 320 dp.
          'read_at': iso(now),
          'medicine_name': 'Glucophage 500 mg extended release',
          'slot_number': 1,
          'scheduled_at': null,
          'patient_id': null,
          'details': {'reason': reason},
        },
    ]),
    '/users/me/settings' => json({
      'snooze_min': 10,
      'missed_after_min': 90,
      'low_supply_pills': 5,
      'buzzer': true,
      'led_color': 'purple',
      'quiet_hours_start': '22:00:00',
      'quiet_hours_end': '07:00:00',
    }),
    '/caregivers/patients' => json([patientLink]),
    _ => json([]),
  };
}

AppUser user(int role) => AppUser.fromJson({
  'id': 'u1',
  'email': 'mohamed.long.email.address@example.com',
  'full_name': 'Mohamed Abdelrahman',
  'timezone': 'Africa/Cairo',
  'role': role,
  'phone_number': null,
  'created_at': '2026-11-01T10:00:00Z',
  'photo_consent_at': null,
});

void main() {
  setUp(() {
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

  Future<void> show(
    WidgetTester tester,
    Widget page, {
    int role = 1,
    Size size = const Size(360, 740),
    double textScale = 1.0,
    String language = 'en',
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await appPrefs.setLanguage(language);
    addTearDown(() => appPrefs.setLanguage('en'));
    session.updateUser(user(role));
    await tester.pumpWidget(
      MaterialApp(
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
      ),
    );
    await tester.pumpAndSettle();
  }

  // The screens that broke before were all the same shape: a row whose label
  // could not shrink. Nothing showed at 360 dp and normal text, which is all
  // the tests above use, so check the small screen and the big text as well.
  // Arabic is in here because its words are longer in several places.
  for (final size in [const Size(320, 740), const Size(360, 740)]) {
    for (final scale in [1.0, 1.3]) {
      for (final language in ['en', 'ar']) {
        final name = '${size.width.round()} dp, text x$scale, $language';

        testWidgets('patient dashboard fits: $name', (tester) async {
          await show(
            tester,
            const PatientDashboard(),
            size: size,
            textScale: scale,
            language: language,
          );
        });

        testWidgets('medicine details fits: $name', (tester) async {
          await show(
            tester,
            MedicineDetailsPage(medicine: Medicine.fromJson(medicines[0])),
            size: size,
            textScale: scale,
            language: language,
          );
        });

        testWidgets('new-strip reminders fit: $name', (tester) async {
          await show(
            tester,
            const NotificationsPage(),
            size: size,
            textScale: scale,
            language: language,
          );
          expect(find.byIcon(Icons.inventory_2_outlined), findsNWidgets(2));
        });
      }
    }
  }

  testWidgets('patient dashboard, all four tabs', (tester) async {
    await show(tester, const PatientDashboard());
    expect(find.text('Next Medication'), findsOneWidget);
    for (final tab in ['Medicines', 'History', 'Profile', 'Home']) {
      await tester.tap(find.text(tab).last);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Medicines').last);
    await tester.pumpAndSettle();
    // It starts under the Add button; the page scrolls it clear, as a user would.
    final stopped = find.textContaining('Stopped medicines');
    await tester.drag(find.byType(ListView), const Offset(0, -600));
    await tester.pumpAndSettle();
    expect(
      tester.getRect(stopped).overlaps(tester.getRect(find.byType(FloatingActionButton))),
      isFalse,
      reason: 'the page must leave room to scroll the row past the Add button',
    );
    await tester.tap(stopped);
    await tester.pumpAndSettle();
    expect(find.text('Augmentin 1 g'), findsOneWidget);
  });

  testWidgets('medicine details', (tester) async {
    await show(tester, MedicineDetailsPage(medicine: Medicine.fromJson(medicines[0])));
    expect(find.textContaining('Day 4 of 14'), findsOneWidget);
  });

  testWidgets('add medicine with an interval repeat', (tester) async {
    await show(tester, const AddMedicinePage());
    await tester.scrollUntilVisible(
      find.text('Interval'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.tap(find.text('Interval'));
    await tester.pumpAndSettle();
    expect(find.text('2'), findsWidgets);
  });

  testWidgets('settings', (tester) async {
    await show(tester, const SettingsPage());
    // The page is longer than the screen, so scroll to the snooze value.
    await tester.scrollUntilVisible(
      find.text('1 h 30 min'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1 h 30 min'), findsOneWidget);
  });


  testWidgets('settings keeps no empty strip where the save button would be', (tester) async {
    await show(tester, const SettingsPage());

    // Nothing has been changed yet, so there is nothing to save. Sliding the
    // button out of sight used to leave its height behind: a dead strip at the
    // bottom with the page squeezed and clipped above it.
    final bar = tester.getSize(
      find.descendant(
        of: find.byType(Scaffold),
        matching: find.byType(AnimatedSize),
      ),
    );

    expect(bar.height, 0, reason: 'the save bar must take no room until there is something to save');
  });

  testWidgets('caregiver dashboard, patient tabs and profile', (tester) async {
    await show(tester, const CaregiverDashboard(), role: 2);
    await tester.tap(find.text('Rana Ali Hassan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('My profile'));
    await tester.pumpAndSettle();
    expect(find.text('Missed-dose alerts'), findsOneWidget);
  });
}
