// Task 8, same behaviour on every side: guard to sign-in, typed product
// screen with a result, two tabs, signing out returns to sign-in.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_comparison/scorecard/getx/t8_routing.dart' as getx;
import 'package:lucia_comparison/scorecard/go_router/t8_routing.dart' as go;
import 'package:lucia_comparison/scorecard/lucia/t8_routing.dart' as lucia;

Future<void> scenario(WidgetTester tester, Widget app) async {
  await tester.pumpWidget(app);
  await tester.pumpAndSettle();
  expect(find.text('Sign in'), findsOneWidget, reason: 'guarded');

  await tester.tap(find.text('Sign in'));
  await tester.pumpAndSettle();
  expect(find.text('Bought: null'), findsOneWidget);

  await tester.tap(find.text('Open 7'));
  await tester.pumpAndSettle();
  expect(find.text('Product 7'), findsOneWidget);

  await tester.tap(find.text('Buy'));
  await tester.pumpAndSettle();
  expect(find.text('Bought: true'), findsOneWidget);

  await tester.tap(find.text('Account'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sign out'));
  await tester.pumpAndSettle();
  expect(find.text('Sign in'), findsOneWidget);
  expect(find.text('Bought: true'), findsNothing);
}

void main() {
  testWidgets('Lucia t8 routing', (tester) => scenario(tester, lucia.t8App()));
  testWidgets('go_router t8 routing', (tester) => scenario(tester, go.t8App()));
  testWidgets('GetX t8 routing', (tester) async {
    addTearDown(Get.reset);
    await scenario(tester, getx.t8App());
  });
}
