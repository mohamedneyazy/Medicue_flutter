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
import 'package:mediguard/pages/notifications_page.dart';
import 'package:mediguard/pages/settings_page.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/widgets/ui_helpers.dart';

const base = 'http://api.test/api/v1';

http.Response json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

MediCueApi apiWith(Future<http.Response> Function(http.Request) handler) => MediCueApi(
  ApiClient(baseUrl: base, tokenStore: MemoryTokenStore(), httpClient: MockClient(handler)),
);

Map<String, dynamic> catalogJson(int id, String name, String strength, String? form) => {
  'id': id,
  'name': name,
  'generic_name': null,
  'strength': strength,
  'form': form,
  'uses': 'Test use.',
  'warnings': 'Test warning.',
};

void main() {
  group('strength', () {
    test('parses single and combination strengths', () {
      expect(parseStrength('500 mg'), ('500', 'mg'));
      expect(parseStrength('100 mcg'), ('100', 'mcg'));
      expect(parseStrength('50/1000 mg'), ('50/1000', 'mg'));
      expect(parseStrength('0.25 mg'), ('0.25', 'mg'));
      expect(parseStrength('two spoons'), isNull);
      expect(parseStrength(null), isNull);
    });

    test('shows the total for one dose', () {
      expect(doseTotalText(1, '500', 'mg'), '1 pill of 500 mg per dose');
      expect(doseTotalText(2, '500', 'mg'), '2 pills × 500 mg = 1000 mg per dose');
      expect(doseTotalText(2, '0.125', 'mg'), '2 pills × 0.125 mg = 0.25 mg per dose');
      expect(doseTotalText(2, '50/1000', 'mg'), '2 pills of 50/1000 mg per dose');
    });
  });

  test('catalog search keeps pills only', () async {
    final api = apiWith(
      (r) async => json([
        catalogJson(1, 'Glucophage', '500 mg', 'tablet'),
        catalogJson(2, 'Ventolin', '100 mcg/dose', 'inhaler'),
        catalogJson(3, 'Controloc', '40 mg', 'gastro-resistant tablet'),
        catalogJson(4, 'Some capsule', '20 mg', 'Capsule'),
        catalogJson(5, 'Some syrup', '5 mg/5 ml', 'syrup'),
        catalogJson(6, 'No form', '10 mg', null),
      ]),
    );
    final items = await api.searchCatalog('so');
    expect(items.map((i) => i.id), [1, 3, 4, 6]);
  });

  test('missed-dose notifications say not to double up', () {
    final local = AppNotification.fromJson({
      'id': 'n1',
      'type': 'dose_missed',
      'medicine_name': 'Concor',
      'created_at': '2026-12-16T08:00:00Z',
    });
    expect(notificationText(local), contains("Don't take a double dose"));

    final oldServer = AppNotification.fromJson({
      'id': 'n2',
      'type': 'dose_missed',
      'medicine_name': 'Concor',
      'message': 'You missed Concor.',
      'created_at': '2026-12-16T08:00:00Z',
    });
    expect(notificationText(oldServer), 'You missed Concor. $missedDoseAdvice');

    final newServer = AppNotification.fromJson({
      'id': 'n3',
      'type': 'dose_missed',
      'medicine_name': 'Concor',
      'message': "You missed Concor. Don't take a double dose to make up for it.",
      'created_at': '2026-12-16T08:00:00Z',
    });
    expect(
      'double dose'.allMatches(notificationText(newServer)).length,
      1,
      reason: 'the advice is not added twice',
    );
  });

  group('widgets', () {
    Future<void> tall(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }

    testWidgets('add medicine: pills only, strength is picked', (tester) async {
      await tall(tester);
      session = AppSession(apiWith((r) async => json([])));
      await tester.pumpWidget(const MaterialApp(home: AddMedicinePage()));
      await tester.pumpAndSettle();

      expect(find.text('Strength of one pill'), findsOneWidget);
      expect(find.text('e.g. 500 mg'), findsNothing); // no free-text dosage
      expect(find.text('The MediCue bottle holds tablets and capsules only.'), findsOneWidget);

      // The type list has tablets and capsules only.
      await tester.tap(find.text('Tablet'));
      await tester.pumpAndSettle();
      expect(find.text('Capsule'), findsWidgets);
      for (final gone in ['Syrup', 'Drops', 'Injection', 'Other']) {
        expect(find.text(gone), findsNothing);
      }
      await tester.tap(find.text('Capsule').last);
      await tester.pumpAndSettle();

      // Saving without a strength asks for one.
      await tester.tap(find.text('Save Medicine'));
      await tester.pumpAndSettle();
      expect(find.text('Choose the strength'), findsOneWidget);

      // Pick 0.5 mg and 2 pills: the total shows.
      await tester.tap(find.byKey(const ValueKey('strength-amount-null')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('0.5').last);
      await tester.pumpAndSettle();
      expect(find.text('1 pill of 0.5 mg per dose'), findsOneWidget);
      await tester.tap(find.text('1').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('2').last);
      await tester.pumpAndSettle();
      expect(find.text('2 pills × 0.5 mg = 1 mg per dose'), findsOneWidget);
    });

    testWidgets('settings: shows the medical disclaimer', (tester) async {
      await tall(tester);
      session = AppSession(
        apiWith(
          (r) async => json({
            'snooze_min': 10,
            'missed_after_min': 60,
            'low_supply_pills': 5,
            'buzzer': true,
            'led_color': 'blue',
            'quiet_hours_start': null,
            'quiet_hours_end': null,
          }),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
      await tester.pumpAndSettle();
      final text = tester.widget<Text>(find.byKey(const Key('settings-disclaimer'))).data!;
      expect(text, startsWith(medicalDisclaimer));
    });
  });
}
