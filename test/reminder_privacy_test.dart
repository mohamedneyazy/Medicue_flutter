import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/services/reminders.dart';
import 'package:mediguard/theme/app_theme.dart';
import 'package:mediguard/widgets/phone_settings.dart';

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

  testWidgets('turning it off takes the named reminders off the phone at once', (tester) async {
    final reminders = _RecordingReminders();
    // A server that cannot be reached: scheduling them again will fail.
    session = AppSession(
      MediCueApi(
        ApiClient(
          baseUrl: 'http://api.test/api/v1',
          tokenStore: MemoryTokenStore(),
          httpClient: MockClient((_) async => throw const SocketExceptionStub()),
        ),
      ),
      reminders: reminders,
    );
    session.updateUser(
      const AppUser(
        id: 'u1',
        email: 'patient@medicue.test',
        fullName: 'Patient',
        timezone: 'Africa/Cairo',
        role: 1,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(),
        home: const Scaffold(body: SingleChildScrollView(child: PhoneSettingsCard())),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('reminder-names-switch')));
    await tester.pumpAndSettle();

    expect(
      reminders.calls.first,
      'clearDoseReminders',
      reason: 'scheduling them again needs the server; if that fails the named '
          'ones must already be gone, not left on the lock screen',
    );
  });
}

class SocketExceptionStub implements Exception {
  const SocketExceptionStub();
}


/// Records what the settings switch asks of the reminders, and in what order.
class _RecordingReminders extends NoPhoneReminders {
  final List<String> calls = [];
  @override
  Future<void> clearDoseReminders() async => calls.add('clearDoseReminders');
  @override
  Future<void> sync(MediCueApi api, AppUser user) async => calls.add('sync');
  @override
  Future<bool> requestPermission() async => true;
}
