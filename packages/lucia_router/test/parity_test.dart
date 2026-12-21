// lucia_router: the go_router and GetX features listed in ROUTER_PARITY.md.
import 'dart:async';
import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

import 'router_more_test.dart' show tabBar;
import 'router_test.dart' show Button, app, page;

/// Records what a navigator tells its observers.
class Seen extends NavigatorObserver {
  final events = <String>[];
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      events.add('push ${route.settings.name}');
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      events.add('pop ${route.settings.name}');
}

/// A screen that hears its route being covered and uncovered.
class Aware extends StatefulWidget {
  const Aware(this.observer, this.events, {super.key});
  final RouteObserver<ModalRoute<void>> observer;
  final List<String> events;
  @override
  State<Aware> createState() => _AwareState();
}

class _AwareState extends State<Aware> with RouteAware {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.observer.subscribe(this, ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    widget.observer.unsubscribe(this);
    super.dispose();
  }

  @override
  void didPushNext() => widget.events.add('covered');
  @override
  void didPopNext() => widget.events.add('uncovered');

  @override
  Widget build(BuildContext context) => page('aware');
}

/// A page class of the app's own, for `pageBuilder`.
class PlainPage extends Page<Object?> {
  const PlainPage({super.key, super.name, required this.child});
  final Widget child;
  @override
  Route<Object?> createRoute(BuildContext context) => PageRouteBuilder<Object?>(
    settings: this,
    transitionDuration: const Duration(milliseconds: 100),
    pageBuilder: (context, _, _) => child,
  );
}

/// Turns a `Cart` into JSON-like values and back.
class Cart {
  const Cart(this.items);
  final List<String> items;
}

class CartCodec extends Codec<Object?, Object?> {
  @override
  Converter<Object?, Object?> get encoder => const _Encode();
  @override
  Converter<Object?, Object?> get decoder => const _Decode();
}

class _Encode extends Converter<Object?, Object?> {
  const _Encode();
  @override
  Object? convert(Object? input) => {'items': (input! as Cart).items};
}

class _Decode extends Converter<Object?, Object?> {
  const _Decode();
  @override
  Object? convert(Object? input) =>
      Cart([...((input! as Map)['items'] as List).cast<String>()]);
}

/// Shows what `context.extra` and `context.navState` hold.
Widget probe(String label) => Builder(
  builder: (context) {
    final state = context.navState!;
    final extra = context.extra<Object>();
    return page(
      '$label ${state.path} ${state.args} '
      '${extra is Cart ? extra.items : extra} #${state.fragment}',
    );
  },
);

void main() {
  group('observers and the root navigator', () {
    testWidgets('observers hear the root navigator; RouteAware works', (
      tester,
    ) async {
      final seen = Seen();
      final routes = RouteObserver<ModalRoute<void>>();
      final events = <String>[];
      final home = Screen('/', () => Aware(routes, events));
      final a = Screen('/a', () => page('a'));
      final key = GlobalKey<NavigatorState>();
      final nav = Nav(
        screens: [home, a],
        observers: [seen, routes],
        navigatorKey: key,
      );
      await app(tester, nav);
      expect(identical(nav.navigatorKey, key), isTrue);
      expect(key.currentState, isA<NavigatorState>());
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      await nav.back();
      await tester.pumpAndSettle();
      expect(seen.events, ['push /', 'push /a', 'pop /a']);
      expect(events, ['covered', 'uncovered']);
    });

    testWidgets('each tab and shell navigator has its own observers', (
      tester,
    ) async {
      final perTab = <int, Seen>{};
      final shellSeen = <Seen>[];
      final feed = Screen(
        '/feed',
        () => page('feed'),
        children: [Screen1<int>('post/:id', (id) => page('post $id'))],
      );
      final post = feed.children.single as Screen1<int>;
      final me = Screen('/me', () => page('me'));
      final docs = Screen('/docs', () => page('docs'));
      final nav = Nav(
        initial: '/feed',
        screens: [
          Tabs(
            tabs: [feed, me],
            builder: tabBar,
            observers: (i) => [perTab[i] = Seen()],
          ),
          Shell(
            builder: (context, child) => child,
            observers: () {
              final seen = Seen();
              shellSeen.add(seen);
              return [seen];
            },
            children: [docs],
          ),
        ],
      );
      await app(tester, nav);
      unawaited(nav.push(post(1)));
      await tester.pumpAndSettle();
      expect(perTab[0]!.events, ['push /feed', 'push /feed/post/1']);
      expect(perTab.containsKey(1), isFalse); // tab 1 not opened yet
      nav.go(docs);
      await tester.pumpAndSettle();
      expect(shellSeen.single.events, ['push /docs']);
    });

    testWidgets('a key without observers still reaches the navigator', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final nav = Nav(screens: [home]);
      await app(tester, nav);
      expect(nav.navigatorKey.currentState!.canPop(), isFalse);
    });
  });

  group('root: true', () {
    late Screen feed;
    late Screen1<int> post;
    late Screen1<int> full;
    late Nav nav;

    Future<void> start(WidgetTester tester) async {
      full = Screen1<int>('full', (id) => page('full $id'), root: true);
      post = Screen1<int>(
        'post/:id',
        (id) => page('post $id'),
        children: [full],
      );
      feed = Screen('/feed', () => page('feed'), children: [post]);
      final me = Screen('/me', () => page('me'));
      nav = Nav(
        initial: '/feed',
        screens: [
          Tabs(tabs: [feed, me], builder: tabBar),
        ],
      );
      await app(tester, nav);
    }

    testWidgets('a push covers the tab bar; back shows it again', (
      tester,
    ) async {
      await start(tester);
      unawaited(nav.push(post(1)));
      await tester.pumpAndSettle();
      expect(find.text('tab 0*'), findsOneWidget);
      final done = nav.push<String>(full(1));
      await tester.pumpAndSettle();
      expect(find.text('full 1'), findsOneWidget);
      expect(find.text('tab 0*'), findsNothing); // the tab bar is covered
      expect(nav.stack, ['/feed', '/feed/post/1', '/feed/post/1/full']);
      expect(nav.location, '/feed/post/1/full');
      await nav.back('ok');
      await tester.pumpAndSettle();
      expect(await done, 'ok');
      expect(find.text('tab 0*'), findsOneWidget);
      expect(find.text('post 1'), findsOneWidget);
    });

    testWidgets('a link opens it over its parents, which stay in the tab', (
      tester,
    ) async {
      await start(tester);
      nav.go(full(2));
      await tester.pumpAndSettle();
      expect(find.text('full 2'), findsOneWidget);
      expect(find.text('tab 0*'), findsNothing);
      expect(nav.stack, ['/feed', '/feed/post/2', '/feed/post/2/full']);
      // A refresh brings back the same stack.
      final entry = nav.routerDelegate.currentConfiguration!;
      nav.go(feed);
      await tester.pumpAndSettle();
      await nav.routerDelegate.setNewRoutePath(entry);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/feed', '/feed/post/2', '/feed/post/2/full']);
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.text('post 2'), findsOneWidget);
      expect(find.text('tab 0*'), findsOneWidget);
    });
  });

  group('backUntil, pushAndClear, remove', () {
    late Screen home;
    late Screen a;
    late Screen b;
    late Screen c;
    late Nav nav;

    Future<void> start(WidgetTester tester) async {
      home = Screen('/', () => page('home'));
      a = Screen('/a', () => page('a'));
      b = Screen('/b', () => page('b'));
      c = Screen('/c', () => page('c'));
      nav = Nav(screens: [home, a, b, c]);
      await app(tester, nav);
      for (final s in [a, b, c]) {
        unawaited(nav.push(s));
      }
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a', '/b', '/c']);
    }

    testWidgets('backUntil stops at the first location that passes', (
      tester,
    ) async {
      await start(tester);
      expect(nav.backUntil((uri) => uri.path == '/nowhere'), isFalse);
      expect(nav.stack, ['/', '/a', '/b', '/c']);
      expect(nav.backUntil((uri) => uri.path == '/a'), isTrue);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a']);
      expect(find.text('a'), findsOneWidget);
    });

    testWidgets('pushAndClear keeps what passes, else clears the stack', (
      tester,
    ) async {
      await start(tester);
      final result = nav.pushAndClear<int>(b, keep: (uri) => uri.path == '/a');
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a', '/b']);
      await nav.back(3);
      await tester.pumpAndSettle();
      expect(await result, 3);
      unawaited(nav.pushAndClear(c));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/c']);
    });

    testWidgets('remove takes a screen out of the middle', (tester) async {
      await start(tester);
      final pushedB = nav.backUntil((u) => u.path == '/c');
      expect(pushedB, isTrue);
      expect(nav.remove(b), isTrue);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a', '/c']);
      expect(find.text('c'), findsOneWidget);
      expect(nav.remove(c), isTrue); // the top one: like back
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a']);
      expect(nav.remove(b), isFalse); // not there
      nav.go(home);
      await tester.pumpAndSettle();
      expect(nav.remove(home), isFalse); // the only screen
    });
  });

  group('errors', () {
    testWidgets('onError redirects a failed navigation', (tester) async {
      final errors = <Object>[];
      final home = Screen('/', () => page('home'));
      final broken = Screen(
        '/broken',
        () => page('broken'),
        guard: (_) => throw StateError('no'),
      );
      final nav = Nav(
        screens: [home, broken],
        onError: (error, uri) {
          errors.add(error);
          return home;
        },
      );
      await app(tester, nav);
      unawaited(nav.push(broken));
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(errors.single, isA<StateError>());
    });

    testWidgets('errorPage shows the error; onError may decline', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      late Screen loop;
      loop = Screen('/loop', () => page('loop'), guard: (_) => loop);
      final nav = Nav(
        screens: [home, loop],
        onError: (error, uri) => null,
        errorPage: (uri, error) => Builder(
          builder: (context) => page(
            'error at ${uri.path}: ${error is StateError} '
            '${context.navState!.error is StateError}',
          ),
        ),
      );
      await app(tester, nav);
      nav.go(loop);
      await tester.pumpAndSettle();
      expect(find.text('error at /loop: true true'), findsOneWidget);
    });
  });

  group('extra', () {
    testWidgets('extraCodec keeps extra through history and refresh', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final pay = Screen('/pay', () => probe('pay'));
      final nav = Nav(screens: [home, pay], extraCodec: CartCodec());
      await app(tester, nav);
      unawaited(nav.push(pay, extra: const Cart(['tea'])));
      await tester.pumpAndSettle();
      expect(find.text('pay /pay [] [tea] #null'), findsOneWidget);
      final entry = nav.routerDelegate.currentConfiguration!;
      nav.go(home);
      await tester.pumpAndSettle();
      await nav.routerDelegate.setNewRoutePath(entry); // browser back
      await tester.pumpAndSettle();
      expect(find.text('pay /pay [] [tea] #null'), findsOneWidget);
    });

    testWidgets('without a codec, extra is gone after a refresh', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final pay = Screen('/pay', () => probe('pay'));
      final nav = Nav(screens: [home, pay]);
      await app(tester, nav);
      unawaited(nav.push(pay, extra: const Cart(['tea'])));
      await tester.pumpAndSettle();
      final entry = nav.routerDelegate.currentConfiguration!;
      nav.go(home);
      await tester.pumpAndSettle();
      await nav.routerDelegate.setNewRoutePath(entry);
      await tester.pumpAndSettle();
      expect(find.text('pay /pay [] null #null'), findsOneWidget);
    });

    testWidgets('initialExtra reaches the first screen', (tester) async {
      final home = Screen('/', () => probe('home'));
      final nav = Nav(screens: [home], initialExtra: 'seed');
      await app(tester, nav);
      expect(find.text('home / [] seed #null'), findsOneWidget);
    });
  });

  group('paths', () {
    testWidgets('a *rest segment takes the rest of the path', (tester) async {
      final home = Screen('/', () => page('home'));
      final files = Screen1<String>('/files/*path', (p) => page('file $p'));
      final nav = Nav(screens: [home, files]);
      await app(tester, nav);
      nav.goUrl('/files/docs/a%20b.txt');
      await tester.pumpAndSettle();
      expect(find.text('file docs/a b.txt'), findsOneWidget);
      nav.go(files('x/y z'));
      await tester.pumpAndSettle();
      expect(nav.location, '/files/x/y%20z');
      expect(find.text('file x/y z'), findsOneWidget);
      nav.goUrl('/files');
      await tester.pumpAndSettle();
      expect(nav.state!.screen, isNull); // the not-found page
      expect(
        () => Nav(
          screens: [
            Screen1<String>(
              '/f/*p',
              page,
              children: [Screen('x', () => page('x'))],
            ),
          ],
        ),
        throwsArgumentError,
      );
    });

    testWidgets('case and trailing slashes: lenient by option, one URL', (
      tester,
    ) async {
      Future<Nav> open(Nav nav, String url) async {
        await app(tester, nav);
        nav.goUrl(url);
        await tester.pumpAndSettle();
        return nav;
      }

      Nav make({bool caseSensitive = true, bool trailingSlash = true}) => Nav(
        screens: [
          Screen('/', () => page('home')),
          Screen1<int>('/users/:id', (id) => page('user $id')),
        ],
        caseSensitive: caseSensitive,
        trailingSlash: trailingSlash,
      );

      var nav = await open(make(), '/users/4/');
      expect(find.text('user 4'), findsOneWidget);
      expect(nav.location, '/users/4'); // shown without the slash
      nav = await open(make(), '/Users/4');
      expect(find.text('user 4'), findsNothing); // case-sensitive by default
      nav = await open(make(caseSensitive: false), '/Users/4?x=1');
      expect(find.text('user 4'), findsOneWidget);
      expect(nav.location, '/users/4?x=1');
      nav = await open(make(trailingSlash: false), '/users/4/');
      expect(find.text('user 4'), findsNothing);
    });
  });

  group('names', () {
    testWidgets('goNamed and pushNamed find a screen by name', (tester) async {
      final home = Screen('/', () => page('home'), name: 'home');
      final user = Screen1<int>(
        '/users/:id',
        (id) => page('user $id'),
        name: 'user',
      );
      final nav = Nav(screens: [home, user]);
      await app(tester, nav);
      nav.goNamed('user', params: {'id': 4}, query: {'tab': '2'});
      await tester.pumpAndSettle();
      expect(nav.location, '/users/4?tab=2');
      final result = nav.pushNamed<int>('user', params: {'id': '5'});
      await tester.pumpAndSettle();
      expect(find.text('user 5'), findsOneWidget);
      await nav.back(1);
      expect(await result, 1);
      expect(() => nav.named('nobody'), throwsArgumentError);
      expect(() => nav.named('user'), throwsArgumentError); // no id
      expect(() => nav.named('user', params: {'id': 'x'}), throwsArgumentError);
    });
  });

  group('page options', () {
    testWidgets('pageBuilder builds the page; results still arrive', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final own = Screen(
        '/own',
        () => page('own'),
        pageBuilder: (state, child) =>
            PlainPage(key: state.pageKey, name: state.location, child: child),
      );
      final nav = Nav(screens: [home, own]);
      await app(tester, nav);
      final result = nav.push<String>(own);
      await tester.pumpAndSettle();
      expect(find.text('own'), findsOneWidget);
      await nav.back('done');
      await tester.pumpAndSettle();
      expect(await result, 'done');
      expect(nav.stack, ['/']);
    });

    testWidgets('pageBuilder must use the page key', (tester) async {
      final home = Screen('/', () => page('home'));
      final bad = Screen(
        '/bad',
        () => page('bad'),
        pageBuilder: (state, child) => PlainPage(child: child),
      );
      final nav = Nav(screens: [home, bad]);
      await app(tester, nav);
      unawaited(nav.push(bad));
      await tester.pump();
      expect(tester.takeException(), isArgumentError);
    });

    testWidgets('a see-through page keeps the page below visible', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final glass = Screen(
        '/glass',
        () => const Center(child: Text('glass')),
        opaque: false,
        barrierColor: const Color(0x80000000),
        barrierDismissible: true,
      );
      final nav = Nav(screens: [home, glass]);
      await app(tester, nav);
      unawaited(nav.push(glass));
      await tester.pumpAndSettle();
      expect(find.text('glass'), findsOneWidget);
      expect(find.text('home'), findsOneWidget); // still painted below
      await tester.tapAt(const Offset(5, 5)); // the barrier
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
    });
  });

  group('state queries', () {
    testWidgets('refresh re-runs guards that read plain values', (
      tester,
    ) async {
      var open = true;
      final home = Screen('/', () => page('home'));
      final shop = Screen(
        '/shop',
        () => page('shop'),
        guard: (_) => open ? null : home,
      );
      final nav = Nav(screens: [home, shop]);
      await app(tester, nav);
      nav.go(shop);
      await tester.pumpAndSettle();
      open = false;
      nav.refresh();
      await tester.pumpAndSettle();
      expect(nav.location, '/');
    });

    testWidgets('previous, state, dialogs and sheets open, closeOverlays', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final a = Screen1<int>('/a/:n', (n) => page('a $n'));
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      expect(nav.previous, isNull);
      unawaited(nav.push(a(3)));
      await tester.pumpAndSettle();
      expect(nav.previous, Uri.parse('/'));
      expect(nav.state!.path, '/a/:n');
      expect(nav.state!.args, [3]);
      expect(nav.isDialogOpen, isFalse);
      final dialog = nav.dialog<int>(const Text('sure?'));
      await tester.pumpAndSettle();
      expect(nav.isDialogOpen, isTrue);
      final sheet = nav.sheet<int>(const Text('pick'));
      await tester.pumpAndSettle();
      expect(nav.isSheetOpen, isTrue);
      nav.snack('hello');
      await tester.pump();
      expect(nav.isSnackOpen, isTrue);
      nav.closeOverlays();
      await tester.pumpAndSettle();
      expect(await dialog, isNull);
      expect(await sheet, isNull);
      expect(nav.isDialogOpen, isFalse);
      expect(nav.isSheetOpen, isFalse);
      expect(nav.isSnackOpen, isFalse);
      expect(nav.stack, ['/', '/a/3']);
    });
  });

  group('transitions', () {
    for (final (name, transition) in [
      ('rightToLeft', ScreenTransition.rightToLeft),
      ('leftToRight', ScreenTransition.leftToRight),
      ('upToDown', ScreenTransition.upToDown),
      ('downToUp', ScreenTransition.downToUp),
      ('fadeIn', ScreenTransition.fadeIn),
      ('scale', ScreenTransition.scale),
      ('zoom', ScreenTransition.zoom),
      ('size', ScreenTransition.size),
      ('circularReveal', ScreenTransition.circularReveal),
    ]) {
      testWidgets('$name moves the page and rebuilds nothing per frame', (
        tester,
      ) async {
        final home = Screen('/', () => page('home'));
        final next = Screen(
          '/next',
          () => Button(onPressed: () {}, child: page('next')),
          transition: transition,
        );
        final nav = Nav(screens: [home, next]);
        await app(tester, nav);
        unawaited(nav.push(next));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        final rect = tester.getRect(find.text('next'));
        // Layers change in place: keep what they hold now.
        final layers = tester.layers;
        final alphas = [
          for (final l in layers)
            if (l is OpacityLayer) l.alpha!,
        ];
        var rebuilt = 0;
        debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
        try {
          for (var i = 0; i < 10; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        } finally {
          debugOnRebuildDirtyWidget = null;
        }
        // Flutter's own transition listener in each of the two routes, and
        // focus moving once.
        expect(rebuilt, lessThanOrEqualTo(2 * 10 + 4));
        Future<Rect> settledRect() async {
          await tester.pumpAndSettle();
          return tester.getRect(find.text('next'));
        }

        final end = await settledRect();
        switch (name) {
          case 'rightToLeft':
            expect(rect.left, greaterThan(end.left));
          case 'leftToRight':
            expect(rect.left, lessThan(end.left));
          case 'upToDown':
            expect(rect.top, lessThan(end.top));
          case 'downToUp':
            expect(rect.top, greaterThan(end.top));
          case 'fadeIn':
            expect(alphas, contains(inExclusiveRange(0, 255)));
          case 'scale' || 'zoom':
            expect(rect.width, lessThan(end.width));
          case 'size':
            expect(layers.whereType<ClipRectLayer>(), isNotEmpty);
          case 'circularReveal':
            expect(layers.whereType<ClipPathLayer>(), isNotEmpty);
        }
        expect(find.text('home'), findsNothing);
        await tester.tap(find.text('next')); // taps reach the settled page
      });
    }

    testWidgets('iOS: the slide rebuilds nothing per frame', (tester) async {
      final home = Screen('/', () => page('home'));
      final next = Screen('/next', () => page('next'));
      final nav = Nav(screens: [home, next]);
      await app(tester, nav);
      unawaited(nav.push(next));
      await tester.pump();
      var rebuilt = 0;
      debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
      try {
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(rebuilt, lessThanOrEqualTo(2 * 20 + 4));
      // Mid-way: the new page is part of the way in, the page below a part
      // of the way out to the left.
      Finder pageOf(String text) => find
          .ancestor(of: find.text(text), matching: find.byType(ColoredBox))
          .first;
      expect(tester.getTopLeft(pageOf('next')).dx, greaterThan(0));
      expect(tester.getTopLeft(pageOf('home')).dx, lessThan(0));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(pageOf('next')).dx, 0);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
  });

  group('state object and fragment', () {
    testWidgets('context.navState; a #fragment stays through history', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final user = Screen1<int>('/users/:id', (id) => probe('user'));
      final nav = Nav(screens: [home, user]);
      await app(tester, nav);
      unawaited(nav.push(user(7).withFragment('bio'), extra: 'x'));
      await tester.pumpAndSettle();
      expect(nav.location, '/users/7#bio');
      expect(find.text('user /users/:id [7] x #bio'), findsOneWidget);
      final entry = nav.routerDelegate.currentConfiguration!;
      expect(entry.uri.fragment, 'bio');
      nav.go(home);
      await tester.pumpAndSettle();
      await nav.routerDelegate.setNewRoutePath(entry);
      await tester.pumpAndSettle();
      expect(nav.location, '/users/7#bio');
      nav.goUrl('/users/8?a=1#top');
      await tester.pumpAndSettle();
      expect(nav.state!.fragment, 'top');
      expect(nav.state!.query, {'a': '1'});
      expect(nav.state!.name, '/users/:id');
    });
  });

  group('preventDuplicates', () {
    testWidgets('a push to the top location is ignored when asked', (
      tester,
    ) async {
      for (final prevent in [false, true]) {
        final home = Screen('/', () => page('home'));
        final a = Screen('/a', () => page('a'));
        final nav = Nav(screens: [home, a], preventDuplicates: prevent);
        await app(tester, nav);
        unawaited(nav.push(a));
        await tester.pumpAndSettle();
        final again = nav.push<int>(a);
        await tester.pumpAndSettle();
        expect(nav.stack, prevent ? ['/', '/a'] : ['/', '/a', '/a']);
        if (prevent) expect(await again, isNull);
        await tester.pumpWidget(const SizedBox());
      }
    });
  });

  group('debugRedirects', () {
    testWidgets('logs each guard chain', (tester) async {
      final lines = <String>[];
      final before = Lucia.logger;
      Lucia.logger = Logger(
        level: LogLevel.debug,
        sinks: [LogSink.callback((r) => lines.add(r.message))],
      );
      addTearDown(() => Lucia.logger = before);
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'), guard: (_) => login);
      final nav = Nav(screens: [home, login], debugRedirects: true);
      await app(tester, nav);
      expect(lines, contains('route / → /login: show /login'));
    });
  });

  group('navigator keys of shells and tabs', () {
    testWidgets("a shell's key reaches its navigator", (tester) async {
      final key = GlobalKey<NavigatorState>();
      final a = Screen('/a', () => page('a'));
      final b = Screen('/b', () => page('b'));
      final nav = Nav(
        initial: '/a',
        screens: [
          Shell(
            builder: (context, child) => child,
            navigatorKey: key,
            children: [a, b],
          ),
        ],
      );
      await app(tester, nav);
      expect(key.currentState!.canPop(), isFalse);
      unawaited(nav.push(b));
      await tester.pumpAndSettle();
      expect(key.currentState!.canPop(), isTrue);
      expect(
        identical(key.currentState, nav.navigatorKey.currentState),
        isFalse,
      );
    });

    testWidgets(
      'a shell that comes back while its old self animates out takes the '
      'key; the old one keeps animating on its own key',
      (tester) async {
        final key = GlobalKey<NavigatorState>();
        final home = Screen('/', () => page('home'));
        final docs = Screen('/docs', () => page('docs'));
        final nav = Nav(
          screens: [
            home,
            Shell(
              builder: (context, child) => child,
              navigatorKey: key,
              children: [docs],
            ),
          ],
        );
        await app(tester, nav);
        unawaited(nav.push(docs));
        await tester.pumpAndSettle();
        final first = key.currentState!;

        // The shell leaves and starts animating out ...
        await nav.back();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(find.text('docs'), findsOneWidget);
        // ... and comes back before it is gone.
        unawaited(nav.push(docs));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(tester.takeException(), isNull); // no duplicate GlobalKey
        expect(find.text('docs'), findsNWidgets(2)); // old one still there
        // The key is on the live shell's navigator (Flutter moves the
        // navigator state along with a GlobalKey); the outgoing shell has a
        // navigator of its own showing its old page.
        final live = key.currentState!;
        expect(identical(live, first), isTrue);
        expect(ModalRoute.of(live.context)!.isCurrent, isTrue);
        expect(live.canPop(), isFalse);
        final navigators = {
          for (final e in find.text('docs').evaluate())
            Navigator.of(e, rootNavigator: false),
        };
        expect(navigators, hasLength(2));
        expect(navigators, contains(live));
        final outgoing = navigators.firstWhere((n) => n != live);
        expect(ModalRoute.of(outgoing.context)!.isCurrent, isFalse);

        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('docs'), findsOneWidget);
        expect(identical(key.currentState, live), isTrue);
        expect(nav.stack, ['/', '/docs']);
      },
    );

    testWidgets('each tab gets its own key', (tester) async {
      final keys = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];
      final feed = Screen(
        '/feed',
        () => page('feed'),
        children: [Screen1<int>('post/:id', (id) => page('post $id'))],
      );
      final post = feed.children.single as Screen1<int>;
      final me = Screen('/me', () => page('me'));
      final nav = Nav(
        initial: '/feed',
        screens: [
          Tabs(tabs: [feed, me], builder: tabBar, navigatorKeys: keys),
        ],
      );
      await app(tester, nav);
      unawaited(nav.push(post(1)));
      await tester.pumpAndSettle();
      expect(keys[0].currentState!.canPop(), isTrue);
      expect(keys[1].currentState, isNull); // tab 1 not opened yet
      nav.go(me);
      await tester.pumpAndSettle();
      expect(keys[1].currentState!.canPop(), isFalse);
      expect(keys[0].currentState!.canPop(), isTrue);
    });

    testWidgets('tabs that come back while animating out take the keys', (
      tester,
    ) async {
      final keys = [GlobalKey<NavigatorState>(), GlobalKey<NavigatorState>()];
      final home = Screen('/', () => page('home'));
      final feed = Screen('/feed', () => page('feed'));
      final me = Screen('/me', () => page('me'));
      final nav = Nav(
        screens: [
          home,
          Tabs(tabs: [feed, me], builder: tabBar, navigatorKeys: keys),
        ],
      );
      await app(tester, nav);
      unawaited(nav.push(feed));
      await tester.pumpAndSettle();
      await nav.back();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      unawaited(nav.push(feed));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);
      expect(find.text('feed'), findsNWidgets(2));
      expect(ModalRoute.of(keys[0].currentContext!)!.isCurrent, isTrue);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('feed'), findsOneWidget);
      nav.go(me);
      await tester.pumpAndSettle();
      expect(ModalRoute.of(keys[1].currentContext!)!.isCurrent, isTrue);
    });

    test('navigatorKeys must match the tabs', () {
      final feed = Screen('/feed', () => page('feed'));
      final me = Screen('/me', () => page('me'));
      expect(
        () => Nav(
          initial: '/feed',
          screens: [
            Tabs(
              tabs: [feed, me],
              builder: tabBar,
              navigatorKeys: [GlobalKey<NavigatorState>()],
            ),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('guard priority', () {
    testWidgets('lower priority runs first; equal ones keep their order', (
      tester,
    ) async {
      final ran = <String>[];
      final home = Screen('/', () => page('home'));
      final admin = Screen(
        '/admin',
        () => page('admin'),
        guardPriority: -1,
        guard: (_) {
          ran.add('admin');
          return null;
        },
        children: [
          Screen(
            'users',
            () => page('users'),
            guard: (_) {
              ran.add('users');
              return null;
            },
          ),
        ],
      );
      final users = admin.children.single as Screen;
      final nav = Nav(
        screens: [home, admin],
        guard: (_) {
          ran.add('app');
          return null;
        },
        guardPriority: 1,
      );
      await app(tester, nav);
      ran.clear();
      nav.go(users);
      await tester.pumpAndSettle();
      expect(ran, ['admin', 'users', 'app']);
      expect(find.text('users'), findsOneWidget);
    });

    testWidgets('without priorities, the app guard runs first', (tester) async {
      final ran = <String>[];
      final home = Screen('/', () => page('home'));
      final a = Screen(
        '/a',
        () => page('a'),
        guard: (_) {
          ran.add('a');
          return null;
        },
      );
      final nav = Nav(
        screens: [home, a],
        guard: (_) {
          ran.add('app');
          return null;
        },
      );
      await app(tester, nav);
      ran.clear();
      nav.go(a);
      await tester.pumpAndSettle();
      expect(ran, ['app', 'a']);
    });
  });

  group('page lifecycle', () {
    testWidgets('onEnter, onBuilt, onLeave and onDispose, in that order', (
      tester,
    ) async {
      final log = <String>[];
      final home = Screen('/', () => page('home'));
      final a = Screen(
        '/a',
        () {
          log.add('build');
          return page('a');
        },
        onEnter: (s) => log.add('enter ${s.path}'),
        onBuilt: (s) => log.add('built ${s.path}'),
        onLeave: (s) => log.add('leave ${s.path}'),
        onDispose: (s) => log.add('dispose ${s.path}'),
      );
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      unawaited(nav.push(a));
      await tester.pump();
      expect(log, ['enter /a', 'build', 'built /a']);
      await tester.pumpAndSettle();
      log.clear();

      await nav.back();
      await tester.pump();
      expect(log, ['leave /a']); // still animating out
      await tester.pumpAndSettle();
      expect(log, ['leave /a', 'dispose /a']);
    });

    testWidgets('a screen replaced by go leaves too', (tester) async {
      final log = <String>[];
      final home = Screen('/', () => page('home'));
      final a = Screen(
        '/a',
        () => page('a'),
        onLeave: (s) => log.add('leave'),
        onDispose: (s) => log.add('dispose'),
      );
      final nav = Nav(screens: [home, a], initial: '/a');
      await app(tester, nav);
      nav.go(home);
      await tester.pump();
      expect(log, ['leave']);
      await tester.pumpAndSettle();
      expect(log, ['leave', 'dispose']);
    });

    testWidgets('a failing callback is reported, navigation goes on', (
      tester,
    ) async {
      final errors = <Object?>[];
      final before = Lucia.logger;
      Lucia.logger = Logger(
        level: LogLevel.error,
        sinks: [LogSink.callback((r) => errors.add(r.error))],
      );
      addTearDown(() => Lucia.logger = before);
      final home = Screen('/', () => page('home'));
      final a = Screen(
        '/a',
        () => page('a'),
        onEnter: (_) => throw StateError('enter'),
      );
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      expect(find.text('a'), findsOneWidget);
      expect(errors.single, isA<StateError>());
    });
  });
}
