import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/camera_test_page.dart';
import 'package:mediguard/services/app_session.dart';

const square = [
  [0.1, 0.1],
  [0.3, 0.1],
  [0.3, 0.9],
  [0.1, 0.9],
];

Map<String, dynamic> slotJson(int number,
        {int? left = 8, int? used = 2, bool sure = true, String side = 'front'}) =>
    {
      'slot_number': number,
      'pills_left': left,
      'pockets_used': used,
      'strip_side': side,
      'confidence': sure ? 0.93 : 0.3,
      'medicine_name': number == 1 ? 'Panadol' : null,
      'sure': sure,
      'outline': square,
      'pills': [
        {'full': true, 'score': 0.9, 'outline': square},
        {'full': false, 'score': 0.9, 'outline': square},
      ],
    };

Map<String, dynamic> photoJson({String id = 'snap1', bool aligned = true}) => {
      'snapshot_id': id,
      'captured_at': '2026-12-16T06:04:00Z',
      'url': 'http://api.test/$id.jpg',
      'expires_at': '2026-12-16T06:09:00Z',
      'width': 1024,
      'height': 768,
      'aligned': aligned,
      'markers_found': aligned ? 4 : 1,
      'markers_total': 4,
      'error': null,
      'model_version': 'opencv-baseline-1',
      'slots': [
        slotJson(1),
        slotJson(2, left: 0, used: 0, side: 'none'),
        slotJson(3, left: 0, used: 0, side: 'none', sure: false),
        slotJson(4, left: null, used: null, side: 'none', sure: false),
      ],
    };

void main() {
  final device = Device.fromJson(const {
    'id': 'dev1',
    'serial_number': 'MC-0001',
    'name': 'My bottle',
    'firmware_version': '1.0.0',
    'last_seen_at': null,
    'is_online': true,
    'hardware_version': 'drawer-v1',
    'camera_enabled': true,
  });

  /// Answers every call with the current [answer].
  late Object? answer;
  late List<String> paths;
  Future<void> open(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1200, 3600);
    addTearDown(tester.view.reset);
    paths = [];
    session = AppSession(MediCueApi(ApiClient(
      baseUrl: 'http://api.test/api/v1',
      tokenStore: MemoryTokenStore(),
      httpClient: MockClient((r) async {
        paths.add(r.url.path);
        return http.Response(jsonEncode(answer), 200, headers: {'content-type': 'application/json'});
      }),
    )));
    await tester.pumpWidget(MaterialApp(home: CameraTestPage(device: device)));
    await tester.pumpAndSettle();
  }

  testWidgets('shows the squares and the result of each slot', (tester) async {
    answer = {'problem': null, 'photo': photoJson()};
    await open(tester);
    expect(paths, ['/api/v1/devices/dev1/camera-test']);
    final picture = tester.widget<CameraTestPicture>(find.byType(CameraTestPicture));
    expect(picture.photo.slots.first.pills.map((p) => p.full), [true, false]);
    expect(picture.photo.slots.first.outline.first, const Offset(0.1, 0.1));
    expect(find.text('Slot 1 • Panadol'), findsOneWidget);
    expect(find.text('8 pills, 2 empty'), findsOneWidget);
    expect(find.text('Empty slot'), findsOneWidget);
    expect(find.text('Something is here, but no pills were found'), findsOneWidget);
    expect(find.text('Can\'t read this slot: too dark or too bright'), findsOneWidget);
    expect(find.textContaining('only a guess'), findsNothing);
  });

  testWidgets('each slot has its own colour and slot 1 is red', (tester) async {
    expect(slotColor(1), const Color(0xFFE53935));
    expect({for (var n = 1; n <= 4; n++) slotColor(n)}, hasLength(4));
    expect(slotColors, isNot(contains(fullPillColor)));
  });

  testWidgets('says when the slots are a guess', (tester) async {
    answer = {'problem': null, 'photo': photoJson(aligned: false)};
    await open(tester);
    expect(find.textContaining('found 1 of the 4 corner markers'), findsOneWidget);
  });

  testWidgets('waits for a photo, then shows it by itself', (tester) async {
    answer = {'problem': 'The camera is turned off on the server.', 'photo': null};
    await open(tester);
    expect(find.text('The camera is turned off on the server.'), findsOneWidget);
    expect(find.text('Waiting for the first photo…'), findsOneWidget);

    answer = {'problem': null, 'photo': photoJson()};
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.byType(CameraTestPicture), findsOneWidget);

    answer = {'problem': null, 'photo': photoJson(id: 'snap2')};
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(tester.widget<CameraTestPicture>(find.byType(CameraTestPicture)).photo.snapshotId, 'snap2');
  });

  testWidgets('a photo that could not be opened', (tester) async {
    answer = {'problem': null, 'photo': photoJson()..addAll({'width': 0, 'height': 0, 'slots': []})};
    await open(tester);
    expect(find.text('The server could not open the newest photo.'), findsOneWidget);
  });
}
