// lucia_router: regressions from the third bug sweep — a nested screen whose
// parsed value has no URL of its own, and an error page that a recheck or a
// back onto it collapsed into the whole stack.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

const white = Color(0xFFFFFFFF);

Widget page(String t) => ColoredBox(
  color: white,
  child: Center(child: Text(t)),
);

void main() {
  for (final cs in [true, false]) {
    testWidgets('a nested screen whose parsed value is empty opens, with '
        'its parent below it (caseSensitive: $cs)', (tester) async {
      final trim = Param<String>(parse: (t) => t.trim(), format: (v) => v);
      final home = Screen('/', () => page('home'));
      final edit = Screen1<String>(
        'edit',
        (id) => page('edit [$id]'),
        param: trim,
      );
      final item = Screen1<String>(
        '/items/:id',
        (id) => page('item [$id]'),
        children: [edit],
      );
      final nav = Nav(
        screens: [home, item],
        caseSensitive: cs,
        notFound: (uri) => page('missing'),
      );
      addTearDown(nav.dispose);
      await tester.pumpWidget(
        WidgetsApp.router(color: white, routerConfig: nav),
      );
      await tester.pumpAndSettle();
      nav.goUrl('/items/%20/edit');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('edit []'), findsOneWidget);
      // The parent holds the parsed (empty) value, so it gets that value's
      // URL; a lenient Nav also writes the leaf's URL in its one form.
      expect(nav.stack, [
        '/items/%25',
        cs ? '/items/%20/edit' : '/items/%25/edit',
      ]);
      expect(nav.canBack, isTrue);

      // The same through the platform (a deep link).
      nav.goUrl('/');
      await tester.pumpAndSettle();
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'flutter/navigation',
        const JSONMethodCodec().encodeMethodCall(
          const MethodCall('pushRouteInformation', {
            'location': '/items/%20/edit',
          }),
        ),
        (_) {},
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('edit []'), findsOneWidget);
      // The parent holds the parsed (empty) value, so it gets that value's
      // URL; a lenient Nav also writes the leaf's URL in its one form.
      expect(nav.stack, [
        '/items/%25',
        cs ? '/items/%20/edit' : '/items/%25/edit',
      ]);
    });
  }

  testWidgets('refresh with a pushed error page on top keeps the stack '
      'below it', (tester) async {
    final home = Screen('/', () => page('home'));
    final bad = Screen(
      '/bad',
      () => page('bad'),
      guard: (to) => throw StateError('boom'),
    );
    final nav = Nav(screens: [home, bad], notFound: (uri) => page('missing'));
    addTearDown(nav.dispose);
    await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
    await tester.pumpAndSettle();
    unawaited(nav.push(bad));
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/bad']);
    expect(nav.canBack, isTrue);
    nav.refresh();
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/bad']);
    expect(nav.canBack, isTrue);
    unawaited(nav.back());
    await tester.pumpAndSettle();
    expect(nav.stack, ['/']);
  });

  testWidgets('back onto a pushed error page keeps the stack below it', (
    tester,
  ) async {
    final home = Screen('/', () => page('home'));
    final bad = Screen(
      '/bad',
      () => page('bad'),
      guard: (to) => throw StateError('boom'),
    );
    final other = Screen('/other', () => page('other'));
    final nav = Nav(
      screens: [home, bad, other],
      notFound: (uri) => page('missing'),
    );
    addTearDown(nav.dispose);
    await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
    await tester.pumpAndSettle();
    unawaited(nav.push(bad));
    await tester.pumpAndSettle();
    unawaited(nav.push(other));
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/bad', '/other']);
    unawaited(nav.back());
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/bad']);
    expect(nav.canBack, isTrue);
  });
}
