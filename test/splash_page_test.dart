import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mediguard/pages/splash_page.dart';

void main() {
  testWidgets('Get Started cannot be tapped while the session is restored', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashPage(showActions: false)));
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('Get Started').hitTestable(), findsNothing);
  });

  testWidgets('Get Started appears once the user is known to be signed out', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SplashPage(showActions: false)));
    await tester.pump(const Duration(milliseconds: 300));
    final logoTop = tester.getTopLeft(find.byType(Spacer).first);

    // Same place in the tree, so the animation carries on and nothing moves.
    await tester.pumpWidget(const MaterialApp(home: SplashPage()));
    await tester.pump(const Duration(seconds: 3));

    expect(find.text('Get Started').hitTestable(), findsOneWidget);
    expect(tester.getTopLeft(find.byType(Spacer).first), logoTop);
  });
}
