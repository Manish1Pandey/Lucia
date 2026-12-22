// `heroes: false` on Tabs and Shell: no hero controller on their
// navigators; everything else as with the default.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

import 'router_more_test.dart' show tabBar;
import 'router_test.dart' show Frame, app, page;

/// The hero controller [key]'s navigator uses (null: none).
HeroController? controllerOf(GlobalKey<NavigatorState> key) =>
    HeroControllerScope.maybeOf(key.currentContext!);

Widget shuttle(
  BuildContext context,
  Animation<double> animation,
  HeroFlightDirection direction,
  BuildContext from,
  BuildContext to,
) => const Text('shuttle');

void main() {
  late List<GlobalKey<NavigatorState>> keys;
  late Screen feed;
  late Screen1<int> post;
  late Screen me;

  Nav tabsNav({bool? heroes, bool withHero = false}) {
    keys = [GlobalKey(), GlobalKey()];
    feed = Screen(
      '/feed',
      () => withHero
          ? const Hero(tag: 'h', child: SizedBox(width: 10, height: 10))
          : page('feed'),
      children: [
        Screen1<int>(
          'post/:id',
          (id) => withHero
              ? Align(
                  alignment: Alignment.bottomRight,
                  child: Hero(
                    tag: 'h',
                    flightShuttleBuilder: shuttle,
                    child: Text('post $id'),
                  ),
                )
              : page('post $id'),
        ),
      ],
    );
    post = feed.children.single as Screen1<int>;
    me = Screen('/me', () => page('me'));
    return Nav(
      initial: '/feed',
      screens: [
        heroes == null
            ? Tabs(tabs: [feed, me], builder: tabBar, navigatorKeys: keys)
            : Tabs(
                tabs: [feed, me],
                builder: tabBar,
                navigatorKeys: keys,
                heroes: heroes,
              ),
      ],
    );
  }

  Future<void> pushAndPop(
    WidgetTester tester,
    Nav nav, {
    bool fly = false,
  }) async {
    unawaited(nav.push(post(1)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('shuttle'), fly ? findsOneWidget : findsNothing);
    await tester.pumpAndSettle();
    expect(nav.stack, ['/feed', '/feed/post/1']);
    unawaited(nav.back());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('shuttle'), fly ? findsOneWidget : findsNothing);
    await tester.pumpAndSettle();
    expect(nav.stack, ['/feed']);
  }

  testWidgets('by default a tab\'s navigator has a hero controller and '
      'heroes fly', (tester) async {
    final nav = tabsNav(withHero: true);
    await app(tester, nav);
    expect(controllerOf(keys[0]), isNotNull);
    await pushAndPop(tester, nav, fly: true);
  });

  testWidgets('heroes: true is the default', (tester) async {
    expect(const Tabs(tabs: [], builder: tabBar).heroes, isTrue);
    expect(Shell(builder: (_, child) => child, children: []).heroes, isTrue);
    final nav = tabsNav(heroes: true, withHero: true);
    await app(tester, nav);
    expect(controllerOf(keys[0]), isNotNull);
    await pushAndPop(tester, nav, fly: true);
  });

  testWidgets('heroes: false: no hero controller, no flight', (tester) async {
    final nav = tabsNav(heroes: false, withHero: true);
    await app(tester, nav);
    expect(controllerOf(keys[0]), isNull);
    await pushAndPop(tester, nav);
    // The other tab's navigator, made later, has none either.
    await tester.tap(find.text('tab 1'));
    await tester.pumpAndSettle();
    expect(controllerOf(keys[1]), isNull);
  });

  testWidgets('heroes: false: a pushed page is on stage at once', (
    tester,
  ) async {
    final nav = tabsNav(heroes: false);
    await app(tester, nav);
    unawaited(nav.push(post(1)));
    await tester.pump();
    // No hero controller holds it offstage for its first frame.
    expect(find.text('post 1'), findsOneWidget);
    await tester.pumpAndSettle();
    unawaited(nav.back());
    await tester.pumpAndSettle();
    expect(find.text('feed'), findsOneWidget);
  });

  testWidgets('heroes: false does not take a controller from above', (
    tester,
  ) async {
    final outer = HeroController();
    addTearDown(outer.dispose);
    final nav = tabsNav(heroes: false);
    addTearDown(nav.dispose);
    await tester.pumpWidget(
      HeroControllerScope(
        controller: outer,
        child: WidgetsApp.router(
          color: const Color(0xFFFFFFFF),
          routerConfig: nav,
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The root navigator keeps the app's controller (Flutter's default).
    expect(controllerOf(nav.navigatorKey), same(outer));
    expect(controllerOf(keys[0]), isNull);
  });

  testWidgets('heroes: false: push, pop, results, deep links and tab '
      'switches as before', (tester) async {
    final nav = tabsNav(heroes: false);
    await app(tester, nav);
    final result = nav.push<String>(post(3));
    await tester.pumpAndSettle();
    expect(find.text('post 3'), findsOneWidget);
    unawaited(nav.back('done'));
    await tester.pumpAndSettle();
    expect(await result, 'done');
    nav.goUrl('/feed/post/2');
    await tester.pumpAndSettle();
    expect(nav.stack, ['/feed', '/feed/post/2']);
    expect(find.text('post 2'), findsOneWidget);
    await tester.tap(find.text('tab 1'));
    await tester.pumpAndSettle();
    expect(nav.location, '/me');
    expect(find.text('me'), findsOneWidget);
    await tester.tap(find.text('tab 0'));
    await tester.pumpAndSettle();
    // The tab kept its stack.
    expect(nav.location, '/feed/post/2');
    expect(find.text('post 2'), findsOneWidget);
    nav.goUrl('/me');
    await tester.pumpAndSettle();
    expect(nav.location, '/me');
  });

  testWidgets('heroes: false: the tabs\' stacks restore', (tester) async {
    final nav = tabsNav(heroes: false);
    await app(tester, nav, restoration: 'app');
    unawaited(nav.push(post(4)));
    await tester.pumpAndSettle();
    await tester.restartAndRestore();
    expect(nav.stack, ['/feed', '/feed/post/4']);
    expect(find.text('post 4'), findsOneWidget);
    expect(controllerOf(keys[0]), isNull);
    unawaited(nav.back());
    await tester.pumpAndSettle();
    expect(nav.stack, ['/feed']);
  });

  testWidgets('Shell(heroes: false): no hero controller, no flight', (
    tester,
  ) async {
    Nav shellNav({required bool heroes}) {
      final key = GlobalKey<NavigatorState>();
      keys = [key];
      final inner = Screen(
        '/in',
        () => const Hero(tag: 'h', child: SizedBox(width: 10, height: 10)),
        children: [
          Screen('next', () {
            return const Align(
              alignment: Alignment.bottomRight,
              child: Hero(
                tag: 'h',
                flightShuttleBuilder: shuttle,
                child: Text('next'),
              ),
            );
          }),
        ],
      );
      return Nav(
        initial: '/in',
        screens: [
          Shell(
            builder: (context, child) => Frame(body: child),
            navigatorKey: key,
            heroes: heroes,
            children: [inner],
          ),
        ],
      );
    }

    for (final heroes in [true, false]) {
      final nav = shellNav(heroes: heroes);
      await app(tester, nav);
      expect(controllerOf(keys[0]), heroes ? isNotNull : isNull);
      nav.goUrl('/in/next');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('shuttle'), heroes ? findsOneWidget : findsNothing);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/in', '/in/next']);
      unawaited(nav.back());
      await tester.pumpAndSettle();
      expect(nav.stack, ['/in']);
      await tester.pumpWidget(const SizedBox());
    }
  });
}
