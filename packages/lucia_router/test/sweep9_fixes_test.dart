// lucia_router: regressions from the ninth bug sweep — a superseded
// navigation still waiting for a slow guard no longer holds back rechecks
// and refresh(), and a backTo a leave check refuses cancels nothing.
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
  testWidgets('a superseded navigation waiting for a slow guard does not '
      'hold back the recheck of the screen shown', (tester) async {
    final signedIn = true.cell;
    var allowed = true;
    final gate = Completer<Destination?>();
    final home = Screen('/', () => page('home'));
    final login = Screen('/login', () => page('login'));
    final slow = Screen('/slow', () => page('slow'), guard: (_) => gate.future);
    final account = Screen(
      '/account',
      () => page('account'),
      guard: (_) => signedIn.value && allowed ? null : login,
    );
    final nav = Nav(screens: [home, login, slow, account]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    nav.go(slow);
    await tester.pump();
    nav.go(account);
    await tester.pumpAndSettle();
    expect(nav.location, '/account');
    signedIn.value = false;
    await tester.pumpAndSettle();
    expect(nav.location, '/login');
    // refresh() is not held back either.
    signedIn.value = true;
    nav.go(account);
    await tester.pumpAndSettle();
    expect(nav.location, '/account');
    allowed = false;
    nav.refresh();
    await tester.pumpAndSettle();
    expect(nav.location, '/login');
    gate.complete(null);
    await tester.pumpAndSettle();
    expect(nav.location, '/login');
  });

  testWidgets('a backTo a leave check refuses does not cancel a recheck '
      'waiting for an async guard', (tester) async {
    final signedIn = true.cell;
    final home = Screen('/', () => page('home'));
    final login = Screen('/login', () => page('login'));
    final edit = Screen(
      '/edit',
      () => page('edit'),
      leave: (_) => false,
      guard: (_) async {
        final ok = signedIn.value;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return ok ? null : login;
      },
    );
    final nav = Nav(screens: [home, login, edit]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    expect(nav.location, '/edit');
    signedIn.value = false;
    await tester.pump();
    nav.backTo(home);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(nav.location, '/login');
  });

  testWidgets('a backTo a leave check refuses does not cancel a go waiting '
      'for an async guard', (tester) async {
    final home = Screen('/', () => page('home'));
    final slow = Screen(
      '/slow',
      () => page('slow'),
      guard: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return null;
      },
    );
    final edit = Screen(
      '/edit',
      () => page('edit'),
      leave: (to) => to?.path == '/slow',
    );
    final nav = Nav(screens: [home, slow, edit]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    nav.go(slow);
    await tester.pump();
    nav.backTo(home);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(nav.location, '/slow');
  });

  testWidgets('a backTo a leave check allows still cancels a go waiting for '
      'its guard', (tester) async {
    final home = Screen('/', () => page('home'));
    final slow = Screen(
      '/slow',
      () => page('slow'),
      guard: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return null;
      },
    );
    final edit = Screen('/edit', () => page('edit'), leave: (_) => true);
    final nav = Nav(screens: [home, slow, edit]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    nav.go(slow);
    await tester.pump();
    expect(nav.backTo(home), isTrue);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(nav.stack, ['/']);
  });

  testWidgets('a backTo an async leave check refuses does not cancel a go '
      'waiting for its guard', (tester) async {
    final home = Screen('/', () => page('home'));
    final slow = Screen(
      '/slow',
      () => page('slow'),
      guard: (_) async {
        await Future<void>.delayed(const Duration(milliseconds: 100));
        return null;
      },
    );
    final edit = Screen(
      '/edit',
      () => page('edit'),
      leave: (to) async {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        return to?.path == '/slow';
      },
    );
    final nav = Nav(screens: [home, slow, edit]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    nav.go(slow);
    await tester.pump();
    nav.backTo(home);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(nav.location, '/slow');
  });

  testWidgets('of two backTo waiting for async leave checks, the newer one '
      'is applied', (tester) async {
    final home = Screen('/', () => page('home'));
    final mid = Screen('/mid', () => page('mid'));
    final edit = Screen(
      '/edit',
      () => page('edit'),
      // The older backTo (to home) is answered first.
      leave: (to) async {
        await Future<void>.delayed(
          Duration(milliseconds: to?.path == '/' ? 50 : 100),
        );
        return true;
      },
    );
    final nav = Nav(screens: [home, mid, edit]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(mid));
    await tester.pumpAndSettle();
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    nav.backTo(home);
    nav.backTo(mid);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/mid']);
  });
}
