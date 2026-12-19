import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/services/adherence_stats.dart';
import 'package:mediguard/services/reminders.dart';

Dose dose(DateTime at, String status) => Dose(
  id: '${at.toIso8601String()}-$status',
  scheduleId: 's1',
  medicineId: 'm1',
  medicineName: 'Concor',
  slotNumber: 1,
  scheduledAt: at,
  windowEnd: at.add(const Duration(hours: 1)),
  takenAt: status == DoseStatus.taken ? at : null,
  status: status,
  source: null,
);

void main() {
  group('weekly progress', () {
    final now = DateTime(2026, 12, 16, 20);
    DateTime daysAgo(int n, [int hour = 9]) => DateTime(2026, 12, 16 - n, hour);

    test('percent counts finished doses of the last 7 days only', () {
      final stats = AdherenceStats.fromDoses([
        dose(daysAgo(0), DoseStatus.taken),
        dose(daysAgo(1), DoseStatus.taken),
        dose(daysAgo(2), DoseStatus.missed),
        dose(daysAgo(3), DoseStatus.late),
        dose(daysAgo(0, 22), DoseStatus.pending), // not finished: ignored
        dose(daysAgo(8), DoseStatus.missed), // last week
      ], now: now);
      expect(stats.finishedThisWeek, 4);
      expect(stats.takenThisWeek, 3);
      expect(stats.missedThisWeek, 1);
      expect(stats.weekPercent, 75);
      expect(stats.lastWeekPercent, 0);
    });

    test('streak stops at a missed day; today counts only when all done', () {
      final stats = AdherenceStats.fromDoses([
        dose(daysAgo(0), DoseStatus.taken),
        dose(daysAgo(0, 22), DoseStatus.pending),
        dose(daysAgo(1), DoseStatus.taken),
        dose(daysAgo(2), DoseStatus.taken),
        dose(daysAgo(3), DoseStatus.missed),
        dose(daysAgo(4), DoseStatus.taken),
        dose(daysAgo(5), DoseStatus.taken),
        dose(daysAgo(6), DoseStatus.taken),
        dose(daysAgo(7), DoseStatus.taken),
      ], now: now);
      expect(stats.streak, 2);
      expect(stats.bestStreak, 4);
    });

    test('no doses means no percent', () {
      final stats = AdherenceStats.fromDoses(const [], now: now);
      expect(stats.weekPercent, isNull);
      expect(stats.streak, 0);
    });
  });

  group('phone reminder plan', () {
    const medicine = Medicine(
      id: 'm1',
      catalogId: null,
      name: 'Concor',
      pillsPerDose: 1,
      notes: null,
      isActive: true,
    );

    List<PlannedReminder> plan(Schedule s, DateTime now,
            {int limit = 60, List<Dose> recorded = const []}) =>
        planReminders(
          schedules: [s],
          medicines: {'m1': medicine},
          slotNumbers: {'slot1': 2},
          timezone: 'Africa/Cairo',
          now: now,
          limit: limit,
          recorded: recorded,
        );

    test('a dose already taken early is not reminded again', () {
      const schedule = Schedule(
        id: 's1',
        medicineId: 'm1',
        slotId: 'slot1',
        times: ['20:00'],
        daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
        isActive: true,
      );
      final now = DateTime.utc(2026, 12, 16, 17, 30); // 19:30 in Cairo
      Dose dose(String status) => Dose(
        id: 'd1',
        scheduleId: 's1',
        medicineId: 'm1',
        medicineName: 'Panadol',
        slotNumber: 2,
        scheduledAt: DateTime.utc(2026, 12, 16, 18),
        windowEnd: DateTime.utc(2026, 12, 16, 20),
        takenAt: null,
        status: status,
        source: null,
      );
      final today = DateTime.utc(2026, 12, 16, 18);
      final tomorrow = DateTime.utc(2026, 12, 17, 18);
      expect(plan(schedule, now, recorded: [dose('pending')]).first.at, today);
      expect(plan(schedule, now, recorded: [dose('taken')]).first.at, tomorrow);
      expect(plan(schedule, now, recorded: [dose('skipped')]).first.at, tomorrow);
    });

    test('taking or skipping a dose tells the phone reminders', () async {
      final reminders = _RecordingReminders();
      final api = MediCueApi(
        ApiClient(
          baseUrl: 'http://api.test/api/v1',
          tokenStore: MemoryTokenStore(),
          httpClient: MockClient(
            (r) async => http.Response(
              jsonEncode({
                'id': 'd1',
                'schedule_id': 's1',
                'medicine_id': 'm1',
                'medicine_name': 'Panadol',
                'slot_number': 2,
                'scheduled_at': '2026-12-16T18:00:00Z',
                'window_end': '2026-12-16T20:00:00Z',
                'taken_at': null,
                'status': r.url.path.endsWith('take') ? 'taken' : 'skipped',
                'source': 'app',
              }),
              200,
            ),
          ),
        ),
      );
      AppSession(api, reminders: reminders);
      await api.takeDose('d1');
      await api.skipDose('d1');
      expect(reminders.recorded, ['taken', 'skipped']);
    });

    test('plans future times in the patient timezone, skipping past ones', () {
      // 2026-12-16 10:00 Cairo (UTC+2) = 08:00 UTC.
      final reminders = plan(
        const Schedule(
          id: 's1',
          medicineId: 'm1',
          slotId: 'slot1',
          times: ['08:00', '20:00'],
          daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
          isActive: true,
        ),
        DateTime.utc(2026, 12, 16, 8),
      );
      expect(reminders.first.at, DateTime.utc(2026, 12, 16, 18));
      expect(reminders.first.slotNumber, 2);
      expect(
        reminders.every((r) => r.at.isAfter(DateTime.utc(2026, 12, 16, 8))),
        isTrue,
      );
      expect(reminders.map((r) => r.id).toSet().length, reminders.length);
    });

    test('respects course end, days of week and every-n-days', () {
      final reminders = plan(
        Schedule(
          id: 's1',
          medicineId: 'm1',
          slotId: 'slot1',
          times: const ['09:00'],
          daysOfWeek: const [1, 2, 3, 4, 5, 6, 7],
          isActive: true,
          startDate: DateTime(2026, 12, 16),
          endDate: DateTime(2026, 12, 20),
          everyNDays: 2,
        ),
        DateTime.utc(2026, 12, 16, 0),
      );
      expect(reminders.map((r) => r.at.toUtc().day).toList(), [16, 18, 20]);
    });

    test('stopped schedules give no reminders and the limit is kept', () {
      const off = Schedule(
        id: 's1',
        medicineId: 'm1',
        slotId: 'slot1',
        times: ['09:00'],
        daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
        isActive: false,
      );
      expect(plan(off, DateTime.utc(2026, 12, 16)), isEmpty);
      const many = Schedule(
        id: 's1',
        medicineId: 'm1',
        slotId: 'slot1',
        times: ['06:00', '09:00', '12:00', '15:00', '18:00', '21:00'],
        daysOfWeek: [1, 2, 3, 4, 5, 6, 7],
        isActive: true,
      );
      expect(plan(many, DateTime.utc(2026, 12, 16), limit: 10).length, 10);
    });
  });
}

class _RecordingReminders extends NoPhoneReminders {
  final List<String> recorded = [];
  @override
  Future<void> doseRecorded(Dose dose) async => recorded.add(dose.status);
}
