// lucia_router: FR-54..68.
import 'dart:async';

import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/rendering.dart' show OpacityLayer;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

enum Color { red, blue }

class Auth extends Store<bool> {
  Auth() : super(false);
  void signIn() => set(true);
  void signOut() => set(false);
}

class Checkout extends Store<int> implements Disposable {
  Checkout() : super(0);
  static int created = 0;
  static int disposed = 0;
  void add() => set(state + 1);
  @override
  void dispose() {
    disposed++;
    super.dispose();
  }
}

class Shots extends Analytics {
  final screens = <String>[];
  @override
  void screen(String name) => screens.add(name);
}

class Crashes extends CrashReporter {
  final errors = <String>[];
  @override
  void record(
    Object error,
    StackTrace? stack, {
    bool fatal = false,
    String? reason,
    Map<String, Object?>? context,
  }) => errors.add('$reason: $error');
}

const white = ui.Color(0xFFFFFFFF);

Widget page(String text, [List<Widget> extra = const []]) =>
    Frame(body: Column(children: [Text(text), ...extra]));

/// An opaque page with an optional bar under it (widgets only).
class Frame extends StatelessWidget {
  const Frame({super.key, required this.body, this.bottomNavigationBar});
  final Widget body;
  final Widget? bottomNavigationBar;
  @override
  Widget build(BuildContext context) => ColoredBox(
    color: white,
    child: Column(
      children: [
        Expanded(child: body),
        ?bottomNavigationBar,
      ],
    ),
  );
}

/// A tappable label (widgets only).
class Button extends StatelessWidget {
  const Button({super.key, required this.onPressed, required this.child});
  final VoidCallback onPressed;
  final Widget child;
  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onPressed,
    child: Padding(padding: const EdgeInsets.all(8), child: child),
  );
}

/// A centred dialog box (widgets only).
class DialogBox extends StatelessWidget {
  const DialogBox({super.key, required this.content});
  final Widget content;
  @override
  Widget build(BuildContext context) => Center(
    child: ColoredBox(
      color: white,
      child: Padding(padding: const EdgeInsets.all(24), child: content),
    ),
  );
}

class CounterPage extends StatefulWidget {
  const CounterPage(this.label, {super.key});
  final String label;
  @override
  State<CounterPage> createState() => _CounterPageState();
}

class _CounterPageState extends State<CounterPage> {
  int count = 0;
  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text('${widget.label} $count'),
      Button(
        onPressed: () => setState(() => count++),
        child: Text('add ${widget.label}'),
      ),
    ],
  );
}

Future<void> app(WidgetTester tester, Nav nav, {String? restoration}) async {
  addTearDown(nav.dispose);
  await tester.pumpWidget(
    WidgetsApp.router(
      color: white,
      routerConfig: nav,
      restorationScopeId: restoration,
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  test('a Nav never shown can be disposed without a Flutter binding', () {
    final nav = Nav(screens: [Screen('/', () => const SizedBox())]);
    expect(nav.dispose, returnsNormally);
  });

  testWidgets('disposing while a screen with stores is open is quiet', (
    tester,
  ) async {
    final checkout = Screen(
      '/checkout',
      () => page('checkout'),
      stores: [Checkout.new],
    );
    final nav = Nav(screens: [Screen('/', () => page('home')), checkout]);
    await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
    await tester.pumpAndSettle();
    nav.go(checkout);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    nav.dispose();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  setUp(() {
    Lucia.analytics = null;
    Lucia.crashes = null;
    Lucia.analyticsEnabled = true;
  });

  group('FR-54 typed screens', () {
    final home = Screen('/', () => page('home'));
    final user = Screen1<int>(
      '/users/:id',
      (id) => page('user $id (${id.runtimeType})'),
      children: [
        Screen2<int, String>(
          'posts/:slug',
          (id, slug) => page('post $id/$slug'),
        ),
      ],
    );
    final post = user.children.single as Screen2<int, String>;
    final color = Screen1<Color>(
      '/colors/:c',
      (c) => page('color ${c.name}'),
      param: Param.of(Color.values),
    );
    final flag = Screen2<bool, double>(
      '/flag/:on/:size',
      (on, size) => page('flag $on $size'),
    );

    testWidgets('typed destinations, parsed parameters, parent stack', (
      tester,
    ) async {
      final nav = Nav(screens: [home, user, color, flag]);
      await app(tester, nav);
      expect(find.text('home'), findsOneWidget);

      nav.go(user(42));
      await tester.pumpAndSettle();
      expect(find.text('user 42 (int)'), findsOneWidget);
      expect(nav.location, '/users/42');

      nav.go(post(42, 'hello world'));
      await tester.pumpAndSettle();
      expect(find.text('post 42/hello world'), findsOneWidget);
      expect(nav.stack, ['/users/42', '/users/42/posts/hello%20world']);

      nav.go(color(Color.blue));
      await tester.pumpAndSettle();
      expect(find.text('color blue'), findsOneWidget);

      nav.goUrl('/flag/true/1.5');
      await tester.pumpAndSettle();
      expect(find.text('flag true 1.5'), findsOneWidget);
    });

    testWidgets('a bad parameter or unknown path shows not found', (
      tester,
    ) async {
      final nav = Nav(
        screens: [home, user, color],
        notFound: (uri) => page('missing ${uri.path}'),
      );
      await app(tester, nav);
      nav.goUrl('/users/abc');
      await tester.pumpAndSettle();
      expect(find.text('missing /users/abc'), findsOneWidget);
      nav.goUrl('/colors/green');
      await tester.pumpAndSettle();
      expect(find.text('missing /colors/green'), findsOneWidget);
      nav.goUrl('/nowhere');
      await tester.pumpAndSettle();
      expect(find.text('missing /nowhere'), findsOneWidget);
    });

    testWidgets('a parameter may contain a slash', (tester) async {
      final file = Screen1<String>('/files/:path', (p) => page('file $p'));
      final nav = Nav(screens: [home, file]);
      await app(tester, nav);
      nav.go(file('docs/a b.txt'));
      await tester.pumpAndSettle();
      expect(nav.location, '/files/docs%2Fa%20b.txt');
      expect(find.text('file docs/a b.txt'), findsOneWidget);
    });

    testWidgets('static segments win over parameters', (tester) async {
      final nav = Nav(
        screens: [
          home,
          Screen1<String>('/u/:name', (n) => page('name $n')),
          Screen('/u/me', () => page('me')),
        ],
      );
      await app(tester, nav);
      nav.goUrl('/u/me');
      await tester.pumpAndSettle();
      expect(find.text('me'), findsOneWidget);
      nav.goUrl('/u/ana');
      await tester.pumpAndSettle();
      expect(find.text('name ana'), findsOneWidget);
    });

    test('bad configuration fails when the Nav is created', () {
      Matcher says(String text) => throwsA(
        isA<ArgumentError>().having((e) => '$e', 'message', contains(text)),
      );
      expect(
        () => Nav(screens: [Screen1<int>('/a', (_) => page('a'))]),
        says('has 0 parameter(s) but its screen is a Screen1<int> (1)'),
      );
      expect(
        () => Nav(screens: [Screen('a', () => page('a'))]),
        says('must start with "/"'),
      );
      expect(
        () => Nav(
          screens: [
            Screen(
              '/a',
              () => page('a'),
              children: [Screen('/b', () => page('b'))],
            ),
          ],
        ),
        says('must be relative'),
      );
      expect(
        () => Nav(
          screens: [
            Screen1<int>('/x/:a', (_) => page('a')),
            Screen1<String>('/x/:b', (_) => page('b')),
          ],
        ),
        says('two screens have the path'),
      );
      expect(
        () => Nav(screens: [Screen1<Uri>('/x/:u', (_) => page('u'))]),
        says('without a built-in reader'),
      );
    });
  });

  group('FR-55 navigation and results', () {
    late Screen home;
    late Screen1<int> edit;
    setUp(() {
      home = Screen('/', () => page('home'));
      edit = Screen1<int>(
        '/edit/:id',
        (id) => Builder(
          builder: (context) => page('edit $id', [
            Button(
              onPressed: () => Navigator.of(context).pop('saved $id'),
              child: const Text('save'),
            ),
          ]),
        ),
      );
    });

    testWidgets('push completes with nav.back or Navigator.pop', (
      tester,
    ) async {
      final nav = Nav(screens: [home, edit]);
      await app(tester, nav);

      expect(nav.canBack, isFalse);
      final first = nav.push<String>(edit(1));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/edit/1']);
      expect(nav.canBack, isTrue);
      await nav.back('done');
      await tester.pumpAndSettle();
      expect(await first, 'done');
      expect(nav.stack, ['/']);

      final second = nav.push<String>(edit(2));
      await tester.pumpAndSettle();
      await tester.tap(find.text('save'));
      await tester.pumpAndSettle();
      expect(await second, 'saved 2');
      expect(nav.location, '/');
    });

    testWidgets('go and replace end a waiting push with null', (tester) async {
      final nav = Nav(screens: [home, edit]);
      await app(tester, nav);
      final waiting = nav.push<String>(edit(1));
      await tester.pumpAndSettle();
      final replaced = nav.replace<String>(edit(2));
      await tester.pumpAndSettle();
      expect(await waiting, isNull);
      expect(nav.stack, ['/', '/edit/2']);
      nav.go(home);
      await tester.pumpAndSettle();
      expect(await replaced, isNull);
      expect(nav.stack, ['/']);
    });

    testWidgets('context.nav, query and extra', (tester) async {
      late BuildContext seen;
      final search = Screen(
        '/search',
        () => Builder(
          builder: (context) {
            seen = context;
            return page(
              'q=${context.query['q']} extra=${context.extra<int>()}',
            );
          },
        ),
      );
      final nav = Nav(screens: [home, search]);
      await app(tester, nav);
      nav.goUrl('/search?q=shoes', extra: 7);
      await tester.pumpAndSettle();
      expect(find.text('q=shoes extra=7'), findsOneWidget);
      expect(seen.nav, same(nav));
      expect(nav.query, {'q': 'shoes'});
      nav.go(search.withQuery({'q': 'hats'}));
      await tester.pumpAndSettle();
      expect(find.text('q=hats extra=null'), findsOneWidget);
    });

    testWidgets('a push replaced before it was shown ends with null', (
      tester,
    ) async {
      final nav = Nav(screens: [home, edit]);
      await app(tester, nav);
      Object? got = 'waiting';
      unawaited(nav.push<String>(edit(1)).then((v) => got = v));
      nav.go(home); // same frame: edit 1 never got a route
      await tester.pumpAndSettle();
      expect(got, isNull);
    });

    testWidgets('backTo closes screens above', (tester) async {
      final nav = Nav(screens: [home, edit]);
      await app(tester, nav);
      unawaited(nav.push(edit(1)));
      unawaited(nav.push(edit(2)));
      final top = nav.push<String>(edit(3));
      await tester.pumpAndSettle();
      expect(nav.backTo(home), isTrue);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(await top, isNull);
      expect(nav.backTo(edit), isFalse);
    });

    testWidgets('PopScope can stop back', (tester) async {
      final locked = Screen(
        '/locked',
        () => const PopScope(canPop: false, child: Text('locked')),
      );
      final nav = Nav(screens: [home, locked]);
      await app(tester, nav);
      unawaited(nav.push(locked));
      await tester.pumpAndSettle();
      expect(await nav.back(), isTrue);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/locked']);
    });
  });

  group('FR-56 deep links', () {
    testWidgets('the first location builds the parent stack', (tester) async {
      final shop = Screen(
        '/shop',
        () => page('shop'),
        children: [
          Screen1<int>(
            'item/:id',
            (id) => page('item $id'),
            children: [Screen1<int>('reviews', (id) => page('reviews $id'))],
          ),
        ],
      );
      final nav = Nav(screens: [shop], initial: '/shop/item/3/reviews');
      await app(tester, nav);
      expect(find.text('reviews 3'), findsOneWidget);
      expect(nav.stack, ['/shop', '/shop/item/3', '/shop/item/3/reviews']);
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.text('item 3'), findsOneWidget);
    });
  });

  group('FR-57 history', () {
    final home = Screen('/', () => page('home'));
    final a = Screen('/a', () => page('a'));
    final b = Screen('/b', () => page('b'));

    testWidgets('a history entry brings back the exact stack', (tester) async {
      final nav = Nav(screens: [home, a, b]);
      await app(tester, nav);
      unawaited(nav.push(a));
      unawaited(nav.push(b));
      await tester.pumpAndSettle();
      final entry = nav.routerDelegate.currentConfiguration!;
      expect(entry.uri.path, '/b');

      nav.go(home);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);

      // The browser's back/forward or a refresh hands the entry back.
      await nav.routerDelegate.setNewRoutePath(entry);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a', '/b']);
      expect(find.text('b'), findsOneWidget);
    });

    testWidgets('pushes add history entries, replace replaces', (tester) async {
      final reports = <(String, bool)>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.navigation,
        (call) async {
          if (call.method == 'routeInformationUpdated') {
            final args = call.arguments as Map<Object?, Object?>;
            reports.add((args['uri']! as String, args['replace']! as bool));
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.navigation,
          null,
        ),
      );
      final nav = Nav(screens: [home, a, b]);
      await app(tester, nav);
      reports.clear();
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      unawaited(nav.replace(b));
      await tester.pumpAndSettle();
      nav.screens = [home, a];
      await tester.pumpAndSettle();
      expect(reports, [('/a', false), ('/b', true), ('/b', true)]);
    }, skip: !kIsWeb); // the platform hears locations on the web only
  });

  group('FR-58 guards', () {
    testWidgets('redirects, and re-runs when a store it read changes', (
      tester,
    ) async {
      final auth = Auth();
      late final Screen login;
      final home = Screen('/', () => page('home'));
      login = Screen('/login', () => page('login'));
      final nav = Nav(
        screens: [home, login],
        guard: (to) {
          final atLogin = identical(to.screen, login);
          if (!auth.state) return atLogin ? null : login;
          return atLogin ? home : null;
        },
      );
      await app(tester, nav);
      expect(find.text('login'), findsOneWidget);

      auth.signIn(); // no navigation call: the guard follows the store
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
      expect(nav.location, '/');

      auth.signOut();
      await tester.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);
    });

    testWidgets('screen guards run parents first; stay cancels', (
      tester,
    ) async {
      final calls = <String>[];
      final home = Screen('/', () => page('home'));
      final admin = Screen(
        '/admin',
        () => page('admin'),
        guard: (to) {
          calls.add('admin');
          return null;
        },
        children: [
          Screen(
            'danger',
            () => page('danger'),
            guard: (to) {
              calls.add('danger');
              return Nav.stay;
            },
          ),
        ],
      );
      final danger = admin.children.single as Screen;
      final nav = Nav(
        screens: [home, admin],
        guard: (to) {
          calls.add('nav');
          return null;
        },
      );
      await app(tester, nav);
      calls.clear();
      final result = nav.push<String>(danger);
      await tester.pumpAndSettle();
      expect(calls, ['nav', 'admin', 'danger']);
      expect(await result, isNull);
      expect(nav.stack, ['/']);
    });

    testWidgets('async guards: loading first, then the answer', (tester) async {
      final gate = Completer<Destination?>();
      final home = Screen('/', () => page('home'));
      final nav = Nav(
        screens: [home],
        guard: (to) => gate.future,
        loading: const Directionality(
          textDirection: TextDirection.ltr,
          child: Text('wait'),
        ),
      );
      addTearDown(nav.dispose);
      await tester.pumpWidget(
        WidgetsApp.router(color: white, routerConfig: nav),
      );
      expect(find.text('wait'), findsOneWidget);
      gate.complete(null);
      await tester.pumpAndSettle();
      expect(find.text('home'), findsOneWidget);
    });

    testWidgets('a store change does not cancel a waiting navigation', (
      tester,
    ) async {
      final auth = Auth();
      final gate = Completer<Destination?>();
      final home = Screen('/', () => page('home'));
      final slow = Screen(
        '/slow',
        () => page('slow'),
        guard: (to) => gate.future,
      );
      final nav = Nav(
        screens: [home, slow],
        guard: (to) => auth.state ? null : null, // reads auth
      );
      await app(tester, nav);
      final result = nav.push<String>(slow);
      auth.signIn(); // re-runs the guards of the current screen
      await tester.pumpAndSettle();
      gate.complete(null);
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/slow']);
      await nav.back('ok');
      expect(await result, 'ok');
    });

    testWidgets('a store change with the same answer keeps the stack', (
      tester,
    ) async {
      final auth = Auth();
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final nav = Nav(
        screens: [home, a],
        guard: (to) => auth.state ? null : null,
      );
      await app(tester, nav);
      unawaited(nav.push(a));
      await tester.pumpAndSettle();
      auth.signIn();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a']);
    });

    testWidgets('at most ${Nav.redirectLimit} redirects are followed', (
      tester,
    ) async {
      var calls = 0;
      late final Screen1<int> step;
      step = Screen1<int>(
        '/step/:n',
        (n) => page('step $n'),
        guard: (to) {
          calls++;
          return step((to.args.single! as int) + 1);
        },
      );
      final nav = Nav(screens: [Screen('/', () => page('home')), step]);
      await app(tester, nav);
      nav.go(step(0));
      await tester.pumpAndSettle();
      expect(calls, Nav.redirectLimit + 1);
      expect(find.text('Page not found'), findsOneWidget);
    });

    testWidgets('guards after an async guard still run', (tester) async {
      final home = Screen('/', () => page('home'));
      final login = Screen('/login', () => page('login'));
      final secret = Screen(
        '/secret',
        () => page('secret'),
        guard: (to) => login,
      );
      final nav = Nav(
        screens: [home, login, secret],
        guard: (to) async => null,
      );
      await app(tester, nav);
      nav.go(secret);
      await tester.pumpAndSettle();
      expect(nav.location, '/login');
    });

    testWidgets('a redirect loop stops with the chain', (tester) async {
      final crashes = Crashes();
      Lucia.crashes = crashes;
      late final Screen a;
      late final Screen b;
      a = Screen('/a', () => page('a'), guard: (to) => b);
      b = Screen('/b', () => page('b'), guard: (to) => a);
      final nav = Nav(
        screens: [Screen('/', () => page('home')), a, b],
        notFound: (uri) => page('stopped ${uri.path}'),
      );
      await app(tester, nav);
      nav.go(a);
      await tester.pumpAndSettle();
      expect(find.text('stopped /a'), findsOneWidget);
      expect(
        crashes.errors.single,
        contains('too many redirects: /a → /b → /a'),
      );
    });

    testWidgets('a guard that throws is recorded', (tester) async {
      final crashes = Crashes();
      Lucia.crashes = crashes;
      final broken = Screen(
        '/broken',
        () => page('broken'),
        guard: (to) => throw StateError('no'),
      );
      final nav = Nav(screens: [Screen('/', () => page('home')), broken]);
      await app(tester, nav);
      nav.go(broken);
      await tester.pumpAndSettle();
      expect(find.text('Page not found'), findsOneWidget);
      expect(
        crashes.errors.single,
        'navigation to /broken failed: Bad state: no',
      );
    });
  });

  group('FR-59 screen stores', () {
    testWidgets('stores outlive the exit animation and reach every level', (
      tester,
    ) async {
      Checkout.disposed = 0;
      final home = Screen('/', () => page('home'));
      final top = Screen(
        '/c',
        () => const Text('owner'),
        stores: [Checkout.new],
        children: [
          Screen(
            'one',
            () => const Text('one'),
            children: [
              Screen(
                'two',
                () => Builder(
                  builder: (context) =>
                      Watch((_) => Text('two ${context.of<Checkout>().state}')),
                ),
              ),
            ],
          ),
        ],
      );
      final two = (top.children.single as Screen).children.single as Screen;
      final nav = Nav(screens: [home, top]);
      await app(tester, nav);
      nav.go(two);
      await tester.pumpAndSettle();
      expect(find.text('two 0'), findsOneWidget);

      nav.go(home);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(Checkout.disposed, 0, reason: 'still animating out');
      await tester.pumpAndSettle();
      expect(Checkout.disposed, 1);
    });

    testWidgets('created on show, shared upward, disposed on leave', (
      tester,
    ) async {
      Checkout.disposed = 0;
      final home = Screen('/', () => page('home'));
      final cart = Screen(
        '/cart',
        () => Builder(
          builder: (context) =>
              Watch((_) => Text('cart ${context.of<Checkout>().state}')),
        ),
        stores: [Checkout.new],
        children: [
          Screen(
            'pay',
            () => Builder(
              builder: (context) => Button(
                onPressed: context.of<Checkout>().add,
                child: const Text('pay'),
              ),
            ),
          ),
        ],
      );
      final pay = cart.children.single as Screen;
      final nav = Nav(screens: [home, cart]);
      await app(tester, nav);

      nav.go(pay);
      await tester.pumpAndSettle();
      await tester.tap(find.text('pay'));
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.text('cart 1'), findsOneWidget);

      nav.go(home);
      await tester.pumpAndSettle();
      expect(Checkout.disposed, 1);
    });
  });

  group('FR-60 tabs and shells', () {
    Widget bar(BuildContext context, TabsView tabs) => Frame(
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

    testWidgets('each tab keeps its stack; back goes to the first tab', (
      tester,
    ) async {
      final feed = Screen('/feed', () => const CounterPage('feed'));
      final me = Screen(
        '/me',
        () => const CounterPage('me'),
        children: [Screen('settings', () => const Text('settings'))],
      );
      final settings = me.children.single as Screen;
      final nav = Nav(
        screens: [
          Tabs(tabs: [feed, me], builder: bar),
        ],
        initial: '/feed',
      );
      await app(tester, nav);
      await tester.tap(find.text('add feed'));
      await tester.pump();
      expect(find.text('feed 1'), findsOneWidget);

      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/me');
      unawaited(nav.push(settings));
      await tester.pumpAndSettle();
      expect(find.text('settings'), findsOneWidget);
      expect(find.text('tab 1*'), findsOneWidget); // the bar stays

      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      expect(find.text('feed 1'), findsOneWidget); // state kept
      await tester.tap(find.text('tab 1'));
      await tester.pumpAndSettle();
      expect(nav.location, '/me/settings'); // stack kept

      // The selected tab again: back to its first screen.
      await tester.tap(find.text('tab 1*'));
      await tester.pumpAndSettle();
      expect(nav.location, '/me');

      // Back on a tab's first screen goes to the first tab, then out.
      expect(await nav.back(), isTrue);
      await tester.pumpAndSettle();
      expect(nav.location, '/feed');
      expect(await nav.back(), isFalse);
    });

    testWidgets('push into another tab selects it; hidden tabs sleep', (
      tester,
    ) async {
      final count = 0.cell;
      var feedBuilds = 0;
      final feed = Screen(
        '/feed',
        () => Watch((_) {
          feedBuilds++;
          return Text('feed ${count.value}');
        }),
      );
      final me = Screen(
        '/me',
        () => const Text('me'),
        children: [Screen('edit', () => const Text('edit'))],
      );
      final editMe = me.children.single as Screen;
      final nav = Nav(
        screens: [
          Tabs(tabs: [feed, me], builder: bar),
        ],
        initial: '/feed',
      );
      await app(tester, nav);
      unawaited(nav.push(editMe));
      await tester.pumpAndSettle();
      expect(find.text('tab 1*'), findsOneWidget);
      expect(find.text('edit'), findsOneWidget);

      final before = feedBuilds;
      count.value++; // the feed tab is hidden
      await tester.pumpAndSettle();
      expect(feedBuilds, before);
      await tester.tap(find.text('tab 0'));
      await tester.pumpAndSettle();
      expect(find.text('feed 1'), findsOneWidget); // caught up once shown
    });

    testWidgets('go into a tab from outside selects it', (tester) async {
      final feed = Screen('/feed', () => const Text('feed'));
      final me = Screen('/me', () => const Text('me'));
      final nav = Nav(
        screens: [
          Tabs(tabs: [feed, me], builder: bar),
        ],
        initial: '/feed',
      );
      await app(tester, nav);
      nav.go(me);
      await tester.pumpAndSettle();
      expect(find.text('tab 1*'), findsOneWidget);
      expect(find.text('me'), findsOneWidget);
    });

    testWidgets('a shell frames its screens', (tester) async {
      final a = Screen('/a', () => const Text('a'));
      final b = Screen('/b', () => const Text('b'));
      final nav = Nav(
        screens: [
          Shell(
            builder: (context, child) => Frame(
              body: Column(
                children: [
                  const Text('menu'),
                  Expanded(child: child),
                ],
              ),
            ),
            children: [a, b],
          ),
        ],
        initial: '/a',
      );
      await app(tester, nav);
      expect(find.text('menu'), findsOneWidget);
      unawaited(nav.push(b));
      await tester.pumpAndSettle();
      expect(find.text('menu'), findsOneWidget);
      expect(find.text('b'), findsOneWidget);
      expect(nav.stack, ['/a', '/b']);
    });
  });

  group('FR-61 dialogs, sheets, snack bars', () {
    testWidgets('without a BuildContext, with results', (tester) async {
      final nav = Nav(screens: [Screen('/', () => page('home'))]);
      await app(tester, nav);

      final answer = nav.dialog<String>(
        const DialogBox(content: Text('sure?')),
      );
      await tester.pumpAndSettle();
      expect(find.text('sure?'), findsOneWidget);
      await nav.back('yes');
      await tester.pumpAndSettle();
      expect(await answer, 'yes');

      final picked = nav.sheet<int>(const Text('pick'));
      await tester.pumpAndSettle();
      expect(find.text('pick'), findsOneWidget);
      await nav.back(3);
      await tester.pumpAndSettle();
      expect(await picked, 3);

      nav.snack('Saved');
      await tester.pump();
      expect(find.text('Saved'), findsOneWidget);
    });

    testWidgets('a screen can be a dialog with its own URL', (tester) async {
      final home = Screen('/', () => page('home'));
      final confirm = Screen(
        '/confirm',
        () => const DialogBox(content: Text('confirm?')),
        kind: ScreenKind.dialog,
      );
      final nav = Nav(screens: [home, confirm]);
      await app(tester, nav);
      final result = nav.push<bool>(confirm);
      await tester.pumpAndSettle();
      expect(find.text('confirm?'), findsOneWidget);
      expect(find.text('home'), findsOneWidget); // still under it
      expect(nav.location, '/confirm');
      await nav.back(true);
      await tester.pumpAndSettle();
      expect(await result, isTrue);
    });
  });

  group('FR-62 transitions', () {
    testWidgets('none shows at once; fade takes its duration', (tester) async {
      final home = Screen('/', () => page('home'));
      final now = Screen(
        '/now',
        () => page('now'),
        transition: ScreenTransition.none,
      );
      final slow = Screen(
        '/slow',
        () => page('slow'),
        transition: ScreenTransition.fade,
        duration: const Duration(milliseconds: 500),
      );
      final nav = Nav(screens: [home, now, slow]);
      await app(tester, nav);
      unawaited(nav.push(now));
      await tester.pump();
      await tester.pump();
      expect(find.text('now'), findsOneWidget);
      expect(find.text('home'), findsNothing);

      unawaited(nav.push(slow));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      // Half-way through: the page is painted half faded in.
      final alphas = [
        for (final layer in tester.layers)
          if (layer is OpacityLayer) layer.alpha!,
      ];
      expect(alphas, contains(inExclusiveRange(0, 255)));
      await tester.pumpAndSettle();
    });
  });

  group('FR-64 logged and tracked', () {
    testWidgets('screen views use names, never ids; current is a store', (
      tester,
    ) async {
      final shots = Shots();
      Lucia.analytics = shots;
      final home = Screen('/', () => page('home'), name: 'Home');
      final user = Screen1<int>('/users/:id', (id) => page('user $id'));
      final nav = Nav(screens: [home, user]);
      await app(tester, nav);
      final seen = <String>[];
      final effect = Effect(() => seen.add(nav.current.state.path));
      addTearDown(effect.dispose);
      nav.go(user(42));
      await tester.pumpAndSettle();
      nav.go(user(42)); // already there: nothing new to report
      await tester.pumpAndSettle();
      expect(shots.screens, ['Home', '/users/:id']);
      expect(seen, ['/', '/users/42']);
    });
  });

  group('FR-65 restoration', () {
    testWidgets('the stack comes back after the app is killed', (tester) async {
      final home = Screen('/', () => page('home'));
      final a = Screen('/a', () => page('a'));
      final b = Screen1<int>('/b/:n', (n) => page('b $n'));
      final nav = Nav(screens: [home, a, b]);
      await app(tester, nav, restoration: 'app');
      unawaited(nav.push(a));
      unawaited(nav.push(b(5)));
      await tester.pumpAndSettle();
      await tester.restartAndRestore();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/a', '/b/5']);
      expect(find.text('b 5'), findsOneWidget);
    });
  });

  group('FR-67 screens at runtime', () {
    testWidgets('changing the screens re-matches the location', (tester) async {
      final home = Screen('/', () => page('home'));
      final beta = Screen('/beta', () => page('beta'));
      final nav = Nav(
        screens: [home, beta],
        notFound: (uri) => page('gone ${uri.path}'),
      );
      await app(tester, nav);
      nav.go(beta);
      await tester.pumpAndSettle();
      nav.screens = [home, Screen('/beta', () => page('beta 2'))];
      await tester.pumpAndSettle();
      expect(find.text('beta 2'), findsOneWidget);
      nav.screens = [home];
      await tester.pumpAndSettle();
      expect(find.text('gone /beta'), findsOneWidget);
    });
  });
}
