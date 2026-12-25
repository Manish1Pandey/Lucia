// lucia_router: regressions from the fourth bug sweep — guard reads lost
// once an async guard answered, and a refused navigation that stopped the
// router from guarding the screen still shown (FR-58).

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

Widget tabBar(BuildContext context, TabsView tabs) => Column(
  children: [
    Expanded(child: tabs.view),
    for (var i = 0; i < tabs.length; i++)
      GestureDetector(onTap: () => tabs.select(i), child: Text('tab $i')),
  ],
);

void main() {
  group('reads before an await stay followed', () {
    for (final async in [false, true]) {
      testWidgets('app guard + ${async ? 'async' : 'sync'} screen guard: '
          'signing out redirects', (tester) async {
        final signedIn = true.cell;
        final login = Screen('/login', () => page('login'));
        final home = Screen('/', () => page('home'));
        final orders = Screen(
          '/orders',
          () => page('orders'),
          guard: (to) => async
              ? Future<void>.delayed(Duration.zero).then((_) => null)
              : null,
        );
        final nav = Nav(
          screens: [login, home, orders],
          guard: (to) {
            if (to.screen == login) return null;
            return signedIn.value ? null : login;
          },
        );
        addTearDown(nav.dispose);
        await start(tester, nav);
        nav.go(orders);
        await tester.pumpAndSettle();
        expect(nav.location, '/orders');
        signedIn.value = false;
        await tester.pumpAndSettle();
        expect(nav.location, '/login');
      });
    }

    testWidgets('reads after the await are followed too', (tester) async {
      final signedIn = true.cell;
      final paid = true.cell;
      final login = Screen('/login', () => page('login'));
      final pay = Screen('/pay', () => page('pay'));
      final home = Screen('/', () => page('home'));
      final orders = Screen(
        '/orders',
        () => page('orders'),
        guard: (to) => Future<void>.delayed(Duration.zero).then((_) => null),
      );
      // A redirect chain whose second guard runs after the first await.
      final gate = Screen(
        '/gate',
        () => page('gate'),
        guard: (to) => Future<void>.delayed(Duration.zero).then((_) => orders),
      );
      final nav2 = Nav(
        screens: [login, pay, home, orders, gate],
        guard: (to) {
          if (to.screen == login || to.screen == pay) return null;
          if (to.screen == orders && !paid.value) return pay;
          return signedIn.value ? null : login;
        },
      );
      addTearDown(nav2.dispose);
      await start(tester, nav2);
      nav2.go(gate);
      await tester.pumpAndSettle();
      expect(nav2.location, '/orders');
      paid.value = false;
      await tester.pumpAndSettle();
      expect(nav2.location, '/pay');
    });
  });

  group('a navigation that does not change the screen keeps guarding it', () {
    testWidgets('refused with Nav.stay', (tester) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen(
        '/',
        () => page('home'),
        guard: (to) => signedIn.value ? null : Destination.url('/login'),
      );
      final beta = Screen('/beta', () => page('beta'), guard: (to) => Nav.stay);
      final nav = Nav(screens: [login, home, beta]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(beta);
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      signedIn.value = false;
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });

    testWidgets('refused with Nav.stay after an await', (tester) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen(
        '/',
        () => page('home'),
        guard: (to) => signedIn.value ? null : Destination.url('/login'),
      );
      final beta = Screen(
        '/beta',
        () => page('beta'),
        guard: (to) =>
            Future<void>.delayed(Duration.zero).then((_) => Nav.stay),
      );
      final nav = Nav(screens: [login, home, beta]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(beta);
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      signedIn.value = false;
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });

    testWidgets('stopped by a leave check', (tester) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final edit = Screen(
        '/edit',
        () => page('edit'),
        guard: (to) => signedIn.value ? null : Destination.url('/login'),
        leave: (to) => to?.path == '/login',
      );
      final other = Screen('/other', () => page('other'));
      final nav = Nav(screens: [login, home, edit, other]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(edit);
      await tester.pumpAndSettle();
      nav.go(other); // edit says no
      await tester.pumpAndSettle();
      expect(nav.location, '/edit');
      signedIn.value = false;
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });

    testWidgets('a tab switch refused with Nav.stay', (tester) async {
      final signedIn = true.cell;
      final login = Screen('/login', () => page('login'));
      final feed = Screen(
        '/feed',
        () => page('feed'),
        guard: (to) => signedIn.value ? null : Destination.url('/login'),
      );
      final me = Screen('/me', () => page('me'), guard: (to) => Nav.stay);
      final nav = Nav(
        screens: [
          login,
          Tabs(tabs: [feed, me], builder: tabBar),
        ],
        initial: '/feed',
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      expect(nav.location, '/feed');
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/feed');
      signedIn.value = false;
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });
  });
}
