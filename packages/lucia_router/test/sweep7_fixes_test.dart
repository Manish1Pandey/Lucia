// lucia_router: regressions from the seventh bug sweep — path parameters
// that are empty, `.` or `..` (written escaped, read back the same), and
// autoEndDetour ending the detour wherever the interrupted location's
// redirects now lead.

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

/// The browser (or the platform) opening [location].
Future<void> browserOpens(WidgetTester tester, String location) async {
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    'flutter/navigation',
    const JSONMethodCodec().encodeMethodCall(
      MethodCall('pushRouteInformation', {'location': location, 'state': null}),
    ),
    (_) {},
  );
  await tester.pumpAndSettle();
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

void main() {
  group('empty, "." and ".." path parameters', () {
    late Screen home;
    late Screen tags;
    late Screen1<String> tag;
    late Screen1<String> files;
    late Screen2<String, String> pair;
    late Nav nav;

    setUp(() {
      home = Screen('/', () => page('home'));
      tag = Screen1<String>(':name', (n) => page('tag [$n]'));
      tags = Screen('/tags', () => page('all tags'), children: [tag]);
      files = Screen1<String>('/files/*path', (p) => page('file [$p]'));
      pair = Screen2<String, String>(
        '/pair/:a/:b',
        (a, b) => page('pair [$a|$b]'),
      );
      nav = Nav(
        screens: [home, tags, files, pair],
        notFound: (uri) => page('missing'),
      );
    });
    tearDown(() => nav.dispose());

    final cases = <(Destination Function(), String, String)>[];
    void add(Destination Function() d, String url, String text) =>
        cases.add((d, url, text));

    // Filled lazily (the screens are made in setUp).
    add(() => tag('..'), '/tags/%252E%252E', 'tag [..]');
    add(() => tag('.'), '/tags/%252E', 'tag [.]');
    add(() => tag(''), '/tags/%25', 'tag []');
    // A value that itself starts with `%` never reads as one of them.
    add(() => tag('%'), '/tags/%2525', 'tag [%]');
    add(() => tag('%2E'), '/tags/%25252E', 'tag [%2E]');
    add(() => tag('%2E%2E'), '/tags/%25252E%25252E', 'tag [%2E%2E]');
    add(() => tag('%25'), '/tags/%252525', 'tag [%25]');
    add(() => tag('...'), '/tags/...', 'tag [...]');
    add(() => tag('a/..'), '/tags/a%2F..', 'tag [a/..]');
    add(() => files('a/../b'), '/files/a/%252E%252E/b', 'file [a/../b]');
    add(() => files('./b'), '/files/%252E/b', 'file [./b]');
    add(() => files('dir/'), '/files/dir/%25', 'file [dir/]');
    add(() => files('dir//x'), '/files/dir/%25/x', 'file [dir//x]');
    add(() => files('/'), '/files/%25/%25', 'file [/]');
    add(() => files(''), '/files/%25', 'file []');
    add(() => files('%/..'), '/files/%2525/%252E%252E', 'file [%/..]');
    add(() => pair('', '.'), '/pair/%25/%252E', 'pair [|.]');
    add(() => pair('..', ''), '/pair/%252E%252E/%25', 'pair [..|]');

    testWidgets('go and push open the screen with the same value', (
      tester,
    ) async {
      await start(tester, nav);
      for (final (d, url, text) in cases) {
        nav.go(d());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: url);
        expect(nav.location, url);
        expect(find.text(text), findsOneWidget, reason: url);
        expect(find.text('missing'), findsNothing, reason: url);
        expect(find.text('all tags'), findsNothing, reason: url);

        nav.go(home);
        await tester.pumpAndSettle();
        unawaited(nav.push(d()));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: url);
        expect(nav.location, url);
        expect(find.text(text), findsOneWidget, reason: url);
        nav.go(home);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('the URL parses back to the same value (deep link)', (
      tester,
    ) async {
      await start(tester, nav);
      for (final (_, url, text) in cases) {
        nav.goUrl(url);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: url);
        expect(find.text(text), findsOneWidget, reason: url);
        expect(nav.location, url);
        // What the browser is told is the same URL, and reads back.
        final told = nav.routeInformationProvider.value.uri.toString();
        expect(told, url);
        expect(Uri.parse(told).toString(), url);
        nav.go(home);
        await tester.pumpAndSettle();
      }
    });

    testWidgets('the browser opening the URL shows the same value', (
      tester,
    ) async {
      await start(tester, nav);
      for (final (_, url, text) in cases) {
        await browserOpens(tester, url);
        expect(tester.takeException(), isNull, reason: url);
        expect(find.text(text), findsOneWidget, reason: url);
        expect(nav.location, url);
        await browserOpens(tester, '/');
        expect(find.text('home'), findsOneWidget);
      }
    });

    testWidgets('the parent screen keeps its URL and the stack is right', (
      tester,
    ) async {
      await start(tester, nav);
      nav.go(tag(''));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/tags', '/tags/%25']);
      await nav.back();
      await tester.pumpAndSettle();
      expect(find.text('all tags'), findsOneWidget);
    });

    testWidgets('a bare dot piece opens no screen', (
      tester,
    ) async {
      await start(tester, nav);
      for (final url in [
        '/files/a%2F..%2Fb', // a bare ".." piece through an encoded slash
        '/files/dir%2F',
      ]) {
        nav.goUrl(url);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: url);
        expect(find.text('missing'), findsOneWidget, reason: url);
      }
      // A real dot segment is resolved by `Uri` itself: never a parameter.
      nav.goUrl('/tags/x/..');
      await tester.pumpAndSettle();
      expect(find.text('all tags'), findsOneWidget);
    });
  });

  group('autoEndDetour ends the detour once it is no longer needed', () {
    testWidgets('signing in goes where the interrupted location redirects', (
      tester,
    ) async {
      final signedIn = false.cell;
      final isAdmin = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final admin = Screen(
        '/admin',
        () => page('admin'),
        guard: (to) => isAdmin.value ? null : Destination.url('/'),
      );
      final nav = Nav(
        screens: [login, home, admin],
        guard: (to) => signedIn.value || identical(to.screen, login)
            ? null
            : to.detour(login),
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/admin');
      await tester.pumpAndSettle();
      expect(nav.location, '/login?from=%2Fadmin');

      signedIn.value = true; // not an admin: /admin sends home
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(find.text('home'), findsOneWidget);
      expect(find.text('admin'), findsNothing);
      expect(nav.detourFrom, isNull);
    });

    testWidgets('a redirect chain is followed to its end', (tester) async {
      final signedIn = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final next = Screen('/new', () => page('new'));
      final mid = Screen('/mid', () => page('mid'), guard: (to) => next);
      final old = Screen('/old', () => page('old'), guard: (to) => mid);
      final nav = Nav(
        screens: [login, home, old, mid, next],
        guard: (to) =>
            signedIn.value ||
                identical(to.screen, login) ||
                identical(to.screen, home)
            ? null
            : to.detour(login),
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/login?from=/old');
      await tester.pumpAndSettle();
      expect(find.text('login'), findsOneWidget);
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(nav.location, '/new');
      expect(find.text('new'), findsOneWidget);
    });

    testWidgets('an async guard redirecting elsewhere also ends it', (
      tester,
    ) async {
      final signedIn = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final gone = Screen(
        '/gone',
        () => page('gone'),
        guard: (to) async => home,
      );
      final nav = Nav(
        screens: [login, home, gone],
        guard: (to) async => signedIn.value || identical(to.screen, login)
            ? null
            : to.detour(login),
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/gone');
      await tester.pumpAndSettle();
      expect(nav.location, '/login?from=%2Fgone');
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(find.text('gone'), findsNothing);
    });

    testWidgets('it stays while the location still resolves to the detour '
        'screen', (tester) async {
      final signedIn = false.cell;
      final tick = 0.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      // Sends to the sign-in screen without keeping the location.
      final admin = Screen(
        '/admin',
        () => page('admin'),
        guard: (to) => signedIn.value ? null : login,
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
      tick.value = 1;
      await tester.pumpAndSettle();
      expect(nav.location, '/login?from=/admin');
      expect(find.text('admin'), findsNothing);
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(nav.location, '/admin');
      expect(find.text('admin'), findsOneWidget);
    });

    testWidgets('a redirect loop keeps the detour screen', (tester) async {
      final crashes = Crashes();
      Lucia.crashes = crashes;
      addTearDown(() => Lucia.crashes = null);
      final signedIn = false.cell;
      late final Screen a;
      late final Screen b;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      a = Screen('/a', () => page('a'), guard: (to) => b);
      b = Screen('/b', () => page('b'), guard: (to) => a);
      final nav = Nav(
        screens: [login, home, a, b],
        guard: (to) => signedIn.value || identical(to.screen, login)
            ? null
            : to.detour(login),
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/login?from=/a');
      await tester.pumpAndSettle();
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(nav.location, '/login?from=/a');
      expect(find.text('login'), findsOneWidget);
      expect(crashes.errors.join(), contains('too many redirects'));
    });

    testWidgets('a guard that throws keeps the detour screen, even when '
        'onError sends it elsewhere', (tester) async {
      final crashes = Crashes();
      Lucia.crashes = crashes;
      addTearDown(() => Lucia.crashes = null);
      final signedIn = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final broken = Screen(
        '/broken',
        () => page('broken'),
        guard: (to) => throw StateError('not ready'),
      );
      final nav = Nav(
        screens: [login, home, broken],
        guard: (to) => signedIn.value || identical(to.screen, login)
            ? null
            : to.detour(login),
        onError: (error, uri) => home,
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/login?from=/broken');
      await tester.pumpAndSettle();
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(nav.location, '/login?from=/broken');
      expect(find.text('login'), findsOneWidget);
      expect(crashes.errors.join(), contains('not ready'));
    });

    testWidgets('a next detour step on the same screen for the same '
        'location is followed', (tester) async {
      final signedIn = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final admin = Screen('/admin', () => page('admin'));
      final nav = Nav(
        screens: [login, home, admin],
        guard: (to) {
          if (identical(to.screen, login) || identical(to.screen, home)) {
            return null;
          }
          if (!signedIn.value) return to.detour(login);
          return to.detour(login.withQuery({'step': '2'}));
        },
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      nav.goUrl('/admin');
      await tester.pumpAndSettle();
      expect(nav.detourFrom, Uri.parse('/admin'));
      final first = nav.location;
      signedIn.value = true;
      await tester.pumpAndSettle();
      expect(nav.location, isNot(first));
      expect(nav.location, contains('step=2'));
      expect(nav.detourFrom, Uri.parse('/admin'));
      expect(find.text('login'), findsOneWidget);
    });
  });
}
