import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../api/medicue_api.dart';
import '../l10n/tr.dart';
import '../models/models.dart';
import 'app_prefs.dart';
import 'local_notifications.dart';

/// One phone notification for a dose.
class PlannedReminder {
  final int id;
  final DateTime at; // UTC

  /// Goes in the payload, never on screen, so a dose taken in the app can find
  /// its own notification even when the title names no medicine.
  final String medicineId;
  final String medicineName;
  final int pillsPerDose;
  final int? slotNumber;

  const PlannedReminder({
    required this.id,
    required this.medicineId,
    required this.at,
    required this.medicineName,
    required this.pillsPerDose,
    this.slotNumber,
  });

  /// A reminder shows on the lock screen, where anyone nearby can read it, so
  /// naming the medicine is the patient's choice (Settings). Off, it says only
  /// that something is due; the app itself shows which when they open it.
  String get title => appPrefs.reminderNames
      ? tr('Time for {medicine}', {'medicine': medicineName})
      : tr('Time for your medicine');

  String get body {
    if (!appPrefs.reminderNames) return tr('Open MediCue to see which one.');
    final pills = trCount(pillsPerDose, '{n} pill', '{n} pills');
    return slotNumber == null
        ? tr('Take {pills} now.', {'pills': pills})
        : tr('Take {pills} from slot {slot}.', {'pills': pills, 'slot': slotNumber});
  }
}

/// Works out the dose reminders of the next [days] days from the patient's
/// schedules, the same way the backend makes doses: a schedule runs on a day
/// when it is active, the day is within its course, the weekday is one of
/// its days and the day is a multiple of every-N-days from its start. Times
/// are in the patient's timezone [timezone].
///
/// Doses in [recorded] that are already taken or skipped get no reminder (a
/// dose may be taken up to an hour early).
///
/// Only times after [now] are kept, oldest first, at most [limit].
List<PlannedReminder> planReminders({
  required List<Schedule> schedules,
  required Map<String, Medicine> medicines,
  required Map<String, int> slotNumbers,
  required String timezone,
  required DateTime now,
  Iterable<Dose> recorded = const [],
  int days = 7,
  int limit = 60,
}) {
  ensureTimeZones();
  tz.Location location;
  try {
    location = tz.getLocation(timezone);
  } catch (_) {
    location = tz.UTC;
  }
  final localNow = tz.TZDateTime.from(now, location);
  final today = DateTime.utc(localNow.year, localNow.month, localNow.day);
  final done = {
    for (final d in recorded)
      if (!d.isPending) (d.medicineId, d.scheduledAt.millisecondsSinceEpoch),
  };
  final out = <PlannedReminder>[];
  for (final schedule in schedules) {
    final medicine = medicines[schedule.medicineId];
    if (!schedule.isActive || medicine == null || !medicine.isActive) continue;
    final start = schedule.startDate == null ? null : _day(schedule.startDate!);
    final end = schedule.endDate == null ? null : _day(schedule.endDate!);
    final every = schedule.everyNDays < 1 ? 1 : schedule.everyNDays;
    for (var offset = 0; offset <= days; offset++) {
      final day = today.add(Duration(days: offset));
      if (start != null && day.isBefore(start)) continue;
      if (end != null && day.isAfter(end)) continue;
      if (!schedule.daysOfWeek.contains(day.weekday)) continue;
      if (start != null && day.difference(start).inDays % every != 0) continue;
      for (final hhmm in schedule.times.toSet()) {
        final parts = hhmm.split(':');
        if (parts.length < 2) continue;
        final at = tz.TZDateTime(
          location,
          day.year,
          day.month,
          day.day,
          int.tryParse(parts[0]) ?? 0,
          int.tryParse(parts[1]) ?? 0,
        );
        if (!at.isAfter(localNow)) continue;
        if (done.contains((medicine.id, at.millisecondsSinceEpoch))) continue;
        out.add(
          PlannedReminder(
            id: 0,
            at: at.toUtc(),
            medicineId: medicine.id,
            medicineName: medicine.name,
            pillsPerDose: medicine.pillsPerDose,
            slotNumber: slotNumbers[schedule.slotId],
          ),
        );
      }
    }
  }
  out.sort((a, b) => a.at.compareTo(b.at));
  final kept = out.take(limit).toList();
  return [
    for (var i = 0; i < kept.length; i++)
      PlannedReminder(
        id: PhoneReminders.firstDoseId + i,
        at: kept[i].at,
        medicineId: kept[i].medicineId,
        medicineName: kept[i].medicineName,
        pillsPerDose: kept[i].pillsPerDose,
        slotNumber: kept[i].slotNumber,
      ),
  ];
}

DateTime _day(DateTime d) => DateTime.utc(d.year, d.month, d.day);

bool _timeZonesReady = false;

void ensureTimeZones() {
  if (_timeZonesReady) return;
  tzdata.initializeTimeZones();
  _timeZonesReady = true;
}

/// Dose reminders as phone notifications. The backend has no push, so the app
/// schedules local notifications from the schedules, and schedules them again
/// whenever they change, on login and each time the app comes back to the
/// front. They cover the next 7 days, so opening the app once a week keeps
/// them going.
abstract class PhoneReminders {
  static const firstDoseId = 1000;
  static const snoozeId = 900;
  static const testId = 901;
  static const snoozeMinutes = 10;

  /// Plans and schedules the reminders for the signed-in patient, or clears
  /// them when [AppPrefs.phoneReminders] is off.
  Future<void> sync(MediCueApi api, AppUser user);

  /// A dose was taken or skipped in the app: removes its notification and its
  /// snoozed reminder. Call [sync] after it.
  Future<void> doseRecorded(Dose dose);

  /// Removes every reminder (log out, account deleted).
  Future<void> clear();

  /// Takes every dose reminder off the phone right now: the ones waiting, the
  /// ones already showing, and any snooze copy. Unlike [sync] this needs no
  /// server, so it is what to call when a reminder must stop naming the
  /// medicine whether or not the phone can reach the network.
  Future<void> clearDoseReminders();

  /// Asks for permission to notify. True if allowed.
  Future<bool> requestPermission();

  /// Shows a sample reminder right away.
  Future<void> showTest();

  /// Android 14 and later: true once the user lets MediCue ring at the exact
  /// dose time. Without it Android may deliver a reminder some minutes late.
  /// Always true elsewhere.
  Future<bool> exactTimesAllowed();

  /// Opens the Android screen that allows exact times.
  Future<void> requestExactTimes();
}

/// Does nothing: for tests and platforms without notifications.
class NoPhoneReminders implements PhoneReminders {
  const NoPhoneReminders();
  @override
  Future<void> sync(MediCueApi api, AppUser user) async {}
  @override
  Future<void> doseRecorded(Dose dose) async {}
  @override
  Future<void> clear() async {}
  @override
  Future<void> clearDoseReminders() async {}
  @override
  Future<bool> requestPermission() async => false;
  @override
  Future<void> showTest() async {}
  @override
  Future<bool> exactTimesAllowed() async => true;
  @override
  Future<void> requestExactTimes() async {}
}

const _channelId = 'dose_reminders';
const _category = 'dose_reminder';
const _snoozeAction = 'snooze_10';

NotificationDetails _details() => NotificationDetails(
  android: AndroidNotificationDetails(
    _channelId,
    tr('Dose reminders'),
    channelDescription: tr('A reminder at each dose time.'),
    importance: Importance.max,
    priority: Priority.high,
    category: AndroidNotificationCategory.reminder,
    actions: [
      AndroidNotificationAction(
        _snoozeAction,
        tr('Snooze {n} min', {'n': PhoneReminders.snoozeMinutes}),
        cancelNotification: true,
      ),
    ],
  ),
  iOS: const DarwinNotificationDetails(categoryIdentifier: _category),
);

/// Runs when "Snooze 10 min" is tapped, also when the app is closed (in a
/// separate isolate, hence top level and self-contained).
@pragma('vm:entry-point')
void onReminderAction(NotificationResponse response) {
  if (response.actionId != _snoozeAction) return;
  _snooze(response.payload);
}

Future<void> _snooze(String? payload) async {
  ensureTimeZones();
  await startLocalNotifications(iosCategories: _iosCategories(), background: onReminderAction);
  final plugin = localNotifications;
  final lines = (payload ?? '').split('\n');
  await plugin.zonedSchedule(
    id: PhoneReminders.snoozeId,
    title: lines.isNotEmpty && lines[0].isNotEmpty ? lines[0] : 'MediCue',
    body: lines.length > 1 ? lines[1] : null,
    payload: payload,
    scheduledDate: tz.TZDateTime.now(
      tz.UTC,
    ).add(const Duration(minutes: PhoneReminders.snoozeMinutes)),
    notificationDetails: _details(),
    androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
  );
}

List<DarwinNotificationCategory> _iosCategories() => [
  DarwinNotificationCategory(
    _category,
    actions: [
      DarwinNotificationAction.plain(
        _snoozeAction,
        tr('Snooze {n} min', {'n': PhoneReminders.snoozeMinutes}),
      ),
    ],
  ),
];

/// Local notifications on Android and iOS.
class LocalPhoneReminders implements PhoneReminders {
  // Shared with pushes: one setup, one tap handler (local_notifications.dart).
  FlutterLocalNotificationsPlugin get _plugin => localNotifications;
  bool _ready = false;
  Future<void>? _running;

  /// Counts the sessions this object has seen. [clear] raises it, so a sync that
  /// started for the person who just signed out knows not to put their reminders
  /// back on the phone. Dose reminders name the medicine, so one left behind
  /// would show the next person what the last one takes.
  int _session = 0;

  /// The session a sync starting now belongs to.
  @visibleForTesting
  int get session => _session;

  /// Whether the person a sync started for has signed out since.
  @visibleForTesting
  bool signedOutDuringSync(int session) => session != _session;

  bool _signedOutDuringSync(int session) => signedOutDuringSync(session);

  static bool get supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _init() async {
    if (_ready) return;
    ensureTimeZones();
    await startLocalNotifications(iosCategories: _iosCategories(), background: onReminderAction);
    addNotificationTapHandler(onReminderAction);
    _ready = true;
  }

  @override
  Future<bool> requestPermission() async {
    await _init();
    final android = _android;
    if (android != null) return await android.requestNotificationsPermission() ?? false;
    final ios = _plugin.resolvePlatformSpecificImplementation<IOSFlutterLocalNotificationsPlugin>();
    return await ios?.requestPermissions(alert: true, sound: true, badge: false) ?? false;
  }

  @override
  Future<void> sync(MediCueApi api, AppUser user) {
    // One run at a time; a change during a run waits for it and runs again.
    // The session is taken now, not when this run reaches the front of the
    // queue: a run asked for while someone was signed in belongs to them, even
    // if it only starts after they have signed out.
    final session = _session;
    final previous = _running;
    final next = () async {
      try {
        await previous;
      } catch (_) {}
      await _sync(api, user, session);
    }();
    _running = next;
    return next;
  }

  Future<void> _sync(MediCueApi api, AppUser user, int session) async {
    try {
      await _init();
      if (!appPrefs.phoneReminders) {
        await _cancelDoseReminders();
        return;
      }
      final results = await Future.wait([
        api.schedules(activeOnly: true),
        api.medicines(),
        api.devices(),
        api.dosesToday(),
      ]);
      final devices = results[2] as List<Device>;
      final slotNumbers = <String, int>{};
      for (final device in devices) {
        for (final slot in await api.slots(device.id)) {
          slotNumbers[slot.id] = slot.slotNumber;
        }
      }
      final plan = planReminders(
        schedules: results[0] as List<Schedule>,
        medicines: {for (final m in results[1] as List<Medicine>) m.id: m},
        slotNumbers: slotNumbers,
        timezone: user.timezone,
        now: DateTime.now(),
        recorded: results[3] as List<Dose>,
        // iOS keeps at most 64 pending notifications per app.
        limit: defaultTargetPlatform == TargetPlatform.iOS ? 60 : 200,
      );
      await _cancelDoseReminders();
      if (plan.isEmpty || _signedOutDuringSync(session)) return;
      await requestPermission();
      final exact = await _android?.canScheduleExactNotifications() ?? false;
      for (final r in plan) {
        if (_signedOutDuringSync(session)) break;
        await _plugin.zonedSchedule(
          id: r.id,
          title: r.title,
          body: r.body,
          payload: '${r.title}\n${r.body}\n${r.medicineId}',
          scheduledDate: tz.TZDateTime.from(r.at, tz.UTC),
          notificationDetails: _details(),
          androidScheduleMode:
              exact
                  ? AndroidScheduleMode.exactAllowWhileIdle
                  : AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      // Signing out in the middle of the loop above: take back whatever was set.
      if (_signedOutDuringSync(session)) await _cancelDoseReminders();
    } catch (e) {
      debugPrint('Phone reminders not scheduled: $e');
    }
  }

  @override
  Future<void> doseRecorded(Dose dose) async {
    try {
      await _init();
      // Match on the medicine id in the payload, not the words on screen: with
      // "Show the medicine name" off every reminder reads the same, so matching
      // the title left the notification up after the dose was taken.
      bool isThisMedicine(String? payload) =>
          payload != null && payload.split('\n').last == dose.medicineId;

      for (final shown in await _plugin.getActiveNotifications()) {
        if (shown.id != null && isThisMedicine(shown.payload)) await _plugin.cancel(id: shown.id!);
      }
      for (final pending in await _plugin.pendingNotificationRequests()) {
        if (pending.id == PhoneReminders.snoozeId && isThisMedicine(pending.payload)) {
          await _plugin.cancel(id: pending.id);
        }
      }
    } catch (e) {
      debugPrint('Phone reminder not removed: $e');
    }
  }

  Future<void> _cancelDoseReminders() async {
    for (final pending in await _plugin.pendingNotificationRequests()) {
      if (pending.id >= PhoneReminders.firstDoseId) await _plugin.cancel(id: pending.id);
    }
  }

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();

  @override
  Future<bool> exactTimesAllowed() async {
    await _init();
    final android = _android;
    if (android == null) return true;
    return await android.canScheduleExactNotifications() ?? false;
  }

  @override
  Future<void> requestExactTimes() async {
    await _init();
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<void> clearDoseReminders() async {
    try {
      await _init();
      // Showing on the lock screen right now, so cancelling the pending ones is
      // not enough.
      for (final shown in await _plugin.getActiveNotifications()) {
        final id = shown.id;
        if (id != null && (id >= PhoneReminders.firstDoseId || id == PhoneReminders.snoozeId)) {
          await _plugin.cancel(id: id);
        }
      }
      // A snooze carries a copy of the words it was snoozed from.
      await _plugin.cancel(id: PhoneReminders.snoozeId);
      await _cancelDoseReminders();
    } catch (_) {}
  }

  @override
  Future<void> clear() async {
    // Before the first await, so a sync already running stops scheduling even if
    // the caller does not wait for this.
    _session++;
    try {
      await _init();
      await _plugin.cancelAll();
    } catch (_) {}
  }

  @override
  Future<void> showTest() async {
    await _init();
    await requestPermission();
    final title = tr('Time for {medicine}', {'medicine': tr('your medicine')});
    final body = tr('This is how your dose reminders look.');
    await _plugin.show(
      id: PhoneReminders.testId,
      title: title,
      body: body,
      payload: '$title\n$body',
      notificationDetails: _details(),
    );
  }
}
