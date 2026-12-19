import '../models/models.dart';
import '../widgets/ui_helpers.dart';

/// Weekly adherence and streaks, worked out from a list of doses (the last 30
/// days or so). Days are the phone's local days.
///
/// * Adherence % counts finished doses only, like the server:
///   (taken + late) / (taken + late + missed + skipped).
/// * A day counts towards the streak when at least one dose was taken and
///   none was missed. Skipped doses don't break it. Today counts once all of
///   today's doses are taken; until then it neither adds nor breaks.
class AdherenceStats {
  /// The last 7 days including today; null when no dose has finished yet.
  final int? weekPercent;

  /// The 7 days before those; null when no dose finished then.
  final int? lastWeekPercent;
  final int takenThisWeek;
  final int finishedThisWeek;
  final int missedThisWeek;

  /// Days in a row up to today.
  final int streak;

  /// The longest run of good days in the doses given.
  final int bestStreak;

  const AdherenceStats({
    required this.weekPercent,
    required this.lastWeekPercent,
    required this.takenThisWeek,
    required this.finishedThisWeek,
    required this.missedThisWeek,
    required this.streak,
    required this.bestStreak,
  });

  /// Change against the week before, in points; null if either is unknown.
  int? get change =>
      weekPercent == null || lastWeekPercent == null ? null : weekPercent! - lastWeekPercent!;

  factory AdherenceStats.fromDoses(Iterable<Dose> doses, {DateTime? now}) {
    final today = _day(now ?? DateTime.now());
    final byDay = <DateTime, List<Dose>>{};
    for (final d in doses) {
      byDay.putIfAbsent(_day(d.scheduledAt.toLocal()), () => []).add(d);
    }

    (int taken, int finished, int missed) week(int fromBack, int toBack) {
      var taken = 0, finished = 0, missed = 0;
      for (var back = fromBack; back <= toBack; back++) {
        for (final d in byDay[daysBack(today, back)] ?? const <Dose>[]) {
          if (d.isPending) continue;
          finished++;
          if (d.isDone) taken++;
          if (d.status == DoseStatus.missed) missed++;
        }
      }
      return (taken, finished, missed);
    }

    int? percent((int, int, int) w) => w.$2 == 0 ? null : (w.$1 * 100 / w.$2).round();

    final thisWeek = week(0, 6);
    final lastWeek = week(7, 13);

    // good: the day counts; null: neutral (no doses, or today not finished).
    bool? good(DateTime day) {
      final list = byDay[day];
      if (list == null || list.isEmpty) return null;
      if (day == today) return list.every((d) => d.isDone) ? true : null;
      final finished = list.where((d) => !d.isPending).toList();
      if (finished.isEmpty) return null;
      return finished.any((d) => d.isDone) && !finished.any((d) => d.status == DoseStatus.missed);
    }

    var streak = 0;
    if (good(today) == true) streak++;
    for (var back = 1; back <= 60; back++) {
      if (good(daysBack(today, back)) != true) break;
      streak++;
    }

    var best = 0, run = 0;
    final days = byDay.keys.toList()..sort();
    if (days.isNotEmpty) {
      for (var day = days.first; !day.isAfter(today); day = _next(day)) {
        final g = good(day);
        if (g == true) {
          run++;
          if (run > best) best = run;
        } else if (g == false || day != today) {
          run = 0;
        }
      }
    }

    return AdherenceStats(
      weekPercent: percent(thisWeek),
      lastWeekPercent: percent(lastWeek),
      takenThisWeek: thisWeek.$1,
      finishedThisWeek: thisWeek.$2,
      missedThisWeek: thisWeek.$3,
      streak: streak,
      bestStreak: best < streak ? streak : best,
    );
  }
}

DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

// Calendar days, safe across daylight-saving changes.
DateTime _next(DateTime d) => DateTime(d.year, d.month, d.day + 1);
