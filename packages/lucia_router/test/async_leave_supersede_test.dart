// lucia_router: a backTo, remove or tab reset waiting on an async leave
// check still replaces an older push or go waiting for its async guard,
// even when that guard answers first; a leave check saying no lets the
// older navigation land.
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
  for (final op in ['backTo', 'remove']) {
    for (final answer in [true, false]) {
      testWidgets('a $op waiting on an async leave check (answer: $answer) '
          'and an older push whose async guard answers first',
          (tester) async {
        final leaveGate = Completer<bool>();
        final guardGate = Completer<Destination?>();
        final home = Screen('/', () => page('home'));
        final edit = Screen(
          '/edit',
          () => page('edit'),
          leave: (_) => leaveGate.future,
        );
        final orders = Screen(
          '/orders',
          () => page('orders'),
          guard: (_) => guardGate.future,
        );
        final nav = Nav(screens: [home, edit, orders]);
        addTearDown(nav.dispose);
        await start(tester, nav);
        unawaited(nav.push(edit));
        await tester.pumpAndSettle();
        expect(nav.location, '/edit');
        unawaited(nav.push(orders));
        await tester.pump();
        if (op == 'backTo') {
          expect(nav.backTo(home), isTrue);
        } else {
          expect(nav.remove(edit), isTrue);
        }
        await tester.pump();
        guardGate.complete(null);
        await tester.pumpAndSettle();
        // Nothing lands while the newer change waits for its leave check.
        expect(nav.location, '/edit');
        leaveGate.complete(answer);
        await tester.pumpAndSettle();
        if (answer) {
          expect(nav.location, '/');
          unawaited(nav.back());
          await tester.pumpAndSettle();
          expect(nav.location, '/');
        } else {
          expect(nav.location, '/orders');
          unawaited(nav.back());
          await tester.pumpAndSettle();
          expect(nav.location, '/edit');
        }
      });
    }
  }

  for (final answer in [true, false]) {
    testWidgets('a tab reset waiting on an async leave check (answer: '
        '$answer) and an older push whose async guard answers first',
        (tester) async {
      final leaveGate = Completer<bool>();
      final guardGate = Completer<Destination?>();
      late TabsView view;
      final feed = Screen(
        '/feed',
        () => page('feed'),
        children: [
          Screen('post', () => page('post'), leave: (_) => leaveGate.future),
          Screen('more', () => page('more'), guard: (_) => guardGate.future),
        ],
      );
      final post = feed.children[0] as Screen;
      final more = feed.children[1] as Screen;
      final me = Screen('/me', () => page('me'));
      final nav = Nav(
        initial: '/feed',
        screens: [
          Tabs(
            tabs: [feed, me],
            builder: (c, tabs) {
              view = tabs;
              return tabs.view;
            },
          ),
        ],
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      unawaited(nav.push(post));
      await tester.pumpAndSettle();
      expect(nav.location, '/feed/post');
      unawaited(nav.push(more));
      await tester.pump();
      view.select(0);
      await tester.pump();
      guardGate.complete(null);
      await tester.pumpAndSettle();
      expect(nav.location, '/feed/post');
      leaveGate.complete(answer);
      await tester.pumpAndSettle();
      expect(nav.location, answer ? '/feed' : '/feed/more');
    });
  }

  testWidgets('a recheck whose async guard answers while a backTo waits on '
      'its leave check lands only after a no', (tester) async {
    final leaveGate = Completer<bool>();
    final guardGate = Completer<Destination?>();
    final signedIn = true.cell;
    var slow = false;
    final home = Screen('/', () => page('home'));
    final login = Screen('/login', () => page('login'));
    final edit = Screen(
      '/edit',
      () => page('edit'),
      guard: (_) {
        final ok = signedIn.value;
        if (slow) return guardGate.future;
        return ok ? null : login;
      },
      leave: (_) => leaveGate.future,
    );
    final nav = Nav(screens: [home, login, edit]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    slow = true;
    signedIn.value = false; // a recheck starts, waiting for its guard
    await tester.pump();
    expect(nav.backTo(home), isTrue);
    await tester.pump();
    guardGate.complete(login);
    await tester.pumpAndSettle();
    expect(nav.location, '/edit');
    leaveGate.complete(false);
    await tester.pumpAndSettle();
    expect(nav.location, '/login');
  });
  testWidgets('a push held behind a leave check completes as soon as a '
      'newer navigation replaces it', (tester) async {
    final leaveGate = Completer<bool>();
    final guardGate = Completer<Destination?>();
    final home = Screen('/', () => page('home'));
    final edit = Screen(
      '/edit',
      () => page('edit'),
      leave: (_) => leaveGate.future,
    );
    final orders = Screen(
      '/orders',
      () => page('orders'),
      guard: (_) => guardGate.future,
    );
    final other = Screen('/other', () => page('other'));
    final nav = Nav(screens: [home, edit, orders, other]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    var done = false;
    unawaited(nav.push(orders).then((_) => done = true));
    await tester.pump();
    expect(nav.backTo(home), isTrue);
    await tester.pump();
    guardGate.complete(null);
    await tester.pumpAndSettle();
    expect(done, isFalse); // held: the leave check has not answered
    unawaited(nav.push(other));
    await tester.pumpAndSettle();
    expect(nav.location, '/other');
    expect(done, isTrue);
    // The backTo was replaced by that push too.
    leaveGate.complete(true);
    await tester.pumpAndSettle();
    expect(nav.location, '/other');
  });
}
