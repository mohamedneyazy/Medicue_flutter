import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/services/local_notifications.dart';

NotificationResponse _tap({String? actionId, String? payload}) => NotificationResponse(
  notificationResponseType: NotificationResponseType.selectedNotification,
  actionId: actionId,
  payload: payload,
);

void main() {
  setUp(resetLocalNotifications);
  tearDown(resetLocalNotifications);

  // Pushes and dose reminders share one plugin. Each used to call initialize() with its own
  // tap handler, and the second call replaced the first: after signing in, the reminders'
  // handler replaced the pushes', so tapping an alert while the app was open did nothing.
  test('a tap goes to every handler, not only the one added last', () {
    final seenByPush = <String?>[];
    final seenByReminders = <String?>[];
    addNotificationTapHandler((r) => seenByPush.add(r.payload));
    addNotificationTapHandler((r) => seenByReminders.add(r.actionId));

    handleNotificationTap(_tap(payload: '{"type":"dose_missed"}'));

    expect(seenByPush, ['{"type":"dose_missed"}']);
    expect(seenByReminders, [null]);
  });

  test('a handler added twice still runs once', () {
    var runs = 0;
    void handler(NotificationResponse r) => runs++;
    addNotificationTapHandler(handler);
    addNotificationTapHandler(handler);

    handleNotificationTap(_tap());

    expect(runs, 1);
  });

  test('one handler throwing would not be hidden by another', () {
    addNotificationTapHandler((r) => throw StateError('bad payload'));
    expect(() => handleNotificationTap(_tap()), throwsStateError);
  });

  test('handlers added while a tap is being handled wait for the next tap', () {
    final order = <String>[];
    addNotificationTapHandler((r) {
      order.add('first');
      addNotificationTapHandler((r) => order.add('added later'));
    });

    handleNotificationTap(_tap());
    expect(order, ['first']);

    handleNotificationTap(_tap());
    expect(order, ['first', 'first', 'added later']);
  });
}
