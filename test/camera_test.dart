import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/devices_page.dart';
import 'package:mediguard/pages/dose_photos_page.dart';
import 'package:mediguard/pages/notifications_page.dart';
import 'package:mediguard/pages/patient_dashboard.dart';
import 'package:mediguard/pages/privacy_camera_page.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/widgets/camera_widgets.dart';

const base = 'http://api.test/api/v1';

http.Response json(Object? body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

Map<String, dynamic> doseJson({
  String id = 'd1',
  String status = 'taken',
  String? verifiedBy = 'camera',
  double? confidence = 0.93,
  bool needsConfirmation = false,
}) =>
    {
      'id': id,
      'schedule_id': 's1',
      'medicine_id': 'm1',
      'medicine_name': 'Glucophage 500 mg',
      'slot_number': 1,
      'scheduled_at': '2026-11-29T06:00:00Z',
      'window_end': '2026-11-29T08:00:00Z',
      'taken_at': status == 'pending' ? null : '2026-11-29T06:05:00Z',
      'status': status,
      'source': status == 'pending' ? null : 'device',
      'verified_by': verifiedBy,
      'confidence': confidence,
      'needs_confirmation': needsConfirmation,
    };

Map<String, dynamic> userJson({String? consentAt}) => {
      'id': 'u1',
      'email': 'rana@example.com',
      'full_name': 'Rana Ali',
      'timezone': 'Africa/Cairo',
      'role': 1,
      'phone_number': null,
      'created_at': '2026-11-01T10:00:00Z',
      'photo_consent_at': consentAt,
    };

Map<String, dynamic> deviceJson({bool camera = true}) => {
      'id': 'dev1',
      'serial_number': 'MC-0001',
      'name': 'My bottle',
      'firmware_version': '1.0.0',
      'last_seen_at': null,
      'is_online': false,
      'hardware_version': 'drawer-v1',
      'camera_enabled': camera,
    };

const photoJson = {
  'snapshot_id': 'snap1',
  'captured_at': '2026-11-29T06:04:00Z',
  'url': 'http://api.test/api/v1/snapshots/file?token=abc',
  'expires_at': '2026-11-29T06:09:00Z',
  'readings': [
    {'slot_number': 2, 'pills_left': null, 'pockets_used': null, 'strip_side': 'none', 'confidence': 0.1},
    {'slot_number': 1, 'pills_left': 9, 'pockets_used': 1, 'strip_side': 'front', 'confidence': 0.97},
  ],
};

AppUser patient({bool consent = false}) => AppUser.fromJson(
    userJson(consentAt: consent ? '2026-11-20T10:00:00Z' : null));

void main() {
  late List<http.Request> requests;

  ApiClient clientWith(Future<http.Response> Function(http.Request) handler) {
    requests = [];
    return ApiClient(
      baseUrl: base,
      tokenStore: MemoryTokenStore(),
      httpClient: MockClient((r) {
        requests.add(r);
        return handler(r);
      }),
    );
  }

  group('API calls', () {
    test('confirmDose posts {"taken": ...} and parses the dose', () async {
      final client = clientWith((r) async => json(doseJson(verifiedBy: 'app')));
      final dose = await MediCueApi(client).confirmDose('d1', taken: true);

      final request = requests.single;
      expect(request.method, 'POST');
      expect(request.url.toString(), '$base/doses/d1/confirm');
      expect(jsonDecode(request.body), {'taken': true});
      expect(dose.verifiedBy, VerifiedBy.app);
      expect(dose.needsConfirmation, isFalse);
    });

    test('confirmDose on an answered dose throws DOSE_CONFIRMATION_NOT_NEEDED', () async {
      final client = clientWith((r) async => json(
          {'detail': "This dose doesn't need confirming.", 'code': 'DOSE_CONFIRMATION_NOT_NEEDED'}, 409));
      await expectLater(
        MediCueApi(client).confirmDose('d1', taken: false),
        throwsA(isA<ApiException>().having((e) => e.code, 'code', 'DOSE_CONFIRMATION_NOT_NEEDED')),
      );
      expect(jsonDecode(requests.single.body), {'taken': false});
    });

    test('getDosePhotos parses photos and sorts readings by slot', () async {
      final client = clientWith((r) async => json([photoJson]));
      final photos = await MediCueApi(client).getDosePhotos('d1');

      expect(requests.single.method, 'GET');
      expect(requests.single.url.toString(), '$base/doses/d1/photos');
      final photo = photos.single;
      expect(photo.snapshotId, 'snap1');
      expect(photo.capturedAt.isUtc, isTrue);
      expect(photo.url, contains('token=abc'));
      expect(photo.readings.map((r) => r.slotNumber), [1, 2]);
      expect(photo.readings.first.pillsLeft, 9);
      expect(photo.readings.last.isReadable, isFalse);
    });

    test('setPhotoConsent patches /users/me and returns the consent date', () async {
      final client = clientWith((r) async => json(userJson(consentAt: '2026-11-29T09:00:00Z')));
      final user = await MediCueApi(client).setPhotoConsent(true);

      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.toString(), '$base/users/me');
      expect(jsonDecode(requests.single.body), {'photo_consent': true});
      expect(user.hasPhotoConsent, isTrue);
      expect(user.photoConsentAt, DateTime.utc(2026, 11, 29, 9));
    });

    test('setCameraEnabled patches only camera_enabled', () async {
      final client = clientWith((r) async => json(deviceJson(camera: false)));
      final device = await MediCueApi(client).setCameraEnabled('dev1', false);

      expect(requests.single.method, 'PATCH');
      expect(requests.single.url.toString(), '$base/devices/dev1');
      expect(jsonDecode(requests.single.body), {'camera_enabled': false});
      expect(device.cameraEnabled, isFalse);
      expect(device.hardwareVersion, 'drawer-v1');
    });
  });

  group('models', () {
    test('a dose parses the camera fields', () {
      final dose = Dose.fromJson(doseJson(needsConfirmation: true));
      expect(dose.verifiedBy, VerifiedBy.camera);
      expect(dose.isCameraVerified, isTrue);
      expect(dose.takenByBottle, isTrue);
      expect(dose.confidence, closeTo(0.93, 1e-9));
      expect(dose.needsConfirmation, isTrue);
    });

    test('a dose from an older server (no camera fields) still parses', () {
      final j = doseJson()
        ..remove('verified_by')
        ..remove('confidence')
        ..remove('needs_confirmation');
      final dose = Dose.fromJson(j);
      expect(dose.verifiedBy, isNull);
      expect(dose.confidence, isNull);
      expect(dose.needsConfirmation, isFalse);
    });

    test('integer confidence and missing device/user fields are tolerated', () {
      expect(Dose.fromJson(doseJson(confidence: null)..['confidence'] = 1).confidence, 1.0);
      final device = Device.fromJson(deviceJson()
        ..remove('hardware_version')
        ..remove('camera_enabled'));
      expect(device.hardwareVersion, isNull);
      expect(device.cameraEnabled, isFalse);
      expect(AppUser.fromJson(userJson()..remove('photo_consent_at')).hasPhotoConsent, isFalse);
    });

    test('notifications carry the server message and the dose id', () {
      AppNotification note(String id, String type, {String? message, String? patientId}) =>
          AppNotification.fromJson({
            'id': id,
            'user_id': 'u1',
            'type': type,
            'created_at': '2026-11-29T06:10:00Z',
            'read_at': null,
            'medicine_name': 'Glucophage',
            'slot_number': 2,
            'scheduled_at': null,
            'patient_id': patientId,
            if (message != null) 'message': message,
          });

      final unconfirmed =
          note('dose_unconfirmed:abc-123', 'dose_unconfirmed', message: 'Did you take your Glucophage? Tap to confirm.');
      expect(unconfirmed.doseId, 'abc-123');
      expect(notificationText(unconfirmed), 'Did you take your Glucophage? Tap to confirm.');

      expect(note('possible_double_dose:d9:cg1', 'possible_double_dose').doseId, 'd9');
      expect(note('strip_unreadable:snap1:2', 'strip_unreadable').doseId, isNull);
      expect(note('low_supply:slot1:2026-11-29', 'low_supply').doseId, isNull);

      // No message (older server): local text.
      expect(notificationText(note('strip_unreadable:snap1:2', 'strip_unreadable')),
          'Turn the Glucophage strip in slot 2 bubbles up, then close the drawer.');
      // Caregiver copies use the patient's name.
      expect(
        notificationText(
          note('possible_double_dose:d9:cg1', 'possible_double_dose',
              message: 'Your patient may have taken a double dose of Glucophage.', patientId: 'p1'),
          patientName: 'Rana',
        ),
        'Rana may have taken a double dose of Glucophage.',
      );
    });

    group('new-strip reminder', () {
      AppNotification supply(
        Map<String, dynamic>? details, {
        String? medicine = 'Concor',
        int? slot = 2,
        String? message,
      }) =>
          AppNotification.fromJson({
            'id': 'low_supply:strip:sl2:2026-12-31',
            'user_id': 'u1',
            'type': 'low_supply',
            'created_at': '2026-12-31T06:10:00Z',
            'read_at': null,
            'medicine_name': medicine,
            'slot_number': slot,
            'scheduled_at': null,
            'patient_id': null,
            'message': message,
            'details': details,
          });
      const empty = {'reason': 'strip_empty', 'pills_seen': 0};
      const lastPill = {'reason': 'strip_last_pill', 'pills_seen': 1};

      test('says which slot needs a new strip', () {
        expect(notificationText(supply(empty)),
            'Slot 2 looks empty. Please check it and add a new strip of Concor.');
        expect(notificationText(supply(lastPill)),
            'Slot 2 looks like it has only one pill left. Please check it and add a new strip of Concor soon.');
      });

      test("shows the server's message when there is one", () {
        expect(notificationText(supply(empty, message: 'From the server.')), 'From the server.');
      });

      test('works without the medicine or the slot', () {
        expect(notificationText(supply(empty, medicine: null)),
            'Slot 2 looks empty. Please check it and add a new strip of your medicine.');
        expect(notificationText(supply(empty, slot: null)),
            'A slot looks empty. Please check it and add a new strip of Concor.');
        expect(notificationText(supply(lastPill, medicine: null, slot: null)),
            'A slot looks like it has only one pill left. Please check it and add a new strip of your medicine soon.');
      });

      test('any other low_supply alert keeps its text', () {
        for (final details in <Map<String, dynamic>?>[
          null,
          {},
          {'reason': null},
          {'reason': 7},
          {'reason': 'something_new'},
        ]) {
          expect(notificationText(supply(details)), 'Concor is running low in slot 2. Refill soon.');
          expect(notificationText(supply(details, medicine: null, slot: null)),
              'a medicine is running low. Refill soon.');
        }
      });
    });

    test('reading labels', () {
      PhotoReading r(int? pills, String side) => PhotoReading(
          slotNumber: 1, pillsLeft: pills, pocketsUsed: null, stripSide: side, confidence: 0.9);
      expect(readingLabel(r(9, StripSide.front)), 'Slot 1 · 9 pills left · bubbles up');
      expect(readingLabel(r(1, StripSide.back)), 'Slot 1 · 1 pill left · foil up');
      expect(readingLabel(r(null, StripSide.none)), 'Slot 1 · unreadable');
    });

    test('camera state per bottle', () {
      final on = Device.fromJson(deviceJson());
      final off = Device.fromJson(deviceJson(camera: false));
      expect(cameraStateFor(patient(), on), CameraState.noConsent);
      expect(cameraStateFor(patient(consent: true), off), CameraState.offForBottle);
      expect(cameraStateFor(patient(consent: true), on), CameraState.on);
    });
  });

  group('widgets', () {
    Widget host(Widget child) => MaterialApp(home: Scaffold(body: child));

    testWidgets('badges for camera, bottle and unconfirmed doses', (tester) async {
      await tester.pumpWidget(host(Column(children: [
        DoseVerificationBadge(Dose.fromJson(doseJson())),
        DoseVerificationBadge(Dose.fromJson(doseJson(id: 'd2', verifiedBy: 'device', confidence: null))),
        DoseVerificationBadge(Dose.fromJson(doseJson(id: 'd3', needsConfirmation: true))),
        DoseVerificationBadge(Dose.fromJson(doseJson(id: 'd4', verifiedBy: 'app'))),
      ])));
      expect(find.text('Verified by camera'), findsOneWidget);
      expect(find.text('Taken • by bottle'), findsOneWidget);
      expect(find.text('Needs confirming'), findsOneWidget);
      expect(DoseVerificationBadge.showsFor(Dose.fromJson(doseJson(verifiedBy: 'app'))), isFalse);
    });

    testWidgets('the confirm card answers Yes and No', (tester) async {
      final answers = <bool>[];
      await tester.pumpWidget(host(ConfirmDoseCard(
        dose: Dose.fromJson(doseJson(needsConfirmation: true)),
        onAnswer: answers.add,
      )));
      expect(find.text('Did you take your Glucophage 500 mg?'), findsOneWidget);
      await tester.tap(find.text('Yes, I took it'));
      await tester.tap(find.text('No'));
      expect(answers, [true, false]);
    });

    testWidgets('dashboard: "Did you take it?" calls confirm, then reloads', (tester) async {
      tester.view.physicalSize = const Size(900, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var confirmed = false;
      session = AppSession(MediCueApi(clientWith((r) async {
        final path = r.url.path.replaceFirst('/api/v1', '');
        if (r.method == 'POST' && path == '/doses/d1/confirm') {
          confirmed = true;
          return json(doseJson(verifiedBy: 'camera'));
        }
        return switch (path) {
          '/doses/today' => json([doseJson(needsConfirmation: !confirmed)]),
          '/doses/adherence' => json({
              'taken': 1, 'late': 0, 'missed': 0, 'skipped': 0, 'pending': 0, 'total': 1,
              'adherence_percent': 100.0, 'on_time_percent': 100.0,
            }),
          '/notifications/unread-count' => json({'unread': 0}),
          _ => json([]),
        };
      })));
      session.updateUser(patient(consent: true));

      await tester.pumpWidget(const MaterialApp(home: PatientDashboard()));
      await tester.pumpAndSettle();

      expect(find.text('Did you take your Glucophage 500 mg?'), findsOneWidget);
      expect(find.text('Needs confirming'), findsOneWidget);

      await tester.tap(find.text('Yes, I took it'));
      await tester.pumpAndSettle();

      final confirm = requests.singleWhere((r) => r.url.path.endsWith('/confirm'));
      expect(jsonDecode(confirm.body), {'taken': true});
      expect(find.text('Did you take your Glucophage 500 mg?'), findsNothing);
      expect(find.text('Verified by camera'), findsOneWidget);
      expect(find.text('See photo'), findsOneWidget);
    });

    testWidgets('photo viewer: readings, and one refetch when the image fails', (tester) async {
      session = AppSession(MediCueApi(clientWith((r) async => json([photoJson]))));
      await tester.pumpWidget(MaterialApp(home: DosePhotosPage(dose: Dose.fromJson(doseJson()))));
      await tester.pumpAndSettle();

      expect(find.text('Slot 1 · 9 pills left · bubbles up'), findsOneWidget);
      expect(find.text('Slot 2 · unreadable'), findsOneWidget);
      // The test HTTP stack answers images with 400, like an expired link:
      // the page asks once more for fresh links, and no more.
      expect(requests.where((r) => r.url.path.endsWith('/photos')), hasLength(2));
      expect(find.text("Couldn't load this photo."), findsOneWidget);
    });

    testWidgets('photo viewer: no photo', (tester) async {
      session = AppSession(MediCueApi(clientWith((r) async => json([]))));
      await tester.pumpWidget(MaterialApp(home: DosePhotosPage(dose: Dose.fromJson(doseJson()))));
      await tester.pumpAndSettle();
      expect(find.textContaining('No photo for this dose'), findsOneWidget);
    });

    testWidgets('turning consent off asks first, then sends photo_consent false', (tester) async {
      session = AppSession(MediCueApi(clientWith((r) async => json(userJson()))));
      session.updateUser(patient(consent: true));
      await tester.pumpWidget(const MaterialApp(home: PrivacyCameraPage()));
      expect(find.textContaining('Law 151/2020'), findsOneWidget);

      await tester.tap(find.byKey(const Key('photo-consent-switch')));
      await tester.pumpAndSettle();
      expect(find.text('Turn off the camera?'), findsOneWidget);
      expect(requests, isEmpty);

      await tester.tap(find.text('Turn off and delete'));
      await tester.pumpAndSettle();
      expect(jsonDecode(requests.single.body), {'photo_consent': false});
      expect(session.user!.hasPhotoConsent, isFalse);
    });

    testWidgets('bottles page: camera status and switch', (tester) async {
      var camera = true;
      session = AppSession(MediCueApi(clientWith((r) async {
        if (r.method == 'PATCH') {
          camera = jsonDecode(r.body)['camera_enabled'] as bool;
          return json(deviceJson(camera: camera));
        }
        if (r.url.path.endsWith('/slots')) return json([]);
        return json([deviceJson(camera: camera)]);
      })));
      session.updateUser(patient());
      await tester.pumpWidget(const MaterialApp(home: DevicesPage()));
      await tester.pumpAndSettle();
      expect(find.text('Turn on photo consent to use the camera'), findsOneWidget);
      expect(find.text('Turn on photo consent'), findsOneWidget);

      session.updateUser(patient(consent: true));
      await tester.tap(find.byKey(const Key('camera-switch-dev1')));
      await tester.pumpAndSettle();
      expect(jsonDecode(requests.last.body), {'camera_enabled': false});
      expect(find.text('Camera off for this bottle'), findsOneWidget);

      await tester.tap(find.byKey(const Key('camera-switch-dev1')));
      await tester.pumpAndSettle();
      expect(find.text('Camera on'), findsOneWidget);
    });

    testWidgets('notifications: tapping a new-strip reminder marks it read', (tester) async {
      var read = false;
      session = AppSession(MediCueApi(clientWith((r) async {
        if (r.url.path.endsWith('/read')) {
          read = true;
          return json({});
        }
        return json([
          {
            'id': 'low_supply:strip:sl2:2026-12-31',
            'user_id': 'u1',
            'type': 'low_supply',
            'created_at': '2026-12-31T06:10:00Z',
            'read_at': read ? '2026-12-31T06:20:00Z' : null,
            'medicine_name': 'Concor',
            'slot_number': 2,
            'scheduled_at': null,
            'patient_id': null,
            'details': {'reason': 'strip_empty', 'pills_seen': 0},
          }
        ]);
      })));
      session.updateUser(patient(consent: true));
      await tester.pumpWidget(const MaterialApp(home: NotificationsPage()));
      await tester.pumpAndSettle();
      expect(find.text('Unread 1'), findsOneWidget);
      expect(find.byIcon(Icons.inventory_2_outlined), findsOneWidget);

      await tester.tap(
          find.text('Slot 2 looks empty. Please check it and add a new strip of Concor.'));
      await tester.pumpAndSettle();
      expect(requests.where((r) => r.url.path.endsWith('/read')), hasLength(1));
      expect(find.text('Unread 0'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('notifications: dose_unconfirmed asks and confirms the linked dose', (tester) async {
      session = AppSession(MediCueApi(clientWith((r) async {
        if (r.url.path.endsWith('/confirm')) return json(doseJson(verifiedBy: 'camera'));
        if (r.url.path.endsWith('/read')) return json({});
        return json([
          {
            'id': 'dose_unconfirmed:d1',
            'user_id': 'u1',
            'type': 'dose_unconfirmed',
            'created_at': '2026-11-29T06:10:00Z',
            'read_at': null,
            'medicine_name': 'Glucophage',
            'slot_number': 1,
            'scheduled_at': '2026-11-29T06:00:00Z',
            'patient_id': null,
            'message': 'Did you take your Glucophage? Tap to confirm.',
          }
        ]);
      })));
      session.updateUser(patient(consent: true));
      await tester.pumpWidget(const MaterialApp(home: NotificationsPage()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Did you take your Glucophage? Tap to confirm.'));
      await tester.pumpAndSettle();
      expect(find.text('Did you take your Glucophage?'), findsOneWidget); // the dialog
      await tester.tap(find.text('Yes, I took it'));
      await tester.pumpAndSettle();

      final confirm = requests.singleWhere((r) => r.url.path.endsWith('/confirm'));
      expect(confirm.url.path, endsWith('/doses/d1/confirm'));
      expect(jsonDecode(confirm.body), {'taken': true});
    });
  });
}
