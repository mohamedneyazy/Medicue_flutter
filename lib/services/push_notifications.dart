import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/medicue_api.dart';

/// One push notification as the app sees it.
///
/// The backend sends `title`/`body` (what the phone shows) and string `data`:
/// `notification_id`, `type`, and when relevant `patient_id` and `scheduled_at`.
class PushMessage {
  final String? title;
  final String? body;
  final Map<String, String> data;

  const PushMessage({this.title, this.body, this.data = const {}});

  String? get notificationId => data['notification_id'];
  String? get type => data['type'];
  String? get patientId => data['patient_id'];
}

/// What [PushNotifications] needs from Firebase and the phone. The real one is
/// `FirebasePushPlatform`; tests use a fake.
abstract class PushPlatform {
  /// "android" or "ios", as the backend expects.
  String get platformName;

  /// Sets Firebase and the notification channel up. Returns false when push
  /// can't work in this build (e.g. Firebase isn't configured yet).
  Future<bool> init();

  /// Asks to show notifications (Android 13+, iOS). False when refused.
  Future<bool> requestPermission();

  Future<String?> getToken();

  /// Invalidates this phone's token at Firebase; the next [getToken] gives a new one.
  Future<void> deleteToken();

  Stream<String> get tokenRefreshes;

  /// Pushes that arrive while the app is open.
  Stream<PushMessage> get foregroundMessages;

  /// The user tapped a push, or a notification the app showed itself.
  Stream<PushMessage> get taps;

  /// The tapped push that launched the app from closed, if any.
  Future<PushMessage?> initialTap();

  /// Shows [message] while the app is open (Android does not do it by itself).
  Future<void> show(PushMessage message);

  /// Removes MediCue notifications still shown on the phone.
  Future<void> clearShown();
}

/// Phone push notifications (backend docs/PUSH.md).
///
/// * After login: ask permission, get the phone's token, send it to the backend.
/// * New token from Firebase: send it again.
/// * Before logout: remove the token on the backend and at Firebase, so the
///   next person using this phone doesn't get this account's alerts.
/// * App start with nobody logged in: delete the token at Firebase (covers a
///   logout that happened offline, or a session that wasn't remembered).
/// * App back on screen: register again twice a day, so the server keeps the
///   phone (it forgets phones not seen for a login's lifetime).
/// * Push while the app is open: show it and bump [received] so pages reload.
/// * Tapped push: [onOpen], once someone is logged in.
///
/// Push problems never break login or logout: they are logged and skipped.
class PushNotifications {
  final MediCueApi api;

  /// Null on platforms without push support (web, desktop).
  final PushPlatform? platform;

  /// Opens the screen for a tapped push. Set by the app, which has the navigator.
  void Function(PushMessage message)? onOpen;

  /// Bumped whenever a push arrives while the app is open; pages listen and reload.
  final ValueNotifier<int> received = ValueNotifier(0);

  /// How often [onResumed] registers the phone again.
  static const reRegisterEvery = Duration(hours: 12);

  final DateTime Function() _clock;
  bool _ready = false;
  bool _loggedIn = false;
  bool _noSession = false;
  String? _token;
  DateTime? _registeredAt;
  PushMessage? _pendingTap;
  final List<StreamSubscription<Object?>> _subscriptions = [];

  PushNotifications(this.api, this.platform, {DateTime Function()? clock})
      : _clock = clock ?? DateTime.now;

  /// True when this build can receive pushes (Firebase set up, supported platform).
  bool get isAvailable => _ready;

  /// Call once at app start, before the first login or session restore.
  Future<void> init() async {
    final platform = this.platform;
    if (platform == null || _ready) return;
    try {
      _ready = await platform.init();
    } catch (e) {
      debugPrint('Push notifications are off: $e');
      _ready = false;
    }
    if (!_ready) return;
    _subscriptions
      ..add(platform.tokenRefreshes.listen(_onNewToken))
      ..add(platform.foregroundMessages.listen(_onForeground))
      ..add(platform.taps.listen(_onTap));
    try {
      _pendingTap ??= await platform.initialTap();
    } catch (e) {
      debugPrint('Could not read the push that opened the app: $e');
    }
    // Firebase was slow and the session was restored meanwhile: catch up.
    if (_loggedIn) {
      unawaited(onLoggedIn());
    } else if (_noSession) {
      unawaited(onNoSession());
    }
  }

  /// Call after a login, a sign-up or a restored session.
  Future<void> onLoggedIn() async {
    // Set before the first await: taps from now on open directly.
    _loggedIn = true;
    _noSession = false;
    final platform = this.platform;
    if (!_ready || platform == null) return;
    try {
      if (!await platform.requestPermission()) return;
      final token = await platform.getToken();
      if (token != null && _loggedIn) await _register(token);
    } catch (e) {
      debugPrint('Could not register this phone for push notifications: $e');
    }
  }

  /// Call before logging out, while the access token still works.
  Future<void> beforeLogout() async {
    _loggedIn = false;
    _pendingTap = null;
    final platform = this.platform;
    if (!_ready || platform == null) return;
    try {
      final token = _token ?? await platform.getToken();
      if (token != null) await api.unregisterPushToken(token);
    } catch (e) {
      // Offline or server trouble: deleting the token at Firebase below still
      // stops the pushes; the backend drops the dead token on its next send.
      debugPrint('Could not unregister this phone: $e');
    }
    await _forgetPhone();
  }

  /// The session ended without a logout (refresh token expired or revoked).
  /// The API can't be called any more, so only Firebase is told.
  Future<void> onSessionExpired() async {
    _loggedIn = false;
    _pendingTap = null;
    if (!_ready) return;
    await _forgetPhone();
  }

  /// Call at app start when nobody is logged in. Deletes this phone's token at
  /// Firebase, so no account's alerts reach it: a logout that couldn't reach
  /// the server, or a session that wasn't remembered, leaves no live token.
  /// A push that launched the app is kept, to open after login.
  Future<void> onNoSession() async {
    if (_loggedIn) return;
    _noSession = true;
    if (!_ready) return; // init() calls back here when it is done
    await _forgetPhone();
  }

  /// Call when the app comes back on screen.
  Future<void> onResumed() async {
    final last = _registeredAt;
    if (!_loggedIn || !_ready) return;
    if (last != null && _clock().difference(last) < reRegisterEvery) return;
    await onLoggedIn();
  }

  /// Call when the home screen is showing after login: opens a push that was
  /// tapped before anyone was logged in (e.g. the one that launched the app).
  void openPending() {
    final message = _pendingTap;
    final open = onOpen;
    if (message == null || !_loggedIn || open == null) return;
    _pendingTap = null;
    open(message);
  }

  Future<void> _register(String token) async {
    await api.registerPushToken(token, platform!.platformName);
    if (!_loggedIn) return; // logged out meanwhile: beforeLogout handles the phone
    _token = token;
    _registeredAt = _clock();
  }

  Future<void> _forgetPhone() async {
    _token = null;
    _registeredAt = null;
    final platform = this.platform!;
    try {
      await platform.clearShown();
    } catch (e) {
      debugPrint('Could not clear notifications: $e');
    }
    try {
      await platform.deleteToken();
    } catch (e) {
      debugPrint('Could not delete the push token: $e');
    }
  }

  void _onNewToken(String token) {
    if (!_loggedIn) return;
    _register(token).catchError((Object e) {
      debugPrint('Could not send the new push token: $e');
    });
  }

  void _onForeground(PushMessage message) {
    if (!_loggedIn) return; // a late push for an account that just logged out
    received.value++;
    platform!.show(message).catchError((Object e) {
      debugPrint('Could not show the notification: $e');
    });
  }

  void _onTap(PushMessage message) {
    _pendingTap = message;
    openPending();
  }

  /// Stops listening (tests).
  Future<void> dispose() async {
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    received.dispose();
  }
}
