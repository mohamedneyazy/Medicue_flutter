import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import '../api/api_client.dart';
import '../api/medicue_api.dart';
import '../api/token_store.dart';
import '../config.dart';
import '../models/models.dart';
import 'chat.dart';
import 'firebase_push_platform.dart';
import 'google_identity.dart';
import 'push_notifications.dart';
import 'reminders.dart';

/// App-wide state: the API, the signed-in user and phone push notifications.
///
/// Pages use the single [session] instance below; tests can build their own
/// with a fake HTTP client.
class AppSession extends ChangeNotifier {
  final MediCueApi api;

  /// Phone pushes; null in tests that don't need them.
  final PushNotifications? push;

  /// Google's account picker; null in tests that don't need it.
  final GoogleIdentity? google;
  AppUser? _user;

  /// Lets the session send the app back to login when the refresh token dies.
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  VoidCallback? onLoggedOut;

  /// The conversation with the assistant, for the signed-in person only.
  late final ChatConversation chat = ChatConversation(api);

  /// Dose reminders on the phone. Tests get one that does nothing.
  final PhoneReminders reminders;

  AppSession(this.api, {this.push, this.google, this.reminders = const NoPhoneReminders()}) {
    api.client.onSessionExpired = _expired;
    api.onSchedulesChanged = syncReminders;
    api.onDoseRecorded = (dose) async {
      await reminders.doseRecorded(dose);
      syncReminders();
    };
  }

  factory AppSession.live() {
    final api = MediCueApi(
      ApiClient(baseUrl: AppConfig.apiBaseUrl, tokenStore: SecureTokenStore()),
    );
    return AppSession(
      api,
      push: PushNotifications(api, FirebasePushPlatform.forThisDevice()),
      google: GoogleSignInIdentity(AppConfig.googleWebClientId),
      reminders: LocalPhoneReminders.supported ? LocalPhoneReminders() : const NoPhoneReminders(),
    );
  }

  /// Schedules the phone reminders again from the current schedules. Runs in
  /// the background; failures only mean the reminders stay as they were.
  void syncReminders() {
    final user = _user;
    if (user != null) reminders.sync(api, user);
  }

  AppUser? get user => _user;
  bool get isLoggedIn => _user != null;

  /// On app start: use the saved refresh token, if any, to sign back in.
  Future<AppUser?> restore() async {
    try {
      if (await api.client.refresh()) {
        _user = await api.me();
        _loggedIn();
        return _user;
      }
    } on ApiException {
      // offline or server down: show the normal start screens
    }
    // Nobody is logged in on this phone (not remembered, expired, or a logout
    // that couldn't reach the server): make sure it gets no one's pushes, and
    // no dose reminders either. A session that ended without a tap on Log out
    // left the last person's reminders on the phone, naming their medicine on
    // the lock screen for up to a week with nobody signed in.
    unawaited(push?.onNoSession());
    unawaited(reminders.clear());
    return null;
  }

  Future<AppUser> login(String email, String password, {bool remember = true}) async {
    await api.login(email, password, remember: remember);
    _user = await api.me();
    _loggedIn();
    return _user!;
  }

  /// Signs in with a Google ID token from [google]. Throws ApiException
  /// GOOGLE_SIGNUP_REQUIRED for someone new: ask for the role and consent,
  /// then call again with the same token.
  Future<AppUser> loginWithGoogle(
    String idToken, {
    int? role,
    bool consent = false,
    String? password,
    bool remember = true,
  }) async {
    await api.googleSignIn(
      idToken,
      role: role,
      consent: consent,
      password: password,
      timezone: await deviceTimezone(),
      remember: remember,
    );
    _user = await api.me();
    _loggedIn();
    return _user!;
  }

  Future<AppUser> register({
    required String email,
    required String password,
    required String fullName,
    required int role,
    String? phoneNumber,
  }) async {
    await api.register(
      email: email,
      password: password,
      fullName: fullName,
      role: role,
      timezone: await deviceTimezone(),
      phoneNumber: phoneNumber,
    );
    _user = await api.me();
    _loggedIn();
    return _user!;
  }

  Future<void> refreshUser() async {
    _user = await api.me();
    notifyListeners();
  }

  void updateUser(AppUser user) {
    _user = user;
    notifyListeners();
  }

  Future<void> logout() async {
    // First, while the access token still works: stop pushes to this phone.
    try {
      await push?.beforeLogout().timeout(const Duration(seconds: 8));
    } catch (_) {
      // Never block logging out (beforeLogout already logs its own problems).
    }
    // Before clearing: syncReminders() does nothing without a user, so an app
    // resume in the middle of logging out cannot start a sync for the person
    // who is leaving.
    _user = null;
    chat.clear();
    await _clearReminders();
    try {
      await api.logout();
    } catch (_) {}
    await _leaveAccount();
  }

  /// Takes the reminders off the phone. A failure must not stop someone from
  /// leaving an account: the login screen would never open.
  Future<void> _clearReminders() async {
    try {
      await reminders.clear().timeout(const Duration(seconds: 8));
    } catch (_) {}
  }

  /// The last step of logging out and of deleting the account.
  Future<void> _leaveAccount() async {
    // So the next "Continue with Google" lets the user pick an account again.
    try {
      await google?.signOut().timeout(const Duration(seconds: 5));
    } catch (_) {}
    notifyListeners();
    onLoggedOut?.call();
  }

  void _loggedIn() {
    notifyListeners();
    // Asks for the notification permission, so it must not hold up the home screen.
    unawaited(push?.onLoggedIn());
    syncReminders();
  }

  /// Deletes the account on the server, then returns to the login screen.
  Future<void> deleteAccount() async {
    // The same cleanup as logging out, and in the same order: stop pushes while
    // the access token still works. Without it the phone keeps its saved token
    // and its Google account, both belonging to an account that no longer exists.
    try {
      await push?.beforeLogout().timeout(const Duration(seconds: 8));
    } catch (_) {}
    await api.deleteAccount();
    _user = null; // as in logout(): no sync can start for this account now
    chat.clear();
    await _clearReminders();
    await _leaveAccount();
  }

  void _expired() {
    if (_user == null) return;
    _user = null;
    chat.clear();
    // clear() stops a running sync before its first await, so not waiting here
    // still keeps this person's dose reminders off the phone.
    unawaited(reminders.clear());
    unawaited(push?.onSessionExpired());
    notifyListeners();
    onLoggedOut?.call();
  }

  /// The phone's IANA timezone, e.g. "Africa/Cairo". Dose times are scheduled
  /// in this zone, so it matters that it is right.
  static Future<String> deviceTimezone() async {
    try {
      final tz = await FlutterTimezone.getLocalTimezone();
      if (tz.identifier.contains('/') || tz.identifier == 'UTC') return tz.identifier;
    } catch (_) {}
    return 'Africa/Cairo';
  }
}

late AppSession session;
