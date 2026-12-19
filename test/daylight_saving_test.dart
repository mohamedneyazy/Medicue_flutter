import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/services/adherence_stats.dart';
import 'package:mediguard/widgets/ui_helpers.dart';

/// Day totals are keyed by local midnight. Stepping back with a Duration is an
/// exact number of hours, so across a clock change it lands at 23:00 or 01:00
/// and never matches a key: the streak stopped at that day and the week strip
/// showed it blank, for the few days after each change.
///
/// Egypt moves its clocks on 24 April and 30 October 2026, and these tests cross
/// both. On a machine set to a zone without daylight saving they still check the
/// calendar arithmetic, but they cannot fail the old way — the bug needs a zone
/// that changes.

const _springForward = (2026, 4, 24); // clocks go forward
const _fallBack = (2026, 10, 30); // clocks go back

Dose _taken(DateTime day) => Dose(
  id: 'd${day.toIso8601String()}',
  scheduleId: 's1',
  medicineId: 'm1',
  medicineName: 'Concor',
  slotNumber: 1,
  scheduledAt: DateTime(day.year, day.month, day.day, 9).toUtc(),
  windowEnd: DateTime(day.year, day.month, day.day, 11).toUtc(),
  takenAt: DateTime(day.year, day.month, day.day, 9, 5).toUtc(),
  status: DoseStatus.taken,
  source: 'app',
);

void main() {
  group('daysBack', () {
    test('lands on the start of the right date, over a clock change', () {
      for (final (y, m, d) in [_springForward, _fallBack]) {
        final after = DateTime(y, m, d + 2);

        for (var back = 0; back <= 5; back++) {
          final day = daysBack(after, back);

          // The same value the key is built from, which is what has to match.
          // Not always midnight: on the morning the clocks go forward there is
          // no 00:00 at all — Egypt jumps from 23:59 to 01:00 — and both sides
          // land on 01:00 together.
          expect(day, DateTime(y, m, d + 2 - back));
          expect(day, dateOnly(day));
        }
      }
    });

    test('keys made this way match keys made from a date', () {
      // This is the comparison that failed: the strip and the streak look days
      // up by stepping back, the totals are stored by date.
      for (final (y, m, d) in [_springForward, _fallBack]) {
        final today = DateTime(y, m, d + 1);
        final byDay = {for (var i = 0; i < 4; i++) dateOnly(DateTime(y, m, d + 1 - i)): i};

        for (var back = 0; back < 4; back++) {
          expect(byDay[daysBack(today, back)], back, reason: '$back days before $today was not found');
        }
      }
    });
  });

  group('calendarDays', () {
    test('counts both ends, over a clock change', () {
      expect(calendarDays(DateTime(2026, 4, 22), DateTime(2026, 4, 26)), 5);
      expect(calendarDays(DateTime(2026, 10, 28), DateTime(2026, 11, 1)), 5);
    });

    test('one day is one day', () {
      expect(calendarDays(DateTime(2026, 4, 24), DateTime(2026, 4, 24)), 1);
    });

    test('a 14-day course stays 14 days across the change', () {
      expect(calendarDays(DateTime(2026, 4, 18), DateTime(2026, 5, 1)), 14);
    });
  });

  group('a streak', () {
    test('is not broken by the clocks going forward', () {
      final today = DateTime(_springForward.$1, _springForward.$2, _springForward.$3 + 1);
      final doses = [for (var back = 0; back < 6; back++) _taken(daysBack(today, back))];

      final stats = AdherenceStats.fromDoses(doses, now: today);

      expect(stats.streak, 6, reason: 'every one of the six days was taken');
    });

    test('is not broken by the clocks going back', () {
      final today = DateTime(_fallBack.$1, _fallBack.$2, _fallBack.$3 + 1);
      final doses = [for (var back = 0; back < 6; back++) _taken(daysBack(today, back))];

      final stats = AdherenceStats.fromDoses(doses, now: today);

      expect(stats.streak, 6);
    });
  });
}
