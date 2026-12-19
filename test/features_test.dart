import 'dart:convert';

import 'package:flutter/material.dart' hide RepeatMode; // ours is in schedule_editor.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/caregivers_page.dart';
import 'package:mediguard/pages/dose_history_page.dart';
import 'package:mediguard/pages/medicine_details_page.dart';
import 'package:mediguard/pages/notifications_page.dart';
import 'package:mediguard/pages/settings_page.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/widgets/dose_tile.dart';
import 'package:mediguard/widgets/schedule_editor.dart';

const base = 'http://api.test/api/v1';

http.Response json(Object? body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

Map<String, dynamic> medicineJson({bool active = true}) => {
  'id': 'm1',
  'catalog_id': null,
  'name': 'Glucophage 500 mg',
  'pills_amount_taken': 1,
  'notes': 'After food',
  'is_active': active,
  'archived_at': active ? null : '2026-12-01T10:00:00Z',
};

Map<String, dynamic> scheduleJson({String? endDate = '2026-12-20', int everyN = 2}) => {
  'id': 'sc1',
  'medicine_id': 'm1',
  'slot_id': 'sl1',
  'times': ['08:00', '20:00'],
  'days_of_week': [1, 2, 3, 4, 5, 6, 7],
  'start_date': '2026-12-01',
  'end_date': endDate,
  'every_n_days': everyN,
  'is_active': true,
};

Map<String, dynamic> doseJson(String id, String status, {String medicineId = 'm1'}) => {
  'id': id,
  'schedule_id': 'sc1',
  'medicine_id': medicineId,
  'medicine_name': medicineId == 'm1' ? 'Glucophage 500 mg' : 'Concor 5 mg',
  'slot_number': 1,
  'scheduled_at': '2026-12-10T06:00:00Z',
  'window_end': '2026-12-10T08:00:00Z',
  'taken_at': status == 'taken' ? '2026-12-10T06:05:00Z' : null,
  'status': status,
  'source': status == 'taken' ? 'app' : null,
  'verified_by': status == 'taken' ? 'app' : null,
  'confidence': null,
  'needs_confirmation': false,
};

Map<String, dynamic> adherenceJson() => {
  'taken': 3,
  'late': 1,
  'missed': 1,
  'skipped': 0,
  'pending': 0,
  'total': 5,
  'adherence_percent': 80.0,
  'on_time_percent': 60.0,
  'start_day': '2026-12-07',
  'end_day': '2026-12-13',
  'by_medicine': [
    {
      'medicine_id': 'm1',
      'medicine_name': 'Glucophage 500 mg',
      'taken': 2,
      'late': 1,
      'missed': 0,
      'skipped': 0,
      'pending': 0,
      'total': 3,
      'adherence_percent': 100.0,
      'on_time_percent': 66.7,
    },
    {
      'medicine_id': 'm2',
      'medicine_name': 'Concor 5 mg',
      'taken': 1,
      'late': 0,
      'missed': 1,
      'skipped': 0,
      'pending': 0,
      'total': 2,
      'adherence_percent': 50.0,
      'on_time_percent': 50.0,
    },
  ],
};

const settingsJson = {
  'snooze_min': 10,
  'missed_after_min': 60,
  'low_supply_pills': 5,
  'buzzer': true,
  'led_color': 'blue',
  'quiet_hours_start': null,
  'quiet_hours_end': null,
};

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

  String pathOf(http.Request r) => r.url.path.replaceFirst('/api/v1', '');

  group('API calls', () {
    test('createSchedule sends end date and every N days', () async {
      final api = MediCueApi(clientWith((r) async => json(scheduleJson(), 201)));
      await api.createSchedule(
        medicineId: 'm1',
        slotId: 'sl1',
        times: ['08:00'],
        startDate: DateTime(2026, 12, 1),
        endDate: DateTime(2026, 12, 14),
        everyNDays: 3,
      );
      final body = jsonDecode(requests.single.body);
      expect(body['end_date'], '2026-12-14');
      expect(body['every_n_days'], 3);
    });

    test('updateSchedule clears the end date with an explicit null', () async {
      final api = MediCueApi(clientWith((r) async => json(scheduleJson(endDate: null))));
      final s = await api.updateSchedule('sc1', times: ['09:00'], clearEndDate: true);
      final r = requests.single;
      expect(r.method, 'PATCH');
      expect(pathOf(r), '/schedules/sc1');
      expect(jsonDecode(r.body), {
        'times': ['09:00'],
        'end_date': null,
      });
      expect(s.endDate, isNull);
    });

    test('deleteSchedule, deleteAccount and the alert switch use the right verbs', () async {
      final api = MediCueApi(
        clientWith(
          (r) async =>
              r.method == 'PATCH'
                  ? json({
                    'id': 'l1',
                    'notify_on_missed': false,
                    'caregiver': {'id': 'c', 'full_name': 'A', 'email': 'a@x.io'},
                  })
                  : http.Response('', 204),
        ),
      );
      await api.deleteSchedule('sc1');
      await api.setNotifyOnMissed('l1', false);
      await api.deleteAccount();
      expect(requests.map((r) => '${r.method} ${pathOf(r)}'), [
        'DELETE /schedules/sc1',
        'PATCH /caregivers/l1',
        'DELETE /users/me',
      ]);
      expect(jsonDecode(requests[1].body), {'notify_on_missed': false});
    });

    test('settings: only changed fields, and quiet hours cleared with nulls', () async {
      final api = MediCueApi(clientWith((r) async => json(settingsJson)));
      await api.updateSettings(snoozeMin: 5, clearQuietHours: true);
      expect(jsonDecode(requests.single.body), {
        'snooze_min': 5,
        'quiet_hours_start': null,
        'quiet_hours_end': null,
      });
    });

    test('patient history and archived medicines pass their query', () async {
      final api = MediCueApi(clientWith((r) async => json([])));
      await api.patientDoses('p1', from: DateTime(2026, 11, 1), to: DateTime(2026, 11, 30));
      await api.medicines(includeArchived: true);
      expect(
        requests[0].url.toString(),
        '$base/caregivers/patients/p1/doses?from=2026-11-01&to=2026-11-30',
      );
      expect(requests[1].url.queryParameters, {'include_archived': 'true'});
    });
  });

  group('models', () {
    test('adherence by medicine, schedule course and notification details parse', () {
      final a = Adherence.fromJson(adherenceJson());
      expect(a.byMedicine.map((m) => m.medicineName), ['Glucophage 500 mg', 'Concor 5 mg']);
      expect(a.startDay, DateTime(2026, 12, 7));

      final s = Schedule.fromJson(scheduleJson());
      expect(s.endDate, DateTime(2026, 12, 20));
      expect(s.everyNDays, 2);

      final n = AppNotification.fromJson({
        'id': 'wrong_slot:x',
        'user_id': 'u1',
        'type': 'wrong_slot',
        'created_at': '2026-12-10T06:00:00Z',
        'read_at': null,
        'medicine_name': 'Concor',
        'slot_number': 2,
        'scheduled_at': null,
        'patient_id': null,
        'details': {'due_medicine_name': 'Glucophage', 'due_slot_number': 1},
        'message': 'You opened slot 2.',
      });
      expect(n.dueMedicineName, 'Glucophage');
      expect(n.dueSlotNumber, 1);
    });

    test('a schedule draft turns into the backend fields', () {
      final d = ScheduleDraft.fromSchedule(Schedule.fromJson(scheduleJson()));
      expect(d.repeat, RepeatMode.everyNDays);
      expect(d.everyN, 2);
      expect(d.timeStrings, ['08:00', '20:00']);
      d.repeat = RepeatMode.weekdays;
      d.weekdays = {5, 1};
      expect(d.daysOfWeek, [1, 5]);
      expect(d.everyN, 1);
      d.endDate = DateTime(2026, 11, 1);
      expect(d.validate(), isNotNull); // ends before it starts
    });
  });

  group('widgets', () {
    // A tall screen so lazily built lists show everything.
    Future<void> tall(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(800, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
    }

    testWidgets('settings: changes show Save, which sends PUT', (tester) async {
      await tall(tester);
      session = AppSession(MediCueApi(clientWith((r) async => json(settingsJson))));
      await tester.pumpWidget(const MaterialApp(home: SettingsPage()));
      await tester.pumpAndSettle();
      expect(find.text('10 min'), findsOneWidget);

      await tester.tap(find.text('Buzzer')); // buzzer off
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save changes'));
      await tester.pumpAndSettle();

      final put = requests.singleWhere((r) => r.method == 'PUT');
      expect(jsonDecode(put.body)['buzzer'], false);
    });

    testWidgets('medicine details: schedules show, delete asks then calls DELETE', (tester) async {
      session = AppSession(
        MediCueApi(
          clientWith((r) async {
            final path = pathOf(r);
            if (r.method == 'DELETE') return http.Response('', 204);
            return switch (path) {
              '/medicines/m1' => json(medicineJson()),
              '/schedules' => json([scheduleJson()]),
              '/doses/adherence' => json(adherenceJson()),
              '/doses' => json([doseJson('d1', 'taken')]),
              _ => json([]),
            };
          }),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(home: MedicineDetailsPage(medicine: Medicine.fromJson(medicineJson()))),
      );
      await tester.pumpAndSettle();

      expect(find.text('Glucophage 500 mg'), findsWidgets);
      expect(find.text('8:00 AM'), findsOneWidget);
      expect(find.textContaining('Every other day'), findsOneWidget);
      expect(find.text('100%'), findsOneWidget); // this medicine's 30-day adherence

      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(find.text('Delete these reminders?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();

      expect(requests.where((r) => r.method == 'DELETE').map(pathOf), ['/schedules/sc1']);
    });

    testWidgets('history: per-medicine rows and status filter', (tester) async {
      await tall(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: DoseHistoryView(
              loadDoses:
                  (from, to) async => [
                    Dose.fromJson(doseJson('d1', 'taken')),
                    Dose.fromJson(doseJson('d2', 'missed', medicineId: 'm2')),
                  ],
              loadAdherence: (from, to) async => Adherence.fromJson(adherenceJson()),
              doseTile: (d) => DoseTile(d),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Concor 5 mg'), findsWidgets);
      expect(find.text('80%'), findsOneWidget);

      await tester.tap(find.text('Missed 1'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(DoseTile, 'Glucophage 500 mg'), findsNothing);
      expect(find.widgetWithText(DoseTile, 'Concor 5 mg'), findsOneWidget);
    });

    testWidgets('my caregivers: the alert switch patches the link', (tester) async {
      var notify = true;
      session = AppSession(
        MediCueApi(
          clientWith((r) async {
            if (r.method == 'PATCH') {
              notify = jsonDecode(r.body)['notify_on_missed'] as bool;
            }
            return json(
              r.method == 'PATCH'
                  ? {}
                  : [
                    {
                      'id': 'l1',
                      'notify_on_missed': notify,
                      'caregiver': {'id': 'c1', 'full_name': 'Omar', 'email': 'omar@example.com'},
                    },
                  ],
            );
          }),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: CaregiversPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('notify-switch-l1')));
      await tester.pumpAndSettle();
      final patch = requests.singleWhere((r) => r.method == 'PATCH');
      expect(pathOf(patch), '/caregivers/l1');
      expect(jsonDecode(patch.body), {'notify_on_missed': false});
    });

    testWidgets('notifications: wrong_slot shows the slot that was due', (tester) async {
      session = AppSession(
        MediCueApi(
          clientWith((r) async {
            if (r.url.path.endsWith('/read')) return json({});
            return json([
              {
                'id': 'wrong_slot:d1',
                'user_id': 'u1',
                'type': 'wrong_slot',
                'created_at': '2026-12-10T06:10:00Z',
                'read_at': null,
                'medicine_name': 'Concor',
                'slot_number': 2,
                'scheduled_at': null,
                'patient_id': null,
                'details': {'due_medicine_name': 'Glucophage', 'due_slot_number': 1},
                'message': 'You took Concor, but it isn’t due now.',
              },
            ]);
          }),
        ),
      );
      await tester.pumpWidget(const MaterialApp(home: NotificationsPage()));
      await tester.pumpAndSettle();

      expect(find.text('Due: Glucophage • slot 1'), findsOneWidget);
      await tester.tap(find.text('You took Concor, but it isn’t due now.'));
      await tester.pumpAndSettle();
      expect(find.text('Wrong slot opened'), findsOneWidget);
      expect(find.byType(SlotMap), findsOneWidget);
    });
  });
}
