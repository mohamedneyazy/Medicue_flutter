import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/main.dart' show supportedLocales;
import 'package:mediguard/models/models.dart';
import 'package:mediguard/pages/camera_test_page.dart';
import 'package:mediguard/pages/slot_positions_page.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/app_session.dart';
import 'package:mediguard/services/slot_geometry.dart';
import 'package:mediguard/theme/app_theme.dart';

import 'camera_test_page_test.dart' show photoJson;
import 'drawer_picture.dart';
import 'layout_smoke_test.dart' as smoke;

/// 5 lines that lean a little, as saved by the owner before.
final savedEdges = [
  for (var i = 0; i < 5; i++)
    [
      [0.12 + 0.19 * i, 0.2],
      [0.1 + 0.2 * i, 0.8],
    ],
];

Map<String, dynamic> printedDrawer({
  String id = 'snap1',
  List<Object>? edges,
  bool aligned = false,
  String? error,
}) =>
    photoJson(id: id, aligned: aligned)
      ..addAll({'markers_total': 0, 'markers_found': 0, 'slot_edges': edges, 'error': error});

http.Response reply(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status, headers: {'content-type': 'application/json'});

void main() {
  group('lines', () {
    test('5 even lines fit, crossed and mirrored ones do not', () {
      final even = evenSlotLines();
      expect(even, hasLength(5));
      expect(slotLinesFit(even), isTrue);
      expect(slotLinesFit(even.reversed.toList()), isFalse, reason: 'mirrored');
      expect(slotLinesFit([even[0], even[2], even[1], even[3], even[4]]), isFalse);
      expect(slotLinesFit([even[0], even[0], even[2], even[3], even[4]]), isFalse);
    });

    test('swapping sides turns the drawer half way round and stays clockwise', () {
      final even = evenSlotLines();
      final swapped = swapSides(even);
      expect(slotLinesFit(swapped), isTrue);
      expect(swapped.first.top, even.last.bottom);
      expect(swapped.first.bottom, even.last.top);
      expect(swapSides(swapped).first.top, even.first.top);
    });

    test('inner lines follow the corners in perspective', () {
      // The far side is shorter: the walls there are closer together on that side.
      final lines = InnerLines.even().between(
        const SlotLine(Offset(0.1, 0.1), Offset(0.3, 0.9)),
        const SlotLine(Offset(0.9, 0.1), Offset(0.7, 0.9)),
      );
      expect(slotLinesFit(lines), isTrue);
      expect(lines[2].top.dx, closeTo(0.5, 1e-9));
      expect(lines[2].bottom.dx, closeTo(0.5, 1e-9));
      expect(lines[1].top.dy, closeTo(0.1, 1e-9));

      // One side nearer to the camera: the walls there look wider apart.
      final near = InnerLines.even().between(
        const SlotLine(Offset(0.1, 0.1), Offset(0.1, 0.9)),
        const SlotLine(Offset(0.9, 0.3), Offset(0.9, 0.7)),
      );
      final gaps = [for (var i = 0; i < 4; i++) near[i + 1].top.dx - near[i].top.dx];
      expect(gaps[0], greaterThan(gaps[1]));
      expect(gaps[2], greaterThan(gaps[3]));
    });

    test('a changed inner line keeps its place when the corners move', () {
      final lines = evenSlotLines();
      lines[1] = const SlotLine(Offset(0.25, 0.15), Offset(0.3, 0.85));
      final same = InnerLines.of(lines).between(lines.first, lines.last);
      for (var i = 0; i < 5; i++) {
        expect((same[i].top - lines[i].top).distance, lessThan(1e-9));
        expect((same[i].bottom - lines[i].bottom).distance, lessThan(1e-9));
      }
    });

    test('crossed corners never give a point outside the photo', () {
      final lines = InnerLines.even().between(
        const SlotLine(Offset(0.9, 0.9), Offset(0.1, 0.1)),
        const SlotLine(Offset(0.1, 0.9), Offset(0.9, 0.1)),
      );
      for (final p in [for (final l in lines) ...[l.top, l.bottom]]) {
        expect(p.dx.isFinite && p.dy.isFinite, isTrue);
        expect(const Rect.fromLTRB(0, 0, 1.0001, 1.0001).contains(p), isTrue);
      }
    });
  });

  final device = Device.fromJson(smoke.device);
  late List<http.Request> requests;
  late Future<http.Response> Function(http.Request) server;

  setUp(() {
    requests = [];
    server = (_) async => reply({'edges': [], 'guard_markers': 0});
    session = AppSession(MediCueApi(ApiClient(
      baseUrl: 'http://api.test/api/v1',
      tokenStore: MemoryTokenStore(),
      httpClient: MockClient((r) {
        requests.add(r);
        return server(r);
      }),
    )));
  });

  Finder handle(int line, String end) => find.byKey(ValueKey('slot-handle-$line-$end'));

  Widget app(Widget home, {String language = 'en', double textScale = 1}) => MaterialApp(
        theme: buildAppTheme(),
        locale: Locale(language),
        supportedLocales: supportedLocales,
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        builder: (context, child) => MediaQuery.withClampedTextScaling(
          minScaleFactor: textScale,
          maxScaleFactor: textScale,
          child: child!,
        ),
        home: home,
      );

  /// Opens the page from another one, so it can close. Returns what it closed with.
  Future<List<bool?>> open(
    WidgetTester tester, {
    List<Object>? edges,
    ImageProvider Function(CameraTestPhoto)? picture,
    Size size = const Size(360, 740),
    String language = 'en',
    double textScale = 1,
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await appPrefs.setLanguage(language);
    addTearDown(() => appPrefs.setLanguage('en'));
    final drawn = ReadyPicture(drawDrawer());
    final closed = <bool?>[];
    await tester.pumpWidget(app(
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => closed.add(await Navigator.push<bool>(
              context,
              MaterialPageRoute(
                builder: (_) => SlotPositionsPage(
                  device: device,
                  photo: CameraTestPhoto.fromJson(printedDrawer(edges: edges)),
                  picture: picture ?? (_) => drawn,
                ),
              ),
            )),
            child: const Text('open'),
          ),
        ),
      ),
      language: language,
      textScale: textScale,
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    return closed;
  }

  List<dynamic> savedLines() =>
      (jsonDecode(requests.lastWhere((r) => r.method == 'PUT').body) as Map)['edges'] as List;

  Future<void> saveNow(WidgetTester tester) async {
    if (find.text('Next').evaluate().isNotEmpty) {
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
  }

  testWidgets('step 1 has 4 corners, step 2 all 10 ends', (tester) async {
    await open(tester);
    expect(handle(0, 'top'), findsOneWidget);
    expect(handle(4, 'bottom'), findsOneWidget);
    expect(handle(2, 'top'), findsNothing);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 5; i++) {
      expect(handle(i, 'top'), findsOneWidget);
      expect(handle(i, 'bottom'), findsOneWidget);
    }
  });

  testWidgets('dragging a corner takes the inner lines along, and saves', (tester) async {
    final closed = await open(tester);
    // The photo is 308 wide and 231 high on this screen: 1024 x 768 with a free edge.
    await tester.drag(handle(0, 'top'), const Offset(30.8, 23.1));
    await tester.pump();
    await tester.drag(handle(0, 'bottom'), const Offset(30.8, 0));
    await tester.pump();
    await saveNow(tester);

    final request = requests.single;
    expect(request.method, 'PUT');
    expect(request.url.path, '/api/v1/devices/dev1/camera/slot-positions');
    expect((jsonDecode(request.body) as Map)['snapshot_id'], 'snap1');
    final lines = savedLines();
    expect(lines, hasLength(5));
    expect(lines[0][0][0], closeTo(0.2, 0.002));
    expect(lines[0][0][1], closeTo(0.25, 0.002));
    expect(lines[0][1][0], closeTo(0.2, 0.002));
    expect(lines[4][0], [0.9, 0.15]);
    expect(lines[2][1][0], inInclusiveRange(0.5, 0.6)); // it was 0.5
    expect(closed, [true]);
  });

  testWidgets('step 2 moves one end only', (tester) async {
    await open(tester, edges: savedEdges);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.drag(handle(2, 'bottom'), const Offset(-15.4, 0));
    await tester.pump();
    await saveNow(tester);
    final lines = savedLines();
    expect(lines[2][1][0], closeTo(0.45, 0.002));
    expect(lines[2][0], savedEdges[2][0]);
    for (final i in [0, 1, 3, 4]) {
      for (final end in [0, 1]) {
        expect(lines[i][end][0], closeTo(savedEdges[i][end][0], 1e-4));
        expect(lines[i][end][1], closeTo(savedEdges[i][end][1], 1e-4));
      }
    }
  });

  testWidgets('a handle can not leave the photo', (tester) async {
    await open(tester);
    await tester.drag(handle(0, 'top'), const Offset(-300, -400));
    await tester.pump();
    await saveNow(tester);
    expect(savedLines()[0][0], [0.0, 0.0]);
  });

  testWidgets('swap sides turns the order and both ends', (tester) async {
    await open(tester, edges: savedEdges);
    await tester.tap(find.text('Swap sides'));
    await tester.pump();
    await saveNow(tester);
    final lines = savedLines();
    for (var i = 0; i < 5; i++) {
      expect(lines[i][0][0], closeTo(savedEdges[4 - i][1][0], 1e-4));
      expect(lines[i][0][1], closeTo(savedEdges[4 - i][1][1], 1e-4));
      expect(lines[i][1][0], closeTo(savedEdges[4 - i][0][0], 1e-4));
    }
  });

  testWidgets('start again puts back 5 even lines and step 1', (tester) async {
    await open(tester, edges: savedEdges);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Start again'));
    await tester.pumpAndSettle();
    expect(find.text('Step 1 of 2: the corners'), findsOneWidget);
    await saveNow(tester);
    expect(savedLines()[1][0], [0.3, 0.15]);
  });

  testWidgets('the magnifier shows only while dragging, away from the finger', (tester) async {
    await open(tester);
    final magnifier = find.byKey(const Key('magnifier'));
    expect(magnifier, findsNothing);
    final finger = await tester.startGesture(tester.getCenter(handle(0, 'top')));
    await finger.moveBy(const Offset(4, 4));
    await tester.pump();
    expect(tester.getCenter(magnifier).dx, greaterThan(180));
    await finger.up();
    await tester.pump();
    expect(magnifier, findsNothing);
    final other = await tester.startGesture(tester.getCenter(handle(4, 'top')));
    await other.moveBy(const Offset(4, 4));
    await tester.pump();
    expect(tester.getCenter(magnifier).dx, lessThan(180));
    await other.up();
    await tester.pump();
  });

  testWidgets('zoomed in, the same finger movement moves a line less', (tester) async {
    await open(tester, edges: savedEdges);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Zoom in'));
    await tester.pumpAndSettle();
    await tester.drag(handle(2, 'top'), const Offset(30.8, 0));
    await tester.pump();
    await saveNow(tester);
    expect(savedLines()[2][0][0], closeTo(0.5 + 0.1 / 1.6, 0.002));
  });

  testWidgets('turning the phone while zoomed in keeps the same spot in the middle',
      (tester) async {
    await open(tester, edges: savedEdges);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    for (var i = 0; i < 4; i++) {
      await tester.tap(find.byTooltip('Zoom in'));
      await tester.pumpAndSettle();
    }
    final viewer = find.byType(InteractiveViewer);
    final photo = find.descendant(of: viewer, matching: find.byType(RawImage));
    // Where the middle of the visible area is on the photo, 0..1.
    Offset middle() {
      final r = tester.getRect(photo);
      final p = tester.getCenter(viewer) - r.topLeft;
      return Offset(p.dx / r.width, p.dy / r.height);
    }

    // The bottom right corner of the drawer.
    final view = tester.widget<InteractiveViewer>(viewer).transformationController!;
    final move = tester.getCenter(viewer) - tester.getCenter(handle(4, 'bottom'));
    view.value = view.value.clone()..leftTranslateByDouble(move.dx, move.dy, 0, 1);
    await tester.pumpAndSettle();
    final before = middle();
    expect(before.dx, closeTo(0.9, 0.01));
    expect(before.dy, closeTo(0.8, 0.01));

    for (final size in [const Size(740, 360), const Size(360, 740)]) {
      await tester.binding.setSurfaceSize(size);
      await tester.pumpAndSettle();
      expect((middle() - before).distance, lessThan(0.02), reason: '$size');
      expect(handle(4, 'bottom').hitTestable(), findsOneWidget, reason: '$size');
    }
  });

  testWidgets('crossed lines are not sent', (tester) async {
    final closed = await open(tester);
    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    await tester.drag(handle(1, 'top'), const Offset(140, 0));
    await tester.pump();
    await saveNow(tester);
    expect(find.textContaining('The lines cross'), findsOneWidget);
    expect(requests, isEmpty);
    expect(closed, isEmpty);
  });

  for (final (status, code, text) in [
    (400, 'SLOT_POSITIONS_INVALID', "These positions don't fit the drawer"),
    (429, 'RATE_LIMITED', 'Too many attempts. Wait a minute'),
    (503, 'VISION_NOT_READY', "The camera test isn't available right now"),
  ]) {
    testWidgets('$code is explained and the lines stay', (tester) async {
      final closed = await open(tester, edges: savedEdges);
      server = (_) async => reply({
            'detail': code == 'SLOT_POSITIONS_INVALID'
                ? "These positions don't fit the drawer. Put each line on the wall between two "
                    'slots, with slot 1 first.'
                : 'server words',
            'code': code,
          }, status);
      await saveNow(tester);
      expect(find.textContaining(text), findsOneWidget);
      expect(closed, isEmpty);
      server = (_) async => reply({'edges': [], 'guard_markers': 0});
      await saveNow(tester);
      expect(closed, [true]);
    });
  }

  testWidgets('no internet while saving', (tester) async {
    await open(tester);
    server = (_) async => throw http.ClientException('offline');
    await saveNow(tester);
    expect(find.textContaining("Can't reach the MediCue server"), findsOneWidget);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('a deleted photo: keeps the lines and offers the newest photo', (tester) async {
    await open(tester, edges: savedEdges);
    server = (_) async => reply({'detail': 'x', 'code': 'PHOTO_NOT_FOUND'}, 404);
    await saveNow(tester);
    expect(find.textContaining('This photo was deleted'), findsOneWidget);
    server = (r) async => reply(r.method == 'GET'
        ? {'problem': null, 'photo': printedDrawer(id: 'snap2')}
        : {'edges': [], 'guard_markers': 0});
    await tester.tap(find.text('Show the newest photo'));
    await tester.pumpAndSettle();
    await saveNow(tester);
    expect((jsonDecode(requests.last.body) as Map)['snapshot_id'], 'snap2');
    expect(savedLines()[0][0][0], closeTo(savedEdges[0][0][0], 1e-4));
  });

  testWidgets('a photo that does not load can be tried again with a new link', (tester) async {
    server = (_) async => reply({'problem': null, 'photo': printedDrawer(id: 'snap2')});
    final drawn = ReadyPicture(drawDrawer());
    await open(tester,
        picture: (photo) => photo.snapshotId == 'snap2' ? drawn : const BrokenPicture());
    expect(find.text("Couldn't load the photo."), findsOneWidget);
    expect(handle(0, 'top'), findsNothing);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(handle(0, 'top'), findsOneWidget);
  });

  testWidgets('cancel asks first only when something changed', (tester) async {
    final closed = await open(tester);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(closed, [false]);

    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.drag(handle(0, 'top'), const Offset(20, 0));
    await tester.pump();
    await tester.binding.handlePopRoute(); // the phone's back button
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tester.tap(find.text('Leave'));
    await tester.pumpAndSettle();
    expect(closed, [false, false]);
    expect(requests, isEmpty);
  });

  testWidgets('screen readers get a name and small steps for each handle', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel('Line 1 of 5, top end'), findsOneWidget);
    expect(find.bySemanticsLabel('Line 5 of 5, bottom end'), findsOneWidget);
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    final data = tester
        .getSemantics(find.bySemanticsLabel('Line 1 of 5, top end'))
        .getSemanticsData();
    expect(data.hasAction(SemanticsAction.customAction), isTrue);
    for (final scroll in [
      SemanticsAction.scrollLeft,
      SemanticsAction.scrollRight,
      SemanticsAction.scrollUp,
      SemanticsAction.scrollDown,
    ]) {
      expect(data.hasAction(scroll), isFalse, reason: 'it would move the line a long way');
    }
    semantics.dispose();
  });

  for (final language in ['en', 'ar']) {
    for (final (size, scale) in [
      (const Size(320, 568), 1.0),
      (const Size(360, 740), 1.3),
      (const Size(360, 740), 2.0),
      (const Size(740, 360), 1.3),
    ]) {
      testWidgets('fits ${size.width.round()}x${size.height.round()}, text x$scale, $language',
          (tester) async {
        await open(tester, size: size, language: language, textScale: scale);
        expect(handle(0, 'top').hitTestable(), findsOneWidget);
        await tester.tap(find.text(language == 'en' ? 'Next' : 'التالي'));
        await tester.pumpAndSettle();
        expect(find.text(language == 'en' ? 'Save' : 'حفظ').hitTestable(), findsOneWidget);
        // Slot 1 stays on the left of the photo in Arabic too.
        expect(tester.getCenter(handle(0, 'top')).dx,
            lessThan(tester.getCenter(handle(4, 'top')).dx));
      });
    }
  }

  group('camera test page', () {
    late Map<String, dynamic> photo;

    Future<void> openTest(WidgetTester tester, {String language = 'en'}) async {
      await tester.binding.setSurfaceSize(const Size(360, 1800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await appPrefs.setLanguage(language);
      addTearDown(() => appPrefs.setLanguage('en'));
      server = (r) async => r.method == 'GET'
          ? reply({'problem': null, 'photo': photo})
          : reply({'edges': [], 'guard_markers': 0});
      await tester.pumpWidget(app(CameraTestPage(device: device), language: language));
      await tester.pumpAndSettle();
    }

    int gets() => requests.where((r) => r.method == 'GET').length;

    testWidgets('no positions yet: explains it and opens the page', (tester) async {
      photo = printedDrawer(error: 'slot positions not set');
      await openTest(tester);
      expect(find.text('Show the camera where the slots are'), findsOneWidget);
      expect(find.textContaining('corner markers'), findsNothing);
      expect(find.text('Change slot positions'), findsNothing);
      await tester.tap(find.text('Set slot positions'));
      await tester.pumpAndSettle();
      expect(find.byType(SlotPositionsPage), findsOneWidget);

      // Newer photos don't disturb the marking: the test page waits.
      final before = gets();
      await tester.pump(const Duration(seconds: 30));
      expect(gets(), before);
    });

    testWidgets('the camera moved', (tester) async {
      photo = printedDrawer(
        edges: savedEdges,
        error: 'the camera moved: set the slot positions again',
      );
      await openTest(tester);
      expect(find.text('The camera moved'), findsOneWidget);
      expect(find.text('Set slot positions'), findsOneWidget);
    });

    testWidgets('positions set: offers to change them', (tester) async {
      photo = printedDrawer(edges: savedEdges, aligned: true);
      await openTest(tester);
      expect(find.byKey(const Key('set-slot-positions-card')), findsNothing);
      expect(find.text('Change slot positions'), findsOneWidget);
    });

    testWidgets('after saving, the same photo shows its new result and link', (tester) async {
      photo = printedDrawer();
      await openTest(tester);
      final page = tester.element(find.byType(CameraTestPage));
      await tester.tap(find.text('Set slot positions'));
      await tester.pumpAndSettle();
      photo = printedDrawer(edges: savedEdges, aligned: true)..['url'] = 'http://api.test/new.jpg';
      Navigator.of(page).pop(true); // what the page does after saving
      await tester.pumpAndSettle();
      expect(find.text('Slot positions saved.'), findsOneWidget);
      expect(find.text('Change slot positions'), findsOneWidget);
      final picture = tester.widget<CameraTestPicture>(find.byType(CameraTestPicture));
      expect(picture.photo.url, 'http://api.test/new.jpg');
    });

    testWidgets('a full reload asked for during a refresh is not lost', (tester) async {
      photo = printedDrawer();
      await openTest(tester);
      server = (_) async {
        final now = jsonDecode(jsonEncode(photo)) as Map<String, dynamic>;
        await Future<void>.delayed(const Duration(milliseconds: 500));
        return reply({'problem': null, 'photo': now});
      };
      final before = gets();
      await tester.pump(const Duration(seconds: 8)); // a refresh starts
      photo['url'] = 'http://api.test/new.jpg';
      final list = tester.widget<RefreshIndicator>(find.byType(RefreshIndicator));
      await list.onRefresh();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(gets(), before + 2);
      final picture = tester.widget<CameraTestPicture>(find.byType(CameraTestPicture));
      expect(picture.photo.url, 'http://api.test/new.jpg');
    });

    testWidgets('stays under the server limit of 10 requests a minute', (tester) async {
      photo = printedDrawer();
      await openTest(tester);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(gets(), lessThanOrEqualTo(9));
    });

    testWidgets('known server errors are in Arabic', (tester) async {
      photo = printedDrawer();
      await openTest(tester, language: 'ar');
      server = (_) async => reply(
          {'detail': 'Too many attempts (10 per 1 minute). Try again in a minute.', 'code': 'RATE_LIMITED'},
          429);
      await tester.pump(const Duration(seconds: 8));
      await tester.pumpAndSettle();
      expect(find.textContaining('محاولات كثيرة'), findsOneWidget);
      final english = [
        for (final e in find.byType(RichText).evaluate())
          (e.widget as RichText).text.toPlainText().replaceAll(RegExp('BOOT|Panadol|opencv-baseline-1'), ''),
      ].where((t) => RegExp('[A-Za-z]{3,}').hasMatch(t));
      expect(english, isEmpty);
    });
  });
}
