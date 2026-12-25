// lucia_router: regressions from the sixth bug sweep — an async recheck
// applied after the user left the location it checked, and a recovered
// error page that showed a nested screen without its parents.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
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
  group('an async recheck of a location the user left is dropped', () {
    testWidgets('back to an unguarded screen keeps it', (tester) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) {
          final ok = signedIn.value;
          return Future<void>.delayed(
            const Duration(milliseconds: 100),
          ).then((_) => ok ? null : login);
        },
      );
      final nav = Nav(screens: [login, home, orders]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(orders));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/orders']);
      signedIn.value = false;
      await tester.pump();
      await nav.back();
      await tester.pump();
      expect(nav.stack, ['/']);
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(nav.stack, ['/']);
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('a detour popped meanwhile does not end later', (tester) async {
      final signedIn = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) {
          final ok = signedIn.value;
          return Future<void>.delayed(
            const Duration(milliseconds: 100),
          ).then((_) => ok ? null : to.detour(login));
        },
      );
      final nav = Nav(screens: [login, home, orders]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(orders));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(nav.location, startsWith('/login'));
      signedIn.value = true;
      await tester.pump();
      await nav.back();
      await tester.pump();
      expect(nav.location, '/');
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('the screen revealed is still checked', (tester) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) => signedIn.value ? null : login,
      );
      final slow = Screen(
        '/slow',
        () => page('slow'),
        guard: (to) {
          signedIn.value;
          return Future<void>.delayed(
            const Duration(milliseconds: 100),
          ).then((_) => null);
        },
      );
      final nav = Nav(screens: [login, home, orders, slow]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(orders));
      await tester.pumpAndSettle();
      unawaited(nav.push(slow));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(nav.location, '/slow');
      signedIn.value = false;
      await tester.pump();
      await nav.back();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      // /orders, revealed by the pop, is no longer allowed.
      expect(nav.location, '/login');
    });
  });

  testWidgets('a recovered error page that was the only page shows parents', (
    tester,
  ) async {
    final broken = true.cell;
    final home = Screen('/', () => page('home'));
    final item = Screen(
      '7',
      () => page('item'),
      guard: (to) {
        if (broken.value) throw StateError('boom');
        return null;
      },
    );
    final orders = Screen('/orders', () => page('orders'), children: [item]);
    final nav = Nav(screens: [home, orders], notFound: (u) => page('NF'));
    addTearDown(nav.dispose);
    await start(tester, nav);
    nav.go(item);
    await tester.pumpAndSettle();
    expect(nav.stack, ['/orders/7']);
    broken.value = false;
    await tester.pumpAndSettle();
    expect(find.text('item'), findsOneWidget);
    expect(nav.stack, ['/orders', '/orders/7']);
    expect(nav.canBack, isTrue);
  });
}
