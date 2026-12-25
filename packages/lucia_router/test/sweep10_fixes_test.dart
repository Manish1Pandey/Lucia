// lucia_router: regressions from the tenth bug sweep — closeOverlays closes
// every dialog and sheet screen even when one asks an async leave check.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

const white = Color(0xFFFFFFFF);

Widget page(String t) => ColoredBox(
  color: white,
  child: Center(child: Text(t)),
);

Future<void> start(WidgetTester tester, Nav nav) async {
  await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('closeOverlays closes a dialog screen whose async leave check '
      'says yes when one below closes at once', (tester) async {
    final gate = Completer<bool>();
    final home = Screen('/', () => page('home'));
    final b = Screen('/b', () => page('dialog b'), kind: ScreenKind.dialog);
    final a = Screen(
      '/a',
      () => page('dialog a'),
      kind: ScreenKind.dialog,
      leave: (_) => gate.future,
    );
    final nav = Nav(screens: [home, a, b]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(b));
    await tester.pumpAndSettle();
    unawaited(nav.push(a));
    await tester.pumpAndSettle();
    expect(nav.location, '/a');

    nav.closeOverlays();
    await tester.pumpAndSettle();
    gate.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('dialog a'), findsNothing);
    expect(find.text('dialog b'), findsNothing);
    expect(nav.location, '/');
  });

  testWidgets('closeOverlays closes two dialog screens that both ask async '
      'leave checks', (tester) async {
    final gateA = Completer<bool>();
    final gateB = Completer<bool>();
    final home = Screen('/', () => page('home'));
    final b = Screen(
      '/b',
      () => page('dialog b'),
      kind: ScreenKind.dialog,
      leave: (_) => gateB.future,
    );
    final a = Screen(
      '/a',
      () => page('dialog a'),
      kind: ScreenKind.dialog,
      leave: (_) => gateA.future,
    );
    final nav = Nav(screens: [home, a, b]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(b));
    await tester.pumpAndSettle();
    unawaited(nav.push(a));
    await tester.pumpAndSettle();

    nav.closeOverlays();
    await tester.pumpAndSettle();
    gateA.complete(true);
    await tester.pumpAndSettle();
    gateB.complete(true);
    await tester.pumpAndSettle();
    expect(find.text('dialog a'), findsNothing);
    expect(find.text('dialog b'), findsNothing);
    expect(nav.location, '/');
  });

  testWidgets('closeOverlays keeps the dialog screens open when a leave '
      'check says no', (tester) async {
    final gate = Completer<bool>();
    final home = Screen('/', () => page('home'));
    final b = Screen('/b', () => page('dialog b'), kind: ScreenKind.dialog);
    final a = Screen(
      '/a',
      () => page('dialog a'),
      kind: ScreenKind.dialog,
      leave: (_) => gate.future,
    );
    final nav = Nav(screens: [home, a, b]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(b));
    await tester.pumpAndSettle();
    unawaited(nav.push(a));
    await tester.pumpAndSettle();

    nav.closeOverlays();
    await tester.pumpAndSettle();
    gate.complete(false);
    await tester.pumpAndSettle();
    expect(find.text('dialog a'), findsOneWidget);
    expect(nav.location, '/a');
    // All or nothing: dialog b has no leave check, yet it stays too.
    expect(find.text('dialog b'), findsOneWidget);
    expect(nav.stack, ['/', '/b', '/a']);
  });
}
