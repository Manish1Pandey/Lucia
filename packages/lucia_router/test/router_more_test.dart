// lucia_router: canonical parameters, URL and detour redirects, leave
// guards, tabs with parameters and custom containers, typed query
// parameters, and the rebuild work a navigation does.
import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

import 'router_test.dart' show Auth, Button, CounterPage, Frame, app, page;

enum Sort { name, date }

Widget tabBar(BuildContext context, TabsView tabs) => Frame(
  body: tabs.view,
  bottomNavigationBar: Row(
    children: [
      for (var i = 0; i < tabs.length; i++)
        Button(
          onPressed: () => tabs.select(i),
          child: Text('tab $i${i == tabs.index ? '*' : ''}'),
        ),
    ],
  ),
);

void main() {
  group('canonical path parameters', () {
    final home = Screen('/', () => page('home'));
    final item = Screen1<int>('/items/:id', (id) => page('item $id'));
    final size = Screen1<double>('/size/:s', (s) => page('size $s'));
    final amount = Screen1<num>('/amount/:n', (n) => page('amount $n'));

    testWidgets('only the text the reader writes opens the screen', (
      tester,
    ) async {
      final nav = Nav(
        screens: [home, item, size, amount],
        notFound: (uri) => page('missing ${uri.path}'),
      );
      await app(tester, nav);
      for (final good in ['/items/16', '/items/-3', '/items/0']) {
        nav.goUrl(good);
        await tester.pumpAndSettle();
        expect(nav.location, good);
        expect(find.textContaining('item '), findsOneWidget, reason: good);
      }
      for (final bad in [
        '/items/0x10',
        '/items/+5',
        '/items/%205',
        '/items/5%20',
        '/items/007',
        '/items/-0',
        '/items/1e3',
        '/items/99999999999999999999',
      ]) {
        nav.goUrl(bad);
        await tester.pumpAndSettle();
        expect(find.textContaining('missing'), findsOneWidget, reason: bad);
      }

      nav.goUrl('/size/1.5');
      await tester.pumpAndSettle();
      expect(find.text('size 1.5'), findsOneWidget);
      for (final bad in [
        '/size/1e3',
        '/size/NaN',
        '/size/Infinity',
        '/size/1.50',
        '/size/01.5',
        '/size/%201.5',
      ]) {
        nav.goUrl(bad);
        await tester.pumpAndSettle();
        expect(find.textContaining('missing'), findsOneWidget, reason: bad);
      }

      nav.goUrl('/amount/5');
      await tester.pumpAndSettle();
      expect(find.text('amount 5'), findsOneWidget);
      nav.goUrl('/amount/2.5');
      await tester.pumpAndSettle();
      expect(find.text('amount 2.5'), findsOneWidget);
      nav.goUrl('/amount/05');
      await tester.pumpAndSettle();
      expect(find.textContaining('missing'), findsOneWidget);
    });

    testWidgets('a written parameter reads back as the same location', (
      tester,
    ) async {
      final nav = Nav(screens: [home, item, size]);
      await app(tester, nav);
      nav.go(item(16));
      await tester.pumpAndSettle();
      expect(nav.location, '/items/16');
      nav.go(size(2));
      await tester.pumpAndSettle();
      expect(find.text('size ${2.0}'), findsOneWidget); // '2' in JS
      nav.goUrl(nav.location);
      await tester.pumpAndSettle();
      expect(find.text('size ${2.0}'), findsOneWidget); // '2' in JS
    });

    testWidgets('a parameter that does not read lets another screen match', (
      tester,
    ) async {
      final nav = Nav(
        screens: [
          home,
          Screen1<int>('/a/new/:n', (n) => page('new $n')),
          Screen2<String, String>('/a/:x/:y', (x, y) => page('xy $x $y')),
        ],
      );
      await app(tester, nav);
      nav.goUrl('/a/new/4');
      await tester.pumpAndSettle();
      expect(find.text('new 4'), findsOneWidget);
      nav.goUrl('/a/new/abc');
      await tester.pumpAndSettle();
      expect(find.text('xy new abc'), findsOneWidget);
    });
  });

  group('guard redirects by URL and detours', () {
    late Auth auth;
    late Screen login;
    late Screen home;
    late Screen orders;
    late Screen1<int> order;

    setUp(() {
      auth = Auth();
      login = Screen('/login', () => page('login'));
      home = Screen('/', () => page('home'), children: []);
      order = Screen1<int>(':id', (id) => page('order $id'));
      orders = Screen('/orders', () => page('orders'), children: [order]);
    });

    Nav make({bool autoEnd = true}) => Nav(
      screens: [login, home, orders],
      guard: (to) =>
          auth.state || identical(to.screen, login) ? null : to.detour(login),
      autoEndDetour: autoEnd,
    );

    testWidgets('a guard can redirect to a URL string', (tester) async {
      final nav = Nav(
        screens: [login, home, orders],
        guard: (to) => auth.state || identical(to.screen, login)
            ? null
            : Destination.url('/login?reason=auth'),
      );
      await app(tester, nav);
      expect(nav.location, '/login?reason=auth');
      expect(find.text('login'), findsOneWidget);
      nav.go(Destination.url('/orders/3')); // still guarded
      await tester.pumpAndSettle();
      expect(nav.location, '/login?reason=auth');
      auth.signIn();
      nav.go(Destination.url('/orders/3').withQuery({'x': '1'}));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/orders', '/orders/3?x=1']);
    });

    testWidgets('signing in returns to the deep link by itself', (
      tester,
    ) async {
      final nav = make();
      await app(tester, nav);
      nav.goUrl('/orders/7?ref=mail');
      await tester.pumpAndSettle();
      expect(nav.location, '/login?from=%2Forders%2F7%3Fref%3Dmail');
      expect(nav.detourFrom, Uri.parse('/orders/7?ref=mail'));
      expect(find.text('login'), findsOneWidget);

      auth.signIn(); // no navigation code: the detour ends by itself
      await tester.pumpAndSettle();
      expect(find.text('order 7'), findsOneWidget);
      expect(nav.stack, ['/orders', '/orders/7?ref=mail']);
      expect(nav.detourFrom, isNull);
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.text('orders'), findsOneWidget);

      // Signing out redirects (without a leave check), signing in returns.
      auth.signOut();
      await tester.pumpAndSettle();
      expect(nav.detourFrom, Uri.parse('/orders'));
      auth.signIn();
      await tester.pumpAndSettle();
      expect(nav.location, '/orders');
    });

    testWidgets('a store change that keeps the detour stays', (tester) async {
      final other = 0.cell;
      final nav = Nav(
        screens: [login, home, orders],
        guard: (to) {
          other.value; // read, so its changes re-run the guards
          return auth.state || identical(to.screen, login)
              ? null
              : to.detour(login);
        },
      );
      await app(tester, nav);
      nav.goUrl('/orders/2');
      await tester.pumpAndSettle();
      final at = nav.location;
      other.value = 1;
      await tester.pumpAndSettle();
      expect(nav.location, at);
      expect(find.text('login'), findsOneWidget);
    });

    testWidgets('without autoEndDetour, endDetour returns', (tester) async {
      final nav = make(autoEnd: false);
      await app(tester, nav);
      nav.goUrl('/orders/5');
      await tester.pumpAndSettle();
      auth.signIn();
      await tester.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);
      nav.endDetour();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/orders', '/orders/5']);

      // No detour showing: orElse, or the initial location.
      nav.endDetour(orElse: order(9));
      await tester.pumpAndSettle();
      expect(nav.location, '/orders/9');
      nav.endDetour();
      await tester.pumpAndSettle();
      expect(nav.location, '/');
    });

    testWidgets('the detour survives process death', (tester) async {
      final nav = make();
      await app(tester, nav, restoration: 'app');
      nav.goUrl('/orders/4');
      await tester.pumpAndSettle();
      await tester.restartAndRestore();
      await tester.pumpAndSettle();
      expect(nav.detourFrom, Uri.parse('/orders/4'));
      auth.signIn();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/orders', '/orders/4']);
    });

    testWidgets('detours chain, and only paths of this app are followed', (
      tester,
    ) async {
      final terms = false.cell;
      final accept = Screen('/terms', () => page('terms'));
      final nav = Nav(
        screens: [login, accept, home, orders],
        guard: (to) {
          if (identical(to.screen, login) || identical(to.screen, accept)) {
            return null;
          }
          if (!auth.state) return to.detour(login);
          if (!terms.value) return to.detour(accept);
          return null;
        },
      );
      await app(tester, nav);
      nav.goUrl('/orders/1');
      await tester.pumpAndSettle();
      auth.signIn();
      await tester.pumpAndSettle();
      expect(find.text('terms'), findsOneWidget);
      expect(nav.detourFrom, Uri.parse('/orders/1'));
      terms.value = true;
      await tester.pumpAndSettle();
      expect(nav.location, '/orders/1');

      for (final evil in ['//evil.example/x', 'https://evil.example/']) {
        nav.go(login.withQuery({'from': evil}));
        await tester.pumpAndSettle();
        expect(nav.detourFrom, isNull, reason: evil);
      }
    });
  });

  group('leave guards', () {
    late Screen home;
    setUp(() => home = Screen('/', () => page('home')));

    testWidgets('a screen can refuse back, go, backTo and browser back', (
      tester,
    ) async {
      var allow = false;
      final asked = <Uri?>[];
      final edit = Screen(
        '/edit',
        () => page('edit'),
        leave: (to) {
          asked.add(to);
          return allow;
        },
      );
      final other = Screen('/other', () => page('other'));
      final nav = Nav(screens: [home, edit, other]);
      await app(tester, nav);
      final entryHome = nav.routerDelegate.currentConfiguration!;
      final result = nav.push<String>(edit);
      await tester.pumpAndSettle();

      expect(await nav.back('x'), isTrue); // handled: the screen said no
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);
      expect(asked.last, Uri.parse('/'));

      await tester.binding.handlePopRoute(); // system back
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);

      nav.go(other);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);
      expect(asked.last, Uri.parse('/other'));

      expect(nav.backTo(home), isTrue);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);

      // The browser goes back: the screen stays and the URL is put back.
      await nav.routerDelegate.setNewRoutePath(entryHome);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);
      expect(nav.routeInformationProvider.value.uri.path, '/edit');

      allow = true;
      await nav.back('done');
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(await result, 'done');
    });

    testWidgets('an async check waits for the answer', (tester) async {
      var answer = Completer<bool>();
      final edit = Screen(
        '/edit',
        () => page('edit'),
        leave: (_) {
          return answer.future;
        },
      );
      final other = Screen('/other', () => page('other'));
      final nav = Nav(screens: [home, edit, other]);
      await app(tester, nav);
      final result = nav.push<String>(edit);
      await tester.pumpAndSettle();

      await nav.back('first');
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);
      answer.complete(false);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);

      answer = Completer<bool>();
      await nav.back('second');
      await tester.pumpAndSettle();
      answer.complete(true);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(await result, 'second');

      unawaited(nav.push(edit));
      await tester.pumpAndSettle();
      answer = Completer<bool>();
      nav.go(other);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit']);
      answer.complete(true);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/other']);
    });

    testWidgets('a LeaveGuard asks only while enabled', (tester) async {
      final dirty = false.cell;
      var asked = 0;
      final form = Screen(
        '/form',
        () => Watch(
          (_) => LeaveGuard(
            enabled: dirty.value,
            check: (_) {
              asked++;
              return false;
            },
            child: page('form'),
          ),
        ),
      );
      final nav = Nav(screens: [home, form]);
      await app(tester, nav);
      unawaited(nav.push(form));
      await tester.pumpAndSettle();
      dirty.value = true;
      await tester.pump();
      await nav.back();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/form']);
      nav.go(home);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/form']);
      expect(asked, 2);

      dirty.value = false;
      await tester.pump();
      await nav.back();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(asked, 2);
    });

    testWidgets('a guard redirect after a store change does not ask', (
      tester,
    ) async {
      final auth = Auth()..signIn();
      final login = Screen('/login', () => page('login'));
      final edit = Screen('/edit', () => page('edit'), leave: (_) => false);
      final nav = Nav(
        screens: [login, home, edit],
        guard: (to) => auth.state || identical(to.screen, login) ? null : login,
      );
      await app(tester, nav);
      unawaited(nav.push(edit));
      await tester.pumpAndSettle();
      auth.signOut();
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });

    testWidgets('a tab reset asks the screens it closes', (tester) async {
      var allow = false;
      final feed = Screen(
        '/feed',
        () => page('feed'),
        children: [Screen('post', () => page('post'), leave: (_) => allow)],
      );
      final post = feed.children.single as Screen;
      final me = Screen('/me', () => page('me'));
      final nav = Nav(
        screens: [
          Tabs(tabs: [feed, me], builder: tabBar),
        ],
        initial: '/feed',
      );
      await app(tester, nav);
      unawaited(nav.push(post));
      await tester.pumpAndSettle();
      await tester.tap(find.text('tab 0*'));
      await tester.pumpAndSettle();
      expect(nav.location, '/feed/post');
      // Switching tabs does not close it, so it is not asked.
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/me');
      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      allow = true;
      await tester.tap(find.text('tab 0*'));
      await tester.pumpAndSettle();
      expect(nav.location, '/feed');
    });

    testWidgets('a LeaveGuard in a dialog asks before it closes', (
      tester,
    ) async {
      var allow = false;
      final nav = Nav(screens: [home]);
      await app(tester, nav);
      final result = nav.dialog<String>(
        LeaveGuard(check: (to) => allow, child: const Text('dialog')),
      );
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('dialog'), findsOneWidget);
      allow = true;
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('dialog'), findsNothing);
      expect(await result, isNull);
    });
  });

  group('tabs with parameters and other containers', () {
    final home = Screen('/', () => page('home'));
    final members = Screen1<int>('members', (id) => page('members of $id'));
    final team = Screen1<int>(
      '/teams/:id',
      (id) => page('team $id'),
      children: [members],
    );
    final other = Screen1<int>('/other/:id', (id) => page('other $id'));

    testWidgets('a tab root may have path parameters', (tester) async {
      final nav = Nav(
        screens: [
          Tabs(
            tabs: [home, team],
            builder: tabBar,
            initialOf: (i) => i == 1 ? team(7) : null,
          ),
          other,
        ],
      );
      await app(tester, nav);
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/teams/7');
      expect(find.text('team 7'), findsOneWidget);

      nav.goUrl('/teams/9/members');
      await tester.pumpAndSettle();
      expect(nav.stack, ['/teams/9', '/teams/9/members']);
      expect(find.text('tab 1*'), findsOneWidget);

      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/teams/9/members'); // the tab kept its stack
    });

    testWidgets('select(i, to) opens a tab at a screen of that tab', (
      tester,
    ) async {
      late TabsView view;
      final nav = Nav(
        screens: [
          Tabs(
            tabs: [home, team],
            builder: (context, tabs) {
              view = tabs;
              return tabBar(context, tabs);
            },
          ),
          other,
        ],
      );
      await app(tester, nav);
      expect(view.isOpen(1), isFalse);
      expect(() => view.select(1), throwsStateError); // no initialOf
      view.select(1, members(3));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/teams/3', '/teams/3/members']);
      expect(view.isOpen(1), isTrue);
      expect(() => view.select(0, team(1)), throwsArgumentError);
      expect(() => view.select(1, other(1)), throwsArgumentError);
    });

    testWidgets('a PageView container keeps every tab and restores', (
      tester,
    ) async {
      final feed = Screen('/feed', () => const CounterPage('feed'));
      final me = Screen('/me', () => const CounterPage('me'));
      Nav make() => Nav(
        initial: '/feed',
        screens: [
          Tabs(
            tabs: [feed, me],
            lazy: false,
            builder: tabBar,
            container: (context, tabs, children) => Pager(
              index: tabs.index,
              onPage: tabs.select,
              children: children,
            ),
          ),
        ],
      );
      final nav = make();
      await app(tester, nav, restoration: 'app');
      await tester.tap(find.text('add feed'));
      await tester.pump();

      // Swipe to the second tab: it was opened with the tabs (lazy: false).
      await tester.drag(find.byType(PageView), const Offset(-500, 0));
      await tester.pumpAndSettle();
      expect(nav.location, '/me');
      expect(find.text('tab 1*'), findsOneWidget);
      await tester.tap(find.text('add me'));
      await tester.pump();
      await tester.tap(find.text('add me'));
      await tester.pump();

      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      expect(find.text('feed 1'), findsOneWidget); // state kept
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(find.text('me 2'), findsOneWidget);

      await tester.restartAndRestore();
      await tester.pumpAndSettle();
      expect(nav.location, '/me');
      expect(find.text('tab 1*'), findsOneWidget);
    });

    testWidgets('a container may build only the selected tab', (tester) async {
      final feed = Screen('/feed', () => page('feed'));
      final me = Screen(
        '/me',
        () => page('me'),
        children: [Screen('settings', () => page('settings'))],
      );
      final nav = Nav(
        initial: '/feed',
        screens: [
          Tabs(
            tabs: [feed, me],
            builder: tabBar,
            container: (context, tabs, children) => children[tabs.index],
          ),
        ],
      );
      await app(tester, nav);
      expect(find.text('feed'), findsOneWidget);
      nav.goUrl('/me/settings');
      await tester.pumpAndSettle();
      expect(find.text('settings'), findsOneWidget);
      expect(find.text('feed'), findsNothing);
      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      expect(find.text('feed'), findsOneWidget);
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/me/settings');
    });
  });

  group('typed query parameters', () {
    final pageNo = Query<int>('page', defaultValue: 1);
    final sort = Query<Sort>(
      'sort',
      defaultValue: Sort.name,
      param: Param.of(Sort.values),
    );
    final tags = Query.list<String>('tag');
    final search = Query<String?>('q');
    final id = Query<int>('id'); // required
    final ratio = Query<double>('r', defaultValue: 1.0);

    testWidgets('typed, validated, with defaults', (tester) async {
      final list = Screen(
        '/list',
        () => Builder(
          builder: (context) => page(
            'page ${context.param(pageNo)} sort ${context.param(sort).name} '
            'tags ${context.param(tags)} q ${context.param(search)} '
            'r ${context.param(ratio)}',
          ),
        ),
        query: [pageNo, sort, tags, search, ratio],
      );
      final needs = Screen(
        '/needs',
        () => Builder(builder: (context) => page('id ${context.param(id)}')),
        query: [id],
      );
      final nav = Nav(
        screens: [Screen('/', () => page('home')), list, needs],
        notFound: (uri) => page('missing $uri'),
      );
      await app(tester, nav);

      nav.goUrl('/list');
      await tester.pumpAndSettle();
      expect(
        find.text('page 1 sort name tags [] q null r ${1.0}'),
        findsOneWidget,
      );
      nav.goUrl('/list?page=3&sort=date&tag=a&tag=b&q=hi&r=2.5&utm=x');
      await tester.pumpAndSettle();
      expect(
        find.text('page 3 sort date tags [a, b] q hi r 2.5'),
        findsOneWidget,
      );
      expect(nav.param(pageNo), 3);
      expect(nav.param(tags), ['a', 'b']);

      for (final bad in [
        '/list?page=x',
        '/list?page=03',
        '/list?page=%2B3',
        '/list?sort=size',
        '/list?tag=a&page=1.0',
        '/list?r=1e2',
        '/needs',
        '/needs?id=',
      ]) {
        nav.goUrl(bad);
        await tester.pumpAndSettle();
        expect(find.textContaining('missing'), findsOneWidget, reason: bad);
      }
      nav.goUrl('/needs?id=4');
      await tester.pumpAndSettle();
      expect(find.text('id 4'), findsOneWidget);
    });

    testWidgets('written typed; defaults are left out of the URL', (
      tester,
    ) async {
      final list = Screen('/list', () => page('list'), query: [pageNo, tags]);
      final item = Screen1<int>('/item/:n', (n) => page('item $n'));
      final nav = Nav(screens: [Screen('/', () => page('home')), list, item]);
      await app(tester, nav);
      nav.go(list.withParam(pageNo, 2).withParam(sort, Sort.date));
      await tester.pumpAndSettle();
      expect(nav.location, '/list?page=2&sort=date');
      nav.go(list.withParam(pageNo, 1));
      await tester.pumpAndSettle();
      expect(nav.location, '/list');
      nav.go(list.withParam(tags, ['x', 'y z']));
      await tester.pumpAndSettle();
      expect(nav.location, '/list?tag=x&tag=y+z');
      expect(nav.param(tags), ['x', 'y z']);
      nav.go(item(3).withParam(search, 'a&b').withParam(search, null));
      await tester.pumpAndSettle();
      expect(nav.location, '/item/3');
      nav.go(Destination.url('/item/4').withParam(pageNo, 5));
      await tester.pumpAndSettle();
      expect(nav.location, '/item/4?page=5');
    });

    testWidgets('guards read typed values; unlisted screens fall back', (
      tester,
    ) async {
      final seen = <int>[];
      final free = Screen(
        '/free',
        () => Builder(
          builder: (context) => page('free ${context.param(pageNo)}'),
        ),
        guard: (to) {
          seen.add(to.param(pageNo));
          return null;
        },
      );
      final nav = Nav(screens: [Screen('/', () => page('home')), free]);
      await app(tester, nav);
      nav.goUrl('/free?page=7');
      await tester.pumpAndSettle();
      nav.goUrl('/free?page=oops'); // not listed: reads as the default
      await tester.pumpAndSettle();
      expect(find.text('free 1'), findsOneWidget);
      expect(seen, [7, 1]);
      expect(() => nav.param(id), throwsStateError);
    });

    test('a type without a reader fails at once', () {
      expect(() => Query<Uri>('u'), throwsArgumentError);
      expect(() => Query.list<Uri>('u'), throwsArgumentError);
    });
  });

  group('navigation work', () {
    testWidgets(
      'screen views come with the next frame; a test may end at once',
      (tester) async {
        final seen = <String>[];
        Lucia.analytics = _Screens(seen);
        Lucia.analyticsEnabled = true;
        addTearDown(() => Lucia.analytics = null);
        final home = Screen('/', () => page('home'));
        final a = Screen('/a', () => page('a'));
        final nav = Nav(screens: [home, a]);
        await app(tester, nav);
        expect(seen, ['/']);
        nav.go(a);
        await tester.pump(); // the frame that shows /a: not slowed by reports
        expect(seen, ['/']);
        await tester.pump(); // reported with the next frame
        expect(seen, ['/', '/a']);
        nav.go(home); // the test ends with a report still waiting: fine
      },
    );

    testWidgets('a push rebuilds only its own navigator', (tester) async {
      var frames = 0;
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
          Tabs(
            tabs: [feed, me],
            builder: (context, tabs) {
              frames++;
              return tabBar(context, tabs);
            },
          ),
        ],
      );
      await app(tester, nav);
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      final before = frames;
      final pushed = nav.push<int>(post(1));
      await tester.pumpAndSettle();
      await nav.back(5);
      await tester.pumpAndSettle();
      expect(await pushed, 5);
      expect(frames, before); // the tab frame did not rebuild

      nav.goUrl('/me');
      await tester.pumpAndSettle();
      expect(frames, before + 1); // a tab switch does
    });

    testWidgets('a push rebuilds only the new route and the one below it', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final b = Screen('/b', () => page('b'));
      final nav = Nav(screens: [home, a, b]);
      await app(tester, nav);
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      final rebuilt = <String?>[];
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget.runtimeType.toString().startsWith('_ModalScope<')) {
          // ignore: avoid_dynamic_calls
          final route = (element.widget as dynamic).route as Route<Object?>;
          rebuilt.add(route.settings.name);
        }
      };
      try {
        unawaited(nav.push(b));
        await tester.pump();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      // /b is built; / (two below) is left alone.
      expect(rebuilt, contains('/b'));
      expect(rebuilt, isNot(contains('/')));
      await tester.pumpAndSettle();
      expect(find.text('b'), findsOneWidget);
    });

    testWidgets('ModalRoute.isCurrentOf and canPop stay right', (tester) async {
      final seen = <String, (bool?, bool)>{};
      Widget probe(String name) => Builder(
        builder: (context) {
          seen[name] = (
            ModalRoute.isCurrentOf(context),
            ModalRoute.of(context)!.canPop,
          );
          return page(name);
        },
      );
      final home = Screen('/', () => probe('home'));
      final a = Screen('/a', () => probe('a'));
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      expect(seen['home'], (true, false));

      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      expect(seen['home'], (false, false));
      expect(seen['a'], (true, true));

      unawaited(nav.back());
      await tester.pumpAndSettle();
      expect(seen['home'], (true, false));
    });

    testWidgets('a running transition does not rebuild on every frame', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      var motions = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget.runtimeType.toString().endsWith('Motion')) {
          motions++;
        }
      };
      var frames = 0;
      try {
        unawaited(nav.push(a));
        frames = await tester.pumpAndSettle(
          const Duration(microseconds: 16667),
        );
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(frames, greaterThan(20)); // the 450 ms Android transition
      // Built for the new page and the one under it, then again only when
      // the animations start or stop: not once per frame.
      expect(motions, lessThan(8));
      expect(find.text('a'), findsOneWidget);
    });

    testWidgets('an Android transition rebuilds no widget of its own', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      for (final open in [true, false]) {
        unawaited(open ? nav.push(a) : nav.back());
        await tester.pump();
        // After the first frame, each frame rebuilds only Flutter's own
        // transition listener in each of the two routes (and the focus
        // scopes once, as focus moves): the motion is painted, not built.
        var rebuilt = 0;
        debugOnRebuildDirtyWidget = (_, _) => rebuilt++;
        try {
          for (var i = 0; i < 20; i++) {
            await tester.pump(const Duration(milliseconds: 16));
          }
        } finally {
          debugOnRebuildDirtyWidget = null;
        }
        expect(rebuilt, lessThanOrEqualTo(2 * 20 + 4), reason: 'open: $open');
        await tester.pumpAndSettle();
      }
      expect(nav.stack, ['/']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('a push or pop does not rebuild the barriers of the pages', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final b = Screen('/b', () => page('b'));
      final nav = Nav(screens: [home, a, b]);
      await app(tester, nav);
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      final built = Expando<bool>();
      var barriers = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        if (element.widget is ModalBarrier && built[element] == true) {
          barriers++;
        }
        built[element] = true;
      };
      try {
        for (final open in [true, false]) {
          unawaited(open ? nav.push(b) : nav.back());
          await tester.pumpAndSettle();
        }
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(barriers, 0);
      expect(nav.stack, ['/', '/a']);
    });

    testWidgets('a push in a tab leaves the tab\'s hero scope alone', (
      tester,
    ) async {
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
          Tabs(tabs: [feed, me], builder: tabBar),
        ],
      );
      await app(tester, nav);
      var scopes = 0;
      debugOnRebuildDirtyWidget = (element, _) {
        final widget = element.widget;
        if (widget is HeroControllerScope && widget.controller != null) {
          scopes++;
        }
      };
      try {
        unawaited(nav.push(post(1)));
        await tester.pump();
        unawaited(nav.back());
        await tester.pump();
      } finally {
        debugOnRebuildDirtyWidget = null;
      }
      expect(scopes, 0);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/feed']);
    });

    testWidgets('a page pushed in a tab without heroes is staged as Flutter does', (
      tester,
    ) async {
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
          Tabs(tabs: [feed, me], builder: tabBar),
        ],
      );
      await app(tester, nav);
      unawaited(nav.push(post(1)));
      await tester.pump();
      // Offstage for its first frame, as with Flutter's hero controller.
      expect(find.text('post 1'), findsNothing);
      expect(find.text('post 1', skipOffstage: false), findsOneWidget);
      await tester.pump();
      expect(find.text('post 1'), findsOneWidget);
      await tester.pumpAndSettle();
      unawaited(nav.back());
      await tester.pumpAndSettle();
      expect(nav.stack, ['/feed']);
    });

    testWidgets('heroes in a tab still fly on push and pop', (tester) async {
      Widget shuttle(
        BuildContext context,
        Animation<double> animation,
        HeroFlightDirection direction,
        BuildContext from,
        BuildContext to,
      ) => const Text('shuttle');
      final feed = Screen(
        '/feed',
        () => const Hero(tag: 'h', child: SizedBox(width: 10, height: 10)),
        children: [
          Screen1<int>(
            'post/:id',
            (id) => Align(
              alignment: Alignment.bottomRight,
              child: Hero(
                tag: 'h',
                flightShuttleBuilder: shuttle,
                child: Text('post $id'),
              ),
            ),
          ),
        ],
      );
      final post = feed.children.single as Screen1<int>;
      final me = Screen('/me', () => page('me'));
      final nav = Nav(
        initial: '/feed',
        screens: [
          Tabs(tabs: [feed, me], builder: tabBar),
        ],
      );
      await app(tester, nav);
      unawaited(nav.push(post(1)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('shuttle'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(find.text('shuttle'), findsNothing);
      unawaited(nav.back());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('shuttle'), findsOneWidget);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/feed']);
    });

    testWidgets('off the web, navigation sends the platform nothing', (
      tester,
    ) async {
      final calls = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        (call) async {
          calls.add(call.method);
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.navigation,
          null,
        ),
      );
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      expect(nav.routeInformationProvider.value.uri.path, '/a');
      expect(calls, isEmpty); // the platform ignores locations here
    }, skip: kIsWeb);

    testWidgets('back shows in the next frame', (tester) async {
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final nav = Nav(screens: [home, a]);
      await app(tester, nav);
      final result = nav.push<int>(a);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsNothing); // covered: offstage
      unawaited(nav.back(3));
      await tester.pump();
      expect(find.text('home'), findsOneWidget); // the pop transition runs
      await tester.pumpAndSettle();
      expect(await result, 3);
      expect(find.text('a'), findsNothing);
    });

    testWidgets('browser back keeps the screens that stay', (tester) async {
      final home = Screen('/', () => const CounterPage('home'));
      final a = Screen('/a', () => page('a'));
      final b = Screen('/b', () => page('b'));
      final nav = Nav(screens: [home, a, b]);
      await app(tester, nav);
      await tester.tap(find.text('add home'));
      await tester.pump();
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      final atA = nav.routerDelegate.currentConfiguration!;
      unawaited(nav.push(b));
      await tester.pumpAndSettle();
      await nav.routerDelegate.setNewRoutePath(atA);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a']);
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.text('home 1'), findsOneWidget); // home kept its state
    });
  });
}

class _Screens extends Analytics {
  _Screens(this.seen);
  final List<String> seen;
  @override
  void screen(String name) => seen.add(name);
}

/// A PageView that follows the selected tab (widgets only).
class Pager extends StatefulWidget {
  const Pager({
    super.key,
    required this.index,
    required this.onPage,
    required this.children,
  });

  final int index;
  final void Function(int index) onPage;
  final List<Widget> children;

  @override
  State<Pager> createState() => _PagerState();
}

class _PagerState extends State<Pager> {
  late final controller = PageController(initialPage: widget.index);

  @override
  void didUpdateWidget(Pager oldWidget) {
    super.didUpdateWidget(oldWidget);
    final page = controller.hasClients ? controller.page?.round() : null;
    if (page != null && page != widget.index) {
      controller.jumpToPage(widget.index);
    }
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PageView(
    controller: controller,
    onPageChanged: widget.onPage,
    children: widget.children,
  );
}
