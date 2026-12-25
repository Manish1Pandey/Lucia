// lucia_router: regressions from the eighth bug sweep — '%'-leading path
// values with non-ASCII text, URLs written by earlier releases for
// '%'-leading values, and autoEndDetour staying on the same detour written
// differently.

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
  group("'%'-leading path values", () {
    late Screen1<String> tag;
    late Screen1<String> files;
    late Nav nav;

    setUp(() {
      final home = Screen('/', () => page('home'));
      tag = Screen1<String>(':name', (n) => page('tag [$n]'));
      final tags = Screen('/tags', () => page('all tags'), children: [tag]);
      files = Screen1<String>('/files/*path', (p) => page('file [$p]'));
      nav = Nav(
        screens: [home, tags, files],
        notFound: (uri) => page('missing'),
      );
    });
    tearDown(() => nav.dispose());

    testWidgets('with non-ASCII text open the screen from go', (tester) async {
      await start(tester, nav);
      for (final (dest, text) in [
        (tag('%é'), 'tag [%é]'),
        (tag('%日本'), 'tag [%日本]'),
        (tag('%100é'), 'tag [%100é]'),
        (tag('%ok'), 'tag [%ok]'),
        (files('a/%é'), 'file [a/%é]'),
        (files('a/%日本'), 'file [a/%日本]'),
      ]) {
        nav.go(dest);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: text);
        expect(find.text(text), findsOneWidget, reason: nav.location);
        // The written URL opens the same screen again.
        final url = nav.location;
        nav.goUrl('/');
        await tester.pumpAndSettle();
        nav.goUrl(url);
        await tester.pumpAndSettle();
        expect(find.text(text), findsOneWidget, reason: url);
      }
    });

    testWidgets('URLs from earlier releases still open their value', (
      tester,
    ) async {
      await start(tester, nav);
      for (final (url, text) in [
        ('/tags/%25off', 'tag [%off]'),
        ('/tags/%2541', 'tag [%41]'),
        ('/tags/%25zz', 'tag [%zz]'),
        ('/tags/%25E9', 'tag [%E9]'),
        ('/files/a/%25off', 'file [a/%off]'),
      ]) {
        nav.goUrl(url);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: url);
        expect(find.text(text), findsOneWidget, reason: url);
      }
    });
  });

  group('autoEndDetour on the same detour written differently', () {
    Future<(Nav, Cell<bool>, Cell<bool>)> setUpNav(WidgetTester tester) async {
      final signedIn = false.cell;
      final busy = false.cell;
      final login = Screen('/login', () => page('login'));
      final home = Screen('/', () => page('home'));
      final profile = Screen('/profile', () => page('profile'));
      final nav = Nav(
        screens: [login, home, profile],
        guard: (to) {
          busy.value;
          return signedIn.value ||
                  identical(to.screen, login) ||
                  identical(to.screen, home)
              ? null
              : to.detour(login);
        },
      );
      addTearDown(nav.dispose);
      await start(tester, nav);
      return (nav, signedIn, busy);
    }

    for (final url in [
      '/login?from=%2Fprofile&mode=otp',
      '/login?from=/profile',
    ]) {
      testWidgets('$url stays while still signed out', (tester) async {
        final (nav, signedIn, busy) = await setUpNav(tester);
        nav.goUrl(url);
        await tester.pumpAndSettle();
        final shown = nav.location;
        busy.value = true;
        await tester.pumpAndSettle();
        busy.value = false;
        await tester.pumpAndSettle();
        expect(nav.location, shown);
        expect(find.text('login'), findsOneWidget);
        signedIn.value = true;
        await tester.pumpAndSettle();
        expect(nav.location, '/profile');
        expect(find.text('profile'), findsOneWidget);
      });
    }
  });
}
