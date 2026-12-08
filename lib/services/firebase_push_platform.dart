import 'dart:async';
import 'dart:convert';
import 'dart:ui' show Color;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'push_notifications.dart';

/// [PushPlatform] on a real phone: Firebase Cloud Messaging for the pushes,
/// flutter_local_notifications for the Android channel and for showing pushes
/// while the app is open.
///
/// Firebase reads its settings from android/app/google-services.json and
/// ios/Runner/GoogleService-Info.plist (docs/PUSH_SETUP.md). Without them
/// [init] returns false and the app runs without push.
class FirebasePushPlatform implements PushPlatform {
  /// Must match ANDROID_CHANNEL_ID in the backend (app/services/push_sender.py).
  static const channel = AndroidNotificationChannel(
    'medicue_alerts',
    'MediCue alerts',
    description: 'Missed doses and other alerts about your medicine.',
    importance: Importance.high,
  );

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();
  final StreamController<PushMessage> _taps =
      StreamController<PushMessage>.broadcast();
  FirebaseMessaging? _messaging;

  /// The platform for this device, or null where the app has no push (web, desktop).
  static PushPlatform? forThisDevice() {
    if (kIsWeb) return null;
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => FirebasePushPlatform(),
      _ => null,
    };
  }

  FirebaseMessaging get _fcm => _messaging!;

  bool get _isAndroid => defaultTargetPlatform == TargetPlatform.android;

  @override
  String get platformName => _isAndroid ? 'android' : 'ios';

  @override
  Future<bool> init() async {
    try {
      await Firebase.initializeApp();
    } catch (e) {
      debugPrint(
        'Push notifications are off: Firebase is not set up for this build ($e).',
      );
      return false;
    }
    _messaging = FirebaseMessaging.instance;

    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@drawable/ic_notification'),
        // Firebase asks for permission (requestPermission below), not this plugin.
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final message = _fromPayload(response.payload);
        if (message != null) _taps.add(message);
      },
    );
    await _local
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >()
        ?.createNotificationChannel(channel);

    // iOS shows pushes itself while the app is open; Android needs [show].
    await _fcm.setForegroundNotificationPresentationOptions(
      alert: true,
      badge: true,
      sound: true,
    );
    FirebaseMessaging.onMessageOpenedApp.listen(
      (remote) => _taps.add(_fromRemote(remote)),
    );
    return true;
  }

  @override
  Future<bool> requestPermission() async {
    final settings = await _fcm.requestPermission();
    return settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional;
  }

  @override
  // firebase_messaging 17 deprecates the FCM registration token in favour of
  // Firebase Installation IDs (register/onRegistered). The backend sends with
  // the FCM HTTP v1 `token` field, which takes the registration token, so the
  // app keeps using it until the backend moves to FID sends.
  // ignore: deprecated_member_use
  Future<String?> getToken() => _fcm.getToken();

  @override
  // ignore: deprecated_member_use
  Future<void> deleteToken() => _fcm.deleteToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefreshes => _fcm.onTokenRefresh;

  @override
  Stream<PushMessage> get foregroundMessages =>
      FirebaseMessaging.onMessage.map(_fromRemote);

  @override
  Stream<PushMessage> get taps => _taps.stream;

  @override
  Future<PushMessage?> initialTap() async {
    final remote = await _fcm.getInitialMessage();
    if (remote != null) return _fromRemote(remote);
    // The app was closed from a notification it showed itself while open.
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      return _fromPayload(launch!.notificationResponse?.payload);
    }
    return null;
  }

  @override
  Future<void> show(PushMessage message) async {
    // iOS already showed it (presentation options above).
    if (!_isAndroid) return;
    await _local.show(
      // Same alert twice replaces the first instead of stacking.
      id:
          (message.notificationId ?? '${message.title}|${message.body}')
              .hashCode &
          0x7fffffff,
      title: message.title,
      body: message.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          color: const Color(0xFF00B4C8), // MediCue teal tint for the icon
        ),
      ),
      payload: jsonEncode(message.data),
    );
  }

  @override
  Future<void> clearShown() => _local.cancelAll();

  static PushMessage _fromRemote(RemoteMessage remote) => PushMessage(
    title: remote.notification?.title,
    body: remote.notification?.body,
    data: remote.data.map((key, value) => MapEntry(key, '$value')),
  );

  static PushMessage? _fromPayload(String? payload) {
    if (payload == null || payload.isEmpty) return null;
    try {
      final data = jsonDecode(payload);
      if (data is! Map) return null;
      return PushMessage(
        data: data.map((key, value) => MapEntry('$key', '$value')),
      );
    } catch (_) {
      return null;
    }
  }
}
