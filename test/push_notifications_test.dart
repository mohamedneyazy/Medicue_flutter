import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/services/push_notifications.dart';

const base = 'http://api.test/api/v1';
const phoneToken =
    'fcm-token-phone:APA91b'
    'xxxxxxxxxxxxxxxxxxxxxxxxxxxxxx';

http.Response json(Object body, [int status = 200]) => http.Response(
  jsonEncode(body),
  status,
  headers: {'content-type': 'application/json'},
);

const userJson = {
  'id': 'u1',
  'email': 'rana@example.com',
  'full_name': 'Rana Ali',
  'role': 1,
  'phone_number': null,
  'timezone': 'Africa/Cairo',
  'created_at': '2026-11-29T06:00:00Z',
};

/// Firebase stand-in: everything the app asks for is recorded.
class FakePushPlatform implements PushPlatform {
  bool initResult = true;

  /// Completes init() only when the test says so (slow Firebase).
  Completer<void>? initGate;
  bool permission = true;
  String? token = phoneToken;
  PushMessage? launchedBy;
  final List<String> calls = [];
  final List<PushMessage> shown = [];
  final tokenController = StreamController<String>.broadcast();
  final foregroundController = StreamController<PushMessage>.broadcast();
  final tapController = StreamController<PushMessage>.broadcast();

  @override
  String get platformName => 'android';

  @override
  Future<bool> init() async {
    calls.add('init');
    await initGate?.future;
    return initResult;
  }

  @override
  Future<bool> requestPermission() async {
    calls.add('requestPermission');
    return permission;
  }

  @override
  Future<String?> getToken() async => token;

  @override
  Future<void> deleteToken() async {
    calls.add('deleteToken');
    token = null;
  }

  @override
  Stream<String> get tokenRefreshes => tokenController.stream;

  @override
  Stream<PushMessage> get foregroundMessages => foregroundController.stream;

  @override
  Stream<PushMessage> get taps => tapController.stream;

  @override
  Future<PushMessage?> initialTap() async => launchedBy;

  @override
  Future<void> show(PushMessage message) async => shown.add(message);

  @override
  Future<void> clearShown() async => calls.add('clearShown');
}

const missedDose = PushMessage(
  title: 'Rana Ali: Missed dose',
  body: 'Rana Ali missed Glucophage.',
  data: {
    'notification_id': 'caregiver_missed:1',
    'type': 'caregiver_missed',
    'patient_id': 'p1',
  },
);

void main() {
  late List<http.Request> requests;
  late FakePushPlatform platform;
  late PushNotifications push;
  late List<PushMessage> opened;
  var failRequests = false;

  MediCueApi apiWith(Future<http.Response> Function(http.Request) handler) {
    requests = [];
    return MediCueApi(
      ApiClient(
        baseUrl: base,
        tokenStore: MemoryTokenStore(),
        httpClient: MockClient((r) async {
          requests.add(r);
          if (failRequests) throw const SocketExceptionLike();
          return handler(r);
        }),
      ),
    );
  }

  Future<http.Response> backend(http.Request r) async {
    final path = r.url.path;
    if (path.endsWith('/auth/login')) {
      return json({
        'access_token': 'a1',
        'refresh_token': 'r1',
        'token_type': 'bearer',
        'expires_in': 1800,
      });
    }
    if (path.endsWith('/users/me')) return json(userJson);
    if (path.endsWith('/users/me/push-test')) {
      return json({'phones': 1, 'sent': 1, 'removed': 0, 'failed': 0});
    }
    return http.Response('', 204);
  }

  List<String> pushRequests() =>
      requests
          .where((r) => r.url.path.contains('/push-tokens'))
          .map((r) => '${r.method} ${r.url.path.replaceFirst('/api/v1', '')}')
          .toList();

  setUp(() async {
    failRequests = false;
    platform = FakePushPlatform();
    push = PushNotifications(apiWith(backend), platform);
    opened = [];
    push.onOpen = opened.add;
    await push.init();
  });

  tearDown(() => push.dispose());

  test('login registers this phone with its platform', () async {
    await push.onLoggedIn();

    expect(platform.calls, ['init', 'requestPermission']);
    final [request] = requests;
    expect(request.method, 'POST');
    expect(request.url.toString(), '$base/users/me/push-tokens');
    expect(jsonDecode(request.body), {
      'token': phoneToken,
      'platform': 'android',
    });
  });

  test('no registration when notifications are refused', () async {
    platform.permission = false;
    await push.onLoggedIn();
    expect(requests, isEmpty);
  });

  test('without Firebase the app runs and never calls the push API', () async {
    final noFirebase = FakePushPlatform()..initResult = false;
    final off = PushNotifications(apiWith(backend), noFirebase);
    await off.init();
    await off.onLoggedIn();
    await off.beforeLogout();
    expect(off.isAvailable, isFalse);
    expect(requests, isEmpty);
    expect(noFirebase.calls, ['init']);
  });

  test('web and desktop have no push platform', () async {
    final none = PushNotifications(apiWith(backend), null);
    await none.init();
    await none.onLoggedIn();
    await none.beforeLogout();
    expect(none.isAvailable, isFalse);
    expect(requests, isEmpty);
  });

  test(
    'a new token from Firebase is sent while logged in, ignored after logout',
    () async {
      await push.onLoggedIn();
      platform.tokenController.add('fcm-token-rotated:${'y' * 40}');
      await pumpEventQueue();
      expect(pushRequests(), [
        'POST /users/me/push-tokens',
        'POST /users/me/push-tokens',
      ]);
      expect(
        jsonDecode(requests.last.body)['token'],
        startsWith('fcm-token-rotated:'),
      );

      await push.beforeLogout();
      requests.clear();
      platform.tokenController.add('fcm-token-later:${'z' * 40}');
      await pumpEventQueue();
      expect(requests, isEmpty);
    },
  );

  test('logout removes the phone from the backend and from Firebase', () async {
    await push.onLoggedIn();
    await push.beforeLogout();

    expect(
      pushRequests().last,
      'DELETE /users/me/push-tokens/${Uri.encodeComponent(phoneToken)}',
    );
    expect(platform.calls, containsAllInOrder(['clearShown', 'deleteToken']));
  });

  test('logout offline still deletes the token at Firebase', () async {
    await push.onLoggedIn();
    failRequests = true;
    await push.beforeLogout();
    expect(platform.calls.last, 'deleteToken');
  });

  test(
    'an expired session deletes the token without calling the API',
    () async {
      await push.onLoggedIn();
      requests.clear();
      await push.onSessionExpired();
      expect(requests, isEmpty);
      expect(platform.calls, containsAllInOrder(['clearShown', 'deleteToken']));
    },
  );

  test(
    'a push while the app is open is shown and refreshes the pages',
    () async {
      await push.onLoggedIn();
      var refreshes = 0;
      push.received.addListener(() => refreshes++);

      platform.foregroundController.add(missedDose);
      await pumpEventQueue();

      expect(platform.shown.single.body, 'Rana Ali missed Glucophage.');
      expect(refreshes, 1);
    },
  );

  test('a late push after logout is not shown', () async {
    await push.onLoggedIn();
    await push.beforeLogout();
    platform.foregroundController.add(missedDose);
    await pumpEventQueue();
    expect(platform.shown, isEmpty);
  });

  test('a tap while logged in opens the feed right away', () async {
    await push.onLoggedIn();
    platform.tapController.add(missedDose);
    await pumpEventQueue();
    expect(opened.single.notificationId, 'caregiver_missed:1');
    expect(opened.single.patientId, 'p1');
  });

  test(
    'the push that launched the app opens once someone is logged in',
    () async {
      final launched = FakePushPlatform()..launchedBy = missedDose;
      final cold = PushNotifications(apiWith(backend), launched);
      final coldOpened = <PushMessage>[];
      cold.onOpen = coldOpened.add;
      await cold.init();

      cold.openPending(); // home screen not up yet: nobody logged in
      expect(coldOpened, isEmpty);

      await cold.onLoggedIn();
      cold.openPending();
      cold.openPending(); // only once
      expect(coldOpened.single.type, 'caregiver_missed');
    },
  );

  test('a pending tap is dropped at logout', () async {
    platform.tapController.add(missedDose); // not logged in: kept for later
    await pumpEventQueue();
    await push.beforeLogout();
    await push.onLoggedIn();
    push.openPending();
    expect(opened, isEmpty);
  });

  test(
    'AppSession: login registers the phone; logout unregisters it before /auth/logout',
    () async {
      final api = apiWith(backend);
      final sessionPlatform = FakePushPlatform();
      final sessionPush = PushNotifications(api, sessionPlatform);
      await sessionPush.init();
      final appSession = AppSession(api, push: sessionPush);

      await appSession.login('rana@example.com', 'secret-pass');
      await pumpEventQueue();
      await appSession.logout();

      final paths =
          requests
              .map(
                (r) => '${r.method} ${r.url.path.replaceFirst('/api/v1', '')}',
              )
              .toList();
      expect(paths, [
        'POST /auth/login',
        'GET /users/me',
        'POST /users/me/push-tokens',
        'DELETE /users/me/push-tokens/${Uri.encodeComponent(phoneToken)}',
        'POST /auth/logout',
      ]);
      // The DELETE still carried the user's access token.
      expect(requests[3].headers['Authorization'], 'Bearer a1');
      await sessionPush.dispose();
    },
  );

  test('app start with nobody logged in deletes the token, keeps a launch tap', () async {
    final launched = FakePushPlatform()..launchedBy = missedDose;
    final cold = PushNotifications(apiWith(backend), launched);
    final coldOpened = <PushMessage>[];
    cold.onOpen = coldOpened.add;
    await cold.init();

    await cold.onNoSession();
    expect(launched.calls, containsAllInOrder(['clearShown', 'deleteToken']));
    expect(requests, isEmpty);

    await cold.onLoggedIn();
    cold.openPending();
    expect(coldOpened.single.type, 'caregiver_missed');
    await cold.dispose();
  });

  test('a restore with no saved session cleans the phone up', () async {
    final api = apiWith(backend); // MemoryTokenStore: nothing remembered
    final cleanPlatform = FakePushPlatform();
    final cleanPush = PushNotifications(api, cleanPlatform);
    await cleanPush.init();
    final appSession = AppSession(api, push: cleanPush);

    expect(await appSession.restore(), isNull);
    await pumpEventQueue();
    expect(cleanPlatform.calls, contains('deleteToken'));
    await cleanPush.dispose();
  });

  test('slow Firebase: the phone is registered once init finishes', () async {
    final slow = FakePushPlatform()..initGate = Completer<void>();
    final slowPush = PushNotifications(apiWith(backend), slow);
    final starting = slowPush.init();

    await slowPush.onLoggedIn(); // session restored before Firebase was ready
    expect(requests, isEmpty);

    slow.initGate!.complete();
    await starting;
    await pumpEventQueue();
    expect(pushRequests(), ['POST /users/me/push-tokens']);
    await slowPush.dispose();
  });

  test('slow Firebase with nobody logged in: the token is deleted once ready', () async {
    final slow = FakePushPlatform()..initGate = Completer<void>();
    final slowPush = PushNotifications(apiWith(backend), slow);
    final starting = slowPush.init();
    await slowPush.onNoSession();
    expect(slow.calls, ['init']); // nothing deleted yet: Firebase isn't ready

    slow.initGate!.complete();
    await starting;
    await pumpEventQueue();
    expect(slow.calls, contains('deleteToken'));
    await slowPush.dispose();
  });

  test('coming back to the app registers again twice a day', () async {
    var now = DateTime(2026, 12, 8, 9);
    final clocked = PushNotifications(apiWith(backend), FakePushPlatform(), clock: () => now);
    await clocked.init();
    await clocked.onLoggedIn();

    now = now.add(const Duration(hours: 2));
    await clocked.onResumed();
    expect(pushRequests(), hasLength(1));

    now = now.add(const Duration(hours: 11));
    await clocked.onResumed();
    expect(pushRequests(), hasLength(2));

    await clocked.beforeLogout();
    requests.clear();
    now = now.add(const Duration(days: 1));
    await clocked.onResumed(); // logged out: nothing
    expect(requests, isEmpty);
    await clocked.dispose();
  });

  test('sendTestPush reads the result', () async {
    final result = await apiWith(backend).sendTestPush();
    expect(
      [result.phones, result.sent, result.removed, result.failed],
      [1, 1, 0, 0],
    );
  });
}

class SocketExceptionLike implements Exception {
  const SocketExceptionLike();
}
