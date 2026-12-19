import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// The one flutter_local_notifications setup the whole app shares.
///
/// `FlutterLocalNotificationsPlugin()` hands back a single shared object, and each
/// `initialize()` call replaces the tap handler the call before it set. Two parts of
/// MediCue show phone notifications: alerts pushed from the server, and dose reminders
/// the phone keeps on its own. When each set itself up, the second silenced the first —
/// reminders start after signing in, so tapping an alert while the app was open stopped
/// opening the alert feed, while taps from the background still worked.
///
/// So they share this instead: [startLocalNotifications] sets the plugin up once, and
/// every tap goes to each handler added with [addNotificationTapHandler]. A handler
/// ignores taps that aren't its own — reminders look at the button that was pressed,
/// pushes at the payload — so the order they start in no longer matters.
final FlutterLocalNotificationsPlugin localNotifications = FlutterLocalNotificationsPlugin();

typedef NotificationTapHandler = void Function(NotificationResponse response);

final List<NotificationTapHandler> _handlers = <NotificationTapHandler>[];
final List<DarwinNotificationCategory> _iosCategories = <DarwinNotificationCategory>[];
NotificationTapHandler? _background;
bool _started = false;

/// Adds a handler for taps. Adding the same one twice changes nothing.
void addNotificationTapHandler(NotificationTapHandler handler) {
  if (!_handlers.contains(handler)) _handlers.add(handler);
}

/// Hands a tap to every handler; each one ignores what isn't its own.
void handleNotificationTap(NotificationResponse response) {
  for (final handler in List<NotificationTapHandler>.of(_handlers)) {
    handler(response);
  }
}

/// Back to the state before anything started. Tests only.
void resetLocalNotifications() {
  _handlers.clear();
  _iosCategories.clear();
  _background = null;
  _started = false;
}

InitializationSettings _settings() => InitializationSettings(
  // A notification icon must be a flat silhouette; the launcher icon shows as a white blob.
  android: const AndroidInitializationSettings('@drawable/ic_notification'),
  iOS: DarwinInitializationSettings(
    // The app asks for permission itself, at a moment the person understands.
    requestAlertPermission: false,
    requestBadgePermission: false,
    requestSoundPermission: false,
    notificationCategories: List<DarwinNotificationCategory>.of(_iosCategories),
  ),
);

/// Sets the plugin up, once per run. Later calls only do something when they bring an
/// iOS category or the background handler that the first call did not.
///
/// [iosCategories] are the notification categories iOS needs to show action buttons.
/// [background] runs for a button pressed while the app is closed, in its own isolate,
/// so it must be a top-level function.
Future<void> startLocalNotifications({
  List<DarwinNotificationCategory> iosCategories = const [],
  NotificationTapHandler? background,
}) async {
  final added = iosCategories
      .where((c) => !_iosCategories.any((existing) => existing.identifier == c.identifier))
      .toList();
  if (_started && added.isEmpty && (background == null || _background != null)) return;
  _iosCategories.addAll(added);
  _background ??= background;
  _started = true;
  await localNotifications.initialize(
    settings: _settings(),
    onDidReceiveNotificationResponse: handleNotificationTap,
    onDidReceiveBackgroundNotificationResponse: _background,
  );
}
