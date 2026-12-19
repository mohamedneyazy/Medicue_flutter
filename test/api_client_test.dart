import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';

const base = 'http://api.test/api/v1';

http.Response json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> tokens(String n) =>
    {'access_token': 'access-$n', 'refresh_token': 'refresh-$n', 'token_type': 'bearer', 'expires_in': 1800};

const doseJson = {
  'id': 'd1',
  'schedule_id': 's1',
  'medicine_id': 'm1',
  'medicine_name': 'Glucophage 500 mg',
  'slot_number': 1,
  'scheduled_at': '2026-11-29T06:00:00Z',
  'window_end': '2026-11-29T06:30:00Z',
  'taken_at': null,
  'status': 'pending',
  'source': null,
};

void main() {
  late MemoryTokenStore store;
  late List<http.Request> requests;

  ApiClient clientWith(Future<http.Response> Function(http.Request) handler) {
    requests = [];
    return ApiClient(
      baseUrl: base,
      tokenStore: store,
      httpClient: MockClient((r) {
        requests.add(r);
        return handler(r);
      }),
    );
  }

  setUp(() => store = MemoryTokenStore());

  test('login saves the refresh token and later calls send the access token', () async {
    final client = clientWith((r) async {
      if (r.url.path.endsWith('/auth/login')) return json(tokens('1'));
      return json(doseJson);
    });
    final api = MediCueApi(client);

    await api.login('a@example.com', 'secret-pass');
    expect(await store.readRefreshToken(), 'refresh-1');
    expect(jsonDecode(requests.first.body), {'email': 'a@example.com', 'password': 'secret-pass'});

    await client.get('/doses/today');
    expect(requests.last.headers['Authorization'], 'Bearer access-1');
  });

  test('"Remember me" off keeps the refresh token in memory only', () async {
    final client = clientWith((r) async => json(tokens('1')));
    await MediCueApi(client).login('a@example.com', 'x', remember: false);
    expect(await store.readRefreshToken(), isNull);
    expect(await client.currentRefreshToken(), 'refresh-1');
  });

  test('an expired access token is refreshed once and the call retried', () async {
    await store.saveRefreshToken('refresh-1');
    var meCalls = 0;
    final client = clientWith((r) async {
      if (r.url.path.endsWith('/auth/refresh')) {
        expect(jsonDecode(r.body), {'refresh_token': 'refresh-1'});
        return json(tokens('2'));
      }
      meCalls++;
      if (r.headers['Authorization'] != 'Bearer access-2') {
        return json({'detail': 'Token expired.', 'code': 'NOT_AUTHENTICATED'}, 401);
      }
      return json({'ok': true});
    });

    expect(await client.get('/users/me'), {'ok': true});
    expect(meCalls, 2);
    expect(await store.readRefreshToken(), 'refresh-2'); // rotated
  });

  test('concurrent 401s share a single refresh', () async {
    await store.saveRefreshToken('refresh-1');
    var refreshes = 0;
    final client = clientWith((r) async {
      if (r.url.path.endsWith('/auth/refresh')) {
        refreshes++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return json(tokens('2'));
      }
      return r.headers['Authorization'] == 'Bearer access-2'
          ? json([])
          : json({'detail': 'x', 'code': 'NOT_AUTHENTICATED'}, 401);
    });

    await Future.wait([client.get('/a'), client.get('/b'), client.get('/c')]);
    expect(refreshes, 1);
  });

  test('a dead refresh token ends the session', () async {
    await store.saveRefreshToken('refresh-old');
    var expired = false;
    final client = clientWith(
      (r) async => json({'detail': 'Please log in again.', 'code': 'NOT_AUTHENTICATED'}, 401),
    )..onSessionExpired = () => expired = true;

    await expectLater(
      client.get('/users/me'),
      throwsA(isA<ApiException>().having((e) => e.statusCode, 'status', 401)),
    );
    expect(expired, isTrue);
    expect(await store.readRefreshToken(), isNull);
  });

  test('backend errors keep their code and user-facing message', () async {
    final client = clientWith((r) async => json(
          {'detail': 'This dose can no longer be recorded: its window has closed.', 'code': 'DOSE_WINDOW_CLOSED'},
          409,
        ));
    await expectLater(
      MediCueApi(client).takeDose('d1'),
      throwsA(isA<ApiException>()
          .having((e) => e.code, 'code', 'DOSE_WINDOW_CLOSED')
          .having((e) => e.message, 'message', contains('window has closed'))),
    );
  });

  test('validation errors show the first message without the "Value error" prefix', () async {
    final client = clientWith((r) async => json({
          'detail': [
            {'loc': ['body'], 'msg': 'Value error, Give a name, or choose the medicine from the catalog.', 'type': 'value_error'}
          ],
          'code': 'VALIDATION_ERROR',
        }, 422));
    await expectLater(
      MediCueApi(client).createMedicine(),
      throwsA(isA<ApiException>()
          .having((e) => e.message, 'message', 'Give a name, or choose the medicine from the catalog.')),
    );
  });

  test('no connection becomes a friendly NETWORK_ERROR', () async {
    final client = clientWith((r) async => throw http.ClientException('connection refused'));
    await expectLater(
      client.get('/health'),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'NETWORK_ERROR')),
    );
  });

  test('query parameters skip nulls and doses parse with UTC times', () async {
    final client = clientWith((r) async => json([doseJson]));
    final doses = await MediCueApi(client).doses(from: DateTime(2026, 11, 23));

    expect(requests.single.url.queryParameters, {'from': '2026-11-23'});
    final dose = doses.single;
    expect(dose.medicineName, 'Glucophage 500 mg');
    expect(dose.scheduledAt.isUtc, isTrue);
    expect(dose.isPending, isTrue);
    expect(dose.status, DoseStatus.pending);
  });

  test('createSchedule sends the shape the backend expects', () async {
    final client = clientWith((r) async => json({
          'id': 'sc1',
          'medicine_id': 'm1',
          'slot_id': 'sl1',
          'times': ['08:00', '20:00'],
          'days_of_week': [1, 2, 3, 4, 5, 6, 7],
          'start_date': '2026-11-29',
          'end_date': null,
          'every_n_days': 1,
          'is_active': true,
        }, 201));
    await MediCueApi(client).createSchedule(
      medicineId: 'm1',
      slotId: 'sl1',
      times: ['08:00', '20:00'],
      startDate: DateTime(2026, 11, 29),
    );
    expect(jsonDecode(requests.single.body), {
      'medicine_id': 'm1',
      'slot_id': 'sl1',
      'times': ['08:00', '20:00'],
      'days_of_week': [1, 2, 3, 4, 5, 6, 7],
      'start_date': '2026-11-29',
    });
  });
}
