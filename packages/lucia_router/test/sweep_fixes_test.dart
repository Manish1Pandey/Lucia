// lucia_router: regressions from the bug sweep — dot and empty path
// parameters (written escaped), ending a detour, guards of a screen revealed
// by back, refresh on a pushed not-found page, a leave check answering after
// dispose, the location reported while a browser navigation waits for its
// guard, and a tab switch waiting for its guard.
import 'dart:async';

import 'package:flutter/services.dart';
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
  testWidgets('a path parameter of "..", "." or "" is written escaped and '
      'opens its own screen, never another one', (tester) async {
    final home = Screen('/', () => page('home'));
    final tags = Screen('/tags', () => page('all tags'));
    final tag = Screen1<String>('/tags/:name', (n) => page('tag [$n]'));
    final files = Screen1<String>('/files/*path', (p) => page('file [$p]'));
    final nav = Nav(screens: [home, tags, tag, files]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    for (final (d, url, text) in [
      (tag('..'), '/tags/%252E%252E', 'tag [..]'),
      (tag('.'), '/tags/%252E', 'tag [.]'),
      (tag(''), '/tags/%25', 'tag []'),
      (files('a/../b'), '/files/a/%252E%252E/b', 'file [a/../b]'),
      (files('./b'), '/files/%252E/b', 'file [./b]'),
      (files('dir/'), '/files/dir/%25', 'file [dir/]'),
      (files(''), '/files/%25', 'file []'),
    ]) {
      nav.go(d);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$d');
      expect(nav.location, url, reason: '$d');
      expect(find.text(text), findsOneWidget, reason: '$d');
      nav.go(home);
      await tester.pumpAndSettle();
    }
    // Dots inside a segment are fine.
    nav.go(tag('a..b'));
    await tester.pumpAndSettle();
    expect(find.text('tag [a..b]'), findsOneWidget);
    nav.go(files('dir/.hidden/x.txt'));
    await tester.pumpAndSettle();
    expect(nav.location, '/files/dir/.hidden/x.txt');
    expect(find.text('file [dir/.hidden/x.txt]'), findsOneWidget);
  });

  group('autoEndDetour', () {
    testWidgets('a store change keeps the detour when the interrupted '
        'location is unknown', (tester) async {
      final tick = 0.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final nav = Nav(
        screens: [login, home],
        guard: (to) {
          tick.value;
          return null;
        },
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/login?from=/removed-page');
      await tester.pumpAndSettle();
      tick.value = 1;
      await tester.pumpAndSettle();
      expect(nav.location, '/login?from=/removed-page');
      expect(find.text('login'), findsOneWidget);
    });

    testWidgets('a store change ends the detour when the interrupted '
        'location redirects elsewhere', (tester) async {
      final signedIn = false.cell;
      final tick = 0.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final admin = Screen(
        '/admin',
        () => page('admin'),
        guard: (to) => signedIn.value ? null : Destination.url('/'),
      );
      final nav = Nav(
        screens: [login, home, admin],
        guard: (to) {
          tick.value;
          return null;
        },
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/login?from=/admin');
      await tester.pumpAndSettle();
      // The guards send /admin to home, not back to the detour: the detour
      // ends there, without revealing admin.
      tick.value = 1;
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(find.text('home'), findsOneWidget);
      expect(find.text('admin'), findsNothing);
    });
  });

  testWidgets('back to a screen whose guard no longer allows it runs the '
      'guard', (tester) async {
    final signedIn = true.cell;
    final login = Screen('/login', () => page('login'));
    final help = Screen('/help', () => page('help'));
    final admin = Screen(
      '/admin',
      () => page('admin'),
      guard: (to) => signedIn.value ? null : login,
    );
    final nav = Nav(screens: [login, help, admin], initial: '/admin');
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(help));
    await tester.pumpAndSettle();
    signedIn.value = false;
    await tester.pumpAndSettle();
    expect(nav.stack, ['/admin', '/help']);
    await nav.back();
    await tester.pumpAndSettle();
    expect(find.text('admin'), findsNothing);
    expect(nav.location, '/login');
  });

  testWidgets('backTo a screen whose guard no longer allows it runs the '
      'guard', (tester) async {
    final signedIn = true.cell;
    final login = Screen('/login', () => page('login'));
    final help = Screen('/help', () => page('help'));
    final more = Screen('/more', () => page('more'));
    final admin = Screen(
      '/admin',
      () => page('admin'),
      guard: (to) => signedIn.value ? null : login,
    );
    final nav = Nav(screens: [login, help, more, admin], initial: '/admin');
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(help));
    await tester.pumpAndSettle();
    unawaited(nav.push(more));
    await tester.pumpAndSettle();
    signedIn.value = false;
    await tester.pumpAndSettle();
    expect(nav.stack, ['/admin', '/help', '/more']);
    expect(nav.backTo(admin), isTrue);
    await tester.pumpAndSettle();
    expect(find.text('admin'), findsNothing);
    expect(nav.location, '/login');
  });

  testWidgets('refresh on a pushed not-found page keeps the stack', (
    tester,
  ) async {
    final tick = 0.cell;
    final home = Screen('/', () => page('home'));
    final other = Screen('/other', () => page('other'));
    final nav = Nav(
      screens: [home, other],
      guard: (to) {
        tick.value;
        return null;
      },
    );
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(other));
    await tester.pumpAndSettle();
    unawaited(nav.push(Destination.url('/missing')));
    await tester.pumpAndSettle();
    nav.refresh();
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/other', '/missing']);
    expect(nav.canBack, isTrue);
    tick.value = 1;
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/other', '/missing']);
  });

  testWidgets('an async leave check answering after dispose does nothing', (
    tester,
  ) async {
    final answer = Completer<bool>();
    final a = Screen('/', () => page('a'));
    final form = Screen(
      '/form',
      () => page('form'),
      leave: (to) => answer.future,
    );
    final nav = Nav(screens: [a, form], initial: '/form');
    await start(tester, nav);
    nav.go(a);
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    nav.dispose();
    answer.complete(true);
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('a browser navigation behind an async guard never reports the '
      'old location meanwhile', (tester) async {
    final gate = Completer<Destination?>();
    final home = Screen('/', () => const Text('home'));
    final orders = Screen(
      '/orders',
      () => const Text('orders'),
      guard: (_) => gate.future,
    );
    final nav = Nav(screens: [home, orders]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    final seen = <String>[];
    void sample() {
      final now = nav.routeInformationProvider.value.uri.toString();
      if (seen.isEmpty || seen.last != now) seen.add(now);
    }

    sample();
    await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
      'flutter/navigation',
      const JSONMethodCodec().encodeMethodCall(
        const MethodCall('pushRouteInformation', {
          'location': '/orders',
          'state': null,
        }),
      ),
      (_) {},
    );
    sample();
    await tester.pump();
    sample();
    await tester.pump();
    sample();
    gate.complete(null);
    await tester.pumpAndSettle();
    sample();
    expect(seen, ['/', '/orders']);
    expect(find.text('orders'), findsOneWidget);
  });

  testWidgets('refresh while a tab switch waits for its guard does not '
      'cancel it', (tester) async {
    final gate = Completer<Destination?>();
    late TabsView view;
    final a = Screen('/a', () => const Text('A'));
    final b = Screen('/b', () => const Text('B'), guard: (_) => gate.future);
    final nav = Nav(
      initial: '/a',
      screens: [
        Tabs(
          tabs: [a, b],
          builder: (c, tabs) {
            view = tabs;
            return tabs.view;
          },
        ),
      ],
    );
    addTearDown(nav.dispose);
    await start(tester, nav);
    view.select(1);
    await tester.pump();
    nav.refresh();
    gate.complete(null);
    await tester.pumpAndSettle();
    expect(nav.location, '/b');
    expect(view.index, 1);
  });

  testWidgets('refresh while backTo waits for an async leave check does not '
      'cancel it', (tester) async {
    final answer = Completer<bool>();
    final home = Screen('/', () => page('home'));
    final list = Screen('/list', () => page('list'));
    final form = Screen(
      '/form',
      () => page('form'),
      leave: (to) => answer.future,
    );
    final nav = Nav(screens: [home, list, form]);
    addTearDown(nav.dispose);
    await start(tester, nav);
    unawaited(nav.push(list));
    await tester.pumpAndSettle();
    unawaited(nav.push(form));
    await tester.pumpAndSettle();
    expect(nav.backTo(home), isTrue);
    await tester.pump();
    nav.refresh();
    answer.complete(true);
    await tester.pumpAndSettle();
    expect(nav.stack, ['/']);
    expect(find.text('home'), findsOneWidget);
  });
}
