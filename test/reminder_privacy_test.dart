import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/reminders.dart';

/// A dose reminder can be read on the lock screen by anyone holding the phone,
/// so whether it names the medicine is the patient's choice. It names it by
/// default, because that is what makes a reminder worth having.

PlannedReminder _reminder() => PlannedReminder(
  id: 1000,
  at: DateTime.utc(2026, 12, 18, 17),
  medicineName: 'Concor',
  pillsPerDose: 1,
  slotNumber: 1,
);

void main() {
  tearDown(() => appPrefs.setReminderNames(true));

  test('names the medicine by default', () {
    expect(appPrefs.reminderNames, isTrue);

    final reminder = _reminder();

    expect(reminder.title, 'Time for Concor');
    expect(reminder.body, 'Take 1 pill from slot 1.');
  });

  test('says nothing about the medicine once the patient turns that off', () async {
    await appPrefs.setReminderNames(false);

    final reminder = _reminder();

    expect(reminder.title, 'Time for your medicine');
    expect(reminder.body, 'Open MediCue to see which one.');
    expect(
      '${reminder.title} ${reminder.body}',
      isNot(contains('Concor')),
      reason: 'the medicine name is what the setting exists to keep off the lock screen',
    );
    expect(
      '${reminder.title} ${reminder.body}',
      isNot(contains('slot')),
      reason: 'the slot number points at the medicine just as the name does',
    );
  });

  test('turning it back on names the medicine again', () async {
    await appPrefs.setReminderNames(false);
    await appPrefs.setReminderNames(true);

    expect(_reminder().title, 'Time for Concor');
  });
}
