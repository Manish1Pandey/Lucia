// lucia_router: regressions from the eleventh bug sweep — a recheck held
// back by a slow guard runs once a refused navigation replaces it, and a
// backTo always replaces a go still waiting for its async guard.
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
  for (final refusedBy in ['stay', 'leave']) {
    testWidgets('a recheck held back by a slow guard runs when a navigation '
        'refused by $refusedBy replaces it', (tester) async {
      final signedIn = true.cell;
      final gate = Completer<Destination?>();
      final home = Screen('/', () => page('home'));
      final login = Screen('/login', () => page('login'));
      final slow = Screen(
        '/slow',
        () => page('slow'),
        guard: (_) => gate.future,
      );
      final stayer = Screen(
        '/stayer',
        () => page('stayer'),
        guard: (_) => Nav.stay,
      );
      final other = Screen('/other', () => page('other'));
      final account = Screen(
        '/account',
        () => page('account'),
        guard: (_) => signedIn.value ? null : login,
        leave: refusedBy == 'leave' ? (to) => to?.path != '/other' : null,
      );
      final nav = Nav(screens: [home, login, slow, stayer, other, account]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.go(account);
      await tester.pumpAndSettle();
      expect(nav.location, '/account');
      nav.go(slow);
      await tester.pump();
      signedIn.value = false;
      await tester.pump();
      expect(nav.location, '/account');
      nav.go(refusedBy == 'stay' ? stayer : other);
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
      gate.complete(null);
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });
  }

  for (final withLeave in [true, false]) {
    testWidgets('a backTo replaces a go waiting for its async guard '
        '(leave check: $withLeave)', (tester) async {
      final gate = Completer<Destination?>();
      final home = Screen('/', () => page('home'));
      final a = Screen(
        '/a',
        () => page('a'),
        leave: withLeave ? (_) => true : null,
      );
      final slow = Screen(
        '/slow',
        () => page('slow'),
        guard: (_) => gate.future,
      );
      final nav = Nav(screens: [home, a, slow]);
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      expect(nav.location, '/a');
      nav.go(slow);
      await tester.pump();
      nav.backTo(home);
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      gate.complete(null);
      await tester.pumpAndSettle();
      expect(nav.location, '/');
    });
  }
}
