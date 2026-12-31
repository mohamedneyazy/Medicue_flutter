import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'token_store.dart';

/// An error from the backend: every error body is {"detail": ..., "code": ...}.
class ApiException implements Exception {
  final int statusCode;
  final String code;
  final String message;

  const ApiException(this.statusCode, this.code, this.message);

  bool get isUnauthorized => statusCode == 401;

  @override
  String toString() => message;
}

/// Thin JSON client for /api/v1.
///
/// * Adds the bearer token to every call.
/// * On a 401 it refreshes the token once (the refresh token rotates) and
///   retries; concurrent 401s share one refresh.
/// * If the refresh fails the session is over: tokens are cleared and
///   [onSessionExpired] fires so the app can return to the login screen.
class ApiClient {
  final String baseUrl;
  final http.Client _http;
  final TokenStore tokenStore;
  void Function()? onSessionExpired;

  String? _accessToken;
  String? _refreshToken;
  bool _persist = true;
  Future<bool>? _refreshing;

  static const _timeout = Duration(seconds: 15);

  ApiClient({
    required this.baseUrl,
    required this.tokenStore,
    http.Client? httpClient,
  }) : _http = httpClient ?? http.Client();

  bool get hasAccessToken => _accessToken != null;

  /// [persist] = "Remember me": keep the refresh token across app launches.
  /// Without it the token lives in memory only, for this run of the app.
  Future<void> setTokens(String access, String refresh, {bool? persist}) async {
    if (persist != null) _persist = persist;
    _accessToken = access;
    _refreshToken = refresh;
    if (_persist) {
      await tokenStore.saveRefreshToken(refresh);
    } else {
      await tokenStore.clear();
    }
  }

  Future<String?> currentRefreshToken() async =>
      _refreshToken ?? await tokenStore.readRefreshToken();

  Future<void> clearTokens() async {
    _accessToken = null;
    _refreshToken = null;
    await tokenStore.clear();
  }

  Future<dynamic> get(String path, {Map<String, String?>? query}) =>
      _send('GET', path, query: query);

  Future<dynamic> post(String path, {Object? body, bool auth = true, Duration? timeout}) =>
      _send('POST', path, body: body, auth: auth, timeout: timeout);

  Future<dynamic> put(String path, {Object? body}) =>
      _send('PUT', path, body: body);

  Future<dynamic> patch(String path, {Object? body}) =>
      _send('PATCH', path, body: body);

  Future<dynamic> delete(String path) => _send('DELETE', path);

  /// Exchanges the stored refresh token for a new pair. Returns false when
  /// there is no usable refresh token.
  Future<bool> refresh() {
    return _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);
  }

  Future<bool> _doRefresh() async {
    final refreshToken = await currentRefreshToken();
    if (refreshToken == null) return false;
    try {
      final data = await _send(
        'POST',
        '/auth/refresh',
        body: {'refresh_token': refreshToken},
        auth: false,
        retryOn401: false,
      );
      await setTokens(data['access_token'] as String, data['refresh_token'] as String);
      return true;
    } on ApiException catch (e) {
      if (e.isUnauthorized) {
        await clearTokens();
        return false;
      }
      rethrow; // network or server trouble: keep the token and try again later
    }
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Object? body,
    Map<String, String?>? query,
    bool auth = true,
    bool retryOn401 = true,
    Duration? timeout,
  }) async {
    final params = <String, String>{
      for (final e in (query ?? const {}).entries)
        if (e.value != null) e.key: e.value!,
    };
    final uri = Uri.parse('$baseUrl$path')
        .replace(queryParameters: params.isEmpty ? null : params);

    final headers = <String, String>{'Accept': 'application/json'};
    if (body != null) headers['Content-Type'] = 'application/json';
    if (auth && _accessToken != null) {
      headers['Authorization'] = 'Bearer $_accessToken';
    }

    final request = http.Request(method, uri)..headers.addAll(headers);
    if (body != null) request.body = jsonEncode(body);

    http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request).timeout(timeout ?? _timeout),
      );
    } on TimeoutException {
      throw const ApiException(0, 'TIMEOUT', 'The server took too long to answer. Try again.');
    } catch (_) {
      throw const ApiException(
        0,
        'NETWORK_ERROR',
        "Can't reach the MediCue server. Check your connection.",
      );
    }

    if (response.statusCode == 401 && auth && retryOn401) {
      final refreshed = await refresh();
      if (refreshed) {
        return _send(method, path, body: body, query: query, retryOn401: false, timeout: timeout);
      }
      onSessionExpired?.call();
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (response.statusCode == 204 || response.bodyBytes.isEmpty) return null;
      return jsonDecode(utf8.decode(response.bodyBytes));
    }
    throw _toException(response);
  }

  ApiException _toException(http.Response response) {
    var code = 'HTTP_${response.statusCode}';
    var message = 'Something went wrong (${response.statusCode}).';
    try {
      final data = jsonDecode(utf8.decode(response.bodyBytes));
      if (data is Map) {
        code = (data['code'] as String?) ?? code;
        final detail = data['detail'];
        if (detail is String) {
          message = detail;
        } else if (detail is List && detail.isNotEmpty) {
          // Validation errors: [{"loc": [...], "msg": "..."}]
          final first = detail.first;
          if (first is Map && first['msg'] is String) {
            message = (first['msg'] as String).replaceFirst('Value error, ', '');
          }
        }
      }
    } catch (_) {}
    if (response.statusCode >= 500) {
      message = 'The server had a problem. Try again in a moment.';
    }
    return ApiException(response.statusCode, code, message);
  }
}
