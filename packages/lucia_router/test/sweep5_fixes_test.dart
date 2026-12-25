// lucia_router: regressions from the fifth bug sweep — guards that run
// after an async guard were not followed, and an error page that stayed
// once its guard recovered (FR-58).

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
  group('guards after an async guard are followed', () {
    testWidgets('async app guard + sync screen guard: signing out redirects', (
      tester,
    ) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) => signedIn.value ? null : login,
      );
      final nav = Nav(
        screens: [login, home, orders],
        guard: (to) => Future<void>.delayed(Duration.zero).then((_) => null),
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(orders);
      await tester.pumpAndSettle();
      expect(nav.location, '/orders');
      signedIn.value = false;
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
      expect(find.text('login'), findsOneWidget);
    });

    testWidgets('still followed after a recheck that ran the async guard', (
      tester,
    ) async {
      final signedIn = true.cell;
      final tick = 0.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) => signedIn.value ? null : login,
      );
      final nav = Nav(
        screens: [login, home, orders],
        guard: (to) {
          tick.value;
          return Future<void>.delayed(Duration.zero).then((_) => null);
        },
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(orders);
      await tester.pumpAndSettle();
      tick.value++;
      await tester.pumpAndSettle();
      expect(nav.location, '/orders');
      signedIn.value = false;
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });
  });

  group('error page goes away when the guard recovers', () {
    Screen ordersOf(Cell<bool> broken) => Screen(
      '/orders',
      () => page('orders'),
      guard: (to) {
        if (broken.value) throw StateError('boom');
        return null;
      },
    );

    testWidgets('on the store change', (tester) async {
      final broken = true.cell;
      final home = Screen('/', () => page('home'));
      final orders = ordersOf(broken);
      final nav = Nav(screens: [home, orders], notFound: (uri) => page('NF'));
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(orders);
      await tester.pumpAndSettle();
      expect(nav.location, '/orders');
      expect(find.text('NF'), findsOneWidget);
      broken.value = false;
      await tester.pumpAndSettle();
      expect(find.text('orders'), findsOneWidget);
      expect(find.text('NF'), findsNothing);
      expect(nav.location, '/orders');
    });

    testWidgets('on refresh(), keeping the stack below', (tester) async {
      final broken = true.cell;
      final home = Screen('/', () => page('home'));
      final orders = ordersOf(broken);
      final nav = Nav(screens: [home, orders], notFound: (uri) => page('NF'));
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(orders));
      await tester.pumpAndSettle();
      expect(find.text('NF'), findsOneWidget);
      broken.value = false;
      nav.refresh();
      await tester.pumpAndSettle();
      expect(find.text('orders'), findsOneWidget);
      expect(nav.canBack, isTrue);
      await nav.back();
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('inside a shell: the screen joins the shell below', (
      tester,
    ) async {
      final broken = true.cell;
      final key = GlobalKey<NavigatorState>();
      final home = Screen('/', () => page('home'));
      final orders = ordersOf(broken);
      final nav = Nav(
        screens: [
          Shell(
            navigatorKey: key,
            builder: (context, child) => Column(
              children: [
                const Text('frame'),
                Expanded(child: child),
              ],
            ),
            children: [home, orders],
          ),
        ],
        notFound: (uri) => page('NF'),
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(orders));
      await tester.pumpAndSettle();
      expect(find.text('NF'), findsOneWidget);
      broken.value = false;
      await tester.pumpAndSettle();
      expect(find.text('orders'), findsOneWidget);
      // One frame, with home below orders in it (no second shell opened).
      expect(find.text('frame', skipOffstage: false), findsOneWidget);
      expect(key.currentState!.canPop(), isTrue);
    });

    testWidgets('still broken: the error page stays', (tester) async {
      final broken = true.cell;
      final other = 0.cell;
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) {
          other.value;
          if (broken.value) throw StateError('boom');
          return null;
        },
      );
      final nav = Nav(screens: [home, orders], notFound: (uri) => page('NF'));
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(orders);
      await tester.pumpAndSettle();
      other.value++;
      await tester.pumpAndSettle();
      expect(find.text('NF'), findsOneWidget);
      expect(find.text('orders'), findsNothing);
    });
  });
}
