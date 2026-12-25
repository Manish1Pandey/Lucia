// lucia_router: regressions from the second bug sweep — a `*rest` value with
// an encoded slash that holds an empty, `.` or `..` piece, and a tab switch
// waiting on a screen's async leave check.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

const white = Color(0xFFFFFFFF);

Widget page(String t) => ColoredBox(
  color: white,
  child: Center(child: Text(t)),
);

void main() {
  for (final (cs, ts, url) in [
    (true, false, '/files/a%2F..%2Fb'),
    (false, false, '/files/a%2F..%2Fb'),
    (false, false, '/files/a%2F.%2Fb'),
    (true, true, '/files/dir%2F/'),
    (false, true, '/FILES/dir%2F/'),
  ]) {
    testWidgets('a *rest URL with an empty, "." or ".." piece shows '
        'not-found (caseSensitive: $cs, trailingSlash: $ts, $url)', (
      tester,
    ) async {
      final home = Screen('/', () => page('home'));
      final files = Screen1<String>('/files/*path', (p) => page('file [$p]'));
      final nav = Nav(
        screens: [home, files],
        caseSensitive: cs,
        trailingSlash: ts,
        notFound: (uri) => page('missing'),
      );
      addTearDown(nav.dispose);
      await tester.pumpWidget(
        WidgetsApp.router(color: white, routerConfig: nav),
      );
      await tester.pumpAndSettle();
      nav.goUrl(url);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('missing'), findsOneWidget);
      expect(find.textContaining('file ['), findsNothing);

      // A good rest value still opens, canonicalized when lenient.
      nav.goUrl(cs ? '/files/a/b' : '/FILES/a/b');
      await tester.pumpAndSettle();
      expect(find.text('file [a/b]'), findsOneWidget);
      expect(nav.location, '/files/a/b');
    });
  }

  testWidgets('a lenient URL whose parsed value has no URL of its own '
      'keeps the URL as it came instead of throwing', (tester) async {
    final home = Screen('/', () => page('home'));
    // Parse trims, so `/items/%20` reads as an empty value, which has no URL.
    final item = Screen1<String>(
      '/items/:id',
      (id) => page('item [$id]'),
      param: Param<String>(parse: (t) => t.trim(), format: (v) => v),
    );
    final nav = Nav(
      screens: [home, item],
      caseSensitive: false,
      notFound: (uri) => page('missing'),
    );
    addTearDown(nav.dispose);
    await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
    await tester.pumpAndSettle();
    nav.goUrl('/ITEMS/%20');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('item []'), findsOneWidget);
  });

  testWidgets('tabs.select to an unopened tab goes on when the removed '
      "screen's async leave check says yes", (tester) async {
    final answer = Completer<bool>();
    late TabsView view;
    final edit = Screen(
      'edit',
      () => page('edit'),
      root: true,
      leave: (to) => answer.future,
    );
    final a = Screen('/a', () => page('A'), children: [edit]);
    final b = Screen('/b', () => page('B'));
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
    await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
    await tester.pumpAndSettle();
    unawaited(nav.push(edit));
    await tester.pumpAndSettle();
    expect(nav.location, '/a/edit');
    view.select(1);
    await tester.pump();
    answer.complete(true);
    await tester.pumpAndSettle();
    expect(nav.location, '/b');
    expect(view.index, 1);
  });
}
