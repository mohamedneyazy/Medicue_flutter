import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediguard/api/api_client.dart';
import 'package:mediguard/api/medicue_api.dart';
import 'package:mediguard/api/token_store.dart';
import 'package:mediguard/pages/devices_page.dart';
import 'package:mediguard/services/app_prefs.dart';
import 'package:mediguard/services/app_session.dart';

import 'layout_smoke_test.dart' as smoke;

/// The bottle has no screen: the code comes with it.
void main() {
  for (final (language, text) in [
    ('en', 'the 6-digit code you got with the bottle'),
    ('ar', 'الذي حصلت عليه مع الزجاجة'),
  ]) {
    testWidgets('pairing says where the code is, $language', (tester) async {
      session = AppSession(MediCueApi(ApiClient(
        baseUrl: 'http://api.test/api/v1',
        tokenStore: MemoryTokenStore(),
        httpClient: MockClient((r) async =>
            r.url.path.endsWith('/devices') ? http.Response('[]', 200) : await smoke.backend(r)),
      )));
      await appPrefs.setLanguage(language);
      addTearDown(() => appPrefs.setLanguage('en'));
      await tester.pumpWidget(const MaterialApp(home: DevicesPage()));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsOneWidget); // no bottle paired yet
      await tester.tap(find.byIcon(Icons.add_link));
      await tester.pumpAndSettle();
      expect(find.textContaining(text), findsNWidgets(2));
    });
  }
}
