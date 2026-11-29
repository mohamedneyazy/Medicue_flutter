import 'package:flutter/material.dart';
import 'package:flutter_timezone/flutter_timezone.dart';

import '../api/api_client.dart';
import '../api/medicue_api.dart';
import '../api/token_store.dart';
import '../config.dart';
import '../models/models.dart';

/// App-wide state: the API and the signed-in user.
///
/// Pages use the single [session] instance below; tests can build their own
/// with a fake HTTP client.
class AppSession extends ChangeNotifier {
  final MediCueApi api;
  AppUser? _user;

  /// Lets the session send the app back to login when the refresh token dies.
  final GlobalKey<NavigatorState> navigatorKey = GlobalKey<NavigatorState>();
  VoidCallback? onLoggedOut;

  AppSession(this.api) {
    api.client.onSessionExpired = _expired;
  }

  factory AppSession.live() => AppSession(
        MediCueApi(ApiClient(baseUrl: AppConfig.apiBaseUrl, tokenStore: SecureTokenStore())),
      );

  AppUser? get user => _user;
  bool get isLoggedIn => _user != null;

  /// On app start: use the saved refresh token, if any, to sign back in.
  Future<AppUser?> restore() async {
    try {
      if (!await api.client.refresh()) return null;
      _user = await api.me();
      notifyListeners();
      return _user;
    } on ApiException {
      return null; // offline or server down: show the normal start screens
    }
  }

  Future<AppUser> login(String email, String password, {bool remember = true}) async {
    await api.login(email, password, remember: remember);
    _user = await api.me();
    notifyListeners();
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
    notifyListeners();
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
    await api.logout();
    _user = null;
    notifyListeners();
    onLoggedOut?.call();
  }

  void _expired() {
    if (_user == null) return;
    _user = null;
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
