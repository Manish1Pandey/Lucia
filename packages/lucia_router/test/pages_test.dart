// lucia_router's own pages (FR-61..63), built on package:flutter/widgets.dart
// only: platform transitions with their back gestures, dialogs, sheets,
// snack bars and the default not-found page.
import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

const white = Color(0xFFFFFFFF);

Widget page(String text) => ColoredBox(
  color: white,
  child: Center(child: Text(text)),
);

late Screen home;
late Screen second;

Future<Nav> app(
  WidgetTester tester, {
  List<NavItem>? screens,
  NavStyle style = const NavStyle(),
}) async {
  final nav = Nav(screens: screens ?? [home, second], style: style);
  addTearDown(nav.dispose);
  await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
  await tester.pumpAndSettle();
  return nav;
}

T above<T extends Widget>(WidgetTester tester, String text) => tester.widget<T>(
  find.ancestor(of: find.text(text), matching: find.byType(T)).first,
);

Finder pageOf(String text) =>
    find.ancestor(of: find.text(text), matching: find.byType(ColoredBox)).first;

Iterable<T> all<T extends Widget>(WidgetTester tester, String text) =>
    tester.widgetList<T>(
      find.ancestor(of: find.text(text), matching: find.byType(T)),
    );

/// Sends an Android predictive back event, as the engine does.
Future<void> backGesture(
  WidgetTester tester,
  String method, [
  double progress = 0,
]) async {
  final withEvent =
      method == 'startBackGesture' || method == 'updateBackGestureProgress';
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.backGesture.name,
    const StandardMethodCodec().encodeMethodCall(
      MethodCall(
        method,
        withEvent
            ? {
                'touchOffset': [5.0, 300.0],
                'progress': progress,
                'swipeEdge': 0,
              }
            : null,
      ),
    ),
    (_) {},
  );
}

void main() {
  setUp(() {
    home = Screen('/', () => page('home'));
    second = Screen('/second', () => page('second'));
  });

  group('FR-62 platform transitions', () {
    testWidgets('iOS: the page slides in; an edge swipe takes it back', (
      tester,
    ) async {
      final nav = await app(tester);
      final result = nav.push<String>(second);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      // Part of the way in from the right edge.
      expect(
        tester.getTopLeft(pageOf('second')).dx,
        inExclusiveRange(0.0, tester.getSize(find.byType(Navigator)).width),
      );
      expect(find.text('home'), findsOneWidget); // still under it
      await tester.pumpAndSettle();
      expect(find.text('home'), findsNothing);

      // A short swipe from the edge springs back.
      var drag = await tester.startGesture(const Offset(5, 300));
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
      await drag.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(find.text('home'), findsOneWidget); // revealed under it
      await drag.up();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/second']);

      // A long one goes back, like nav.back().
      drag = await tester.startGesture(const Offset(5, 300));
      await drag.moveBy(const Offset(20, 0));
      await tester.pump();
      await drag.moveBy(const Offset(500, 0));
      await tester.pump();
      await drag.up();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(find.text('home'), findsOneWidget);
      expect(await result, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('iOS: no swipe back on the first page, past PopScope, or from '
        'the middle of the page', (tester) async {
      final locked = Screen(
        '/locked',
        () => const PopScope(canPop: false, child: Text('locked')),
      );
      final nav = await app(tester, screens: [home, second, locked]);
      Future<void> swipe(Offset from) async {
        final drag = await tester.startGesture(from);
        await drag.moveBy(const Offset(20, 0));
        await tester.pump();
        await drag.moveBy(const Offset(500, 0));
        await drag.up();
        await tester.pumpAndSettle();
      }

      await swipe(const Offset(5, 300));
      expect(nav.stack, ['/']);

      unawaited(nav.push(second));
      await tester.pumpAndSettle();
      await swipe(const Offset(200, 300));
      expect(nav.stack, ['/', '/second']);

      unawaited(nav.push(locked));
      await tester.pumpAndSettle();
      await swipe(const Offset(5, 300));
      expect(nav.stack, ['/', '/second', '/locked']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets('a full-screen dialog slides up and is not swiped away', (
      tester,
    ) async {
      final form = Screen(
        '/form',
        () => Builder(
          builder: (context) =>
              Text('form ${ModalRoute.of(context)!.fullscreenDialog}'),
        ),
        kind: ScreenKind.fullscreenDialog,
      );
      final nav = await app(tester, screens: [home, form]);
      unawaited(nav.push(form));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      // Part of the way up from the bottom edge, not sideways.
      final at = tester.getTopLeft(find.text('form true'));
      expect(at.dx, 0);
      expect(
        at.dy,
        inExclusiveRange(0.0, tester.getSize(find.byType(Navigator)).height),
      );
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(const Offset(5, 300));
      await drag.moveBy(const Offset(20, 0));
      await drag.moveBy(const Offset(500, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/form']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
      'Android: the page fades in forward and the page below fades back',
      (tester) async {
        final nav = await app(tester);
        unawaited(nav.push(second));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 100));
        // 100 of 450 ms: the new page slides in from a quarter of the
        // width and fades in over the first 75 %; the page below moves a
        // quarter to the left and fades out over the first 25 %.
        const t = 100 / 450;
        final moved = Curves.easeInOutCubicEmphasized.transform(t);
        final width = tester.getSize(find.byType(Navigator)).width;
        expect(
          tester.getTopLeft(pageOf('second')).dx,
          moreOrLessEquals(width * 0.25 * (1 - moved), epsilon: 0.01),
        );
        expect(
          tester.getTopLeft(pageOf('home')).dx,
          moreOrLessEquals(-width * 0.25 * moved, epsilon: 0.01),
        );
        expect(
          tester.layers.whereType<OpacityLayer>().map((l) => l.alpha),
          containsAll([
            Color.getAlphaFromOpacity(t / 0.75),
            Color.getAlphaFromOpacity(1 - t / 0.25),
          ]),
        );
        // The page closing takes no taps.
        await tester.pumpAndSettle();
        unawaited(nav.back());
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 50));
        expect(
          tester
              .hitTestOnBinding(tester.getCenter(find.text('second')))
              .path
              .any((e) => e.target == tester.renderObject(find.text('second'))),
          isFalse,
        );
        await tester.pumpAndSettle();
        expect(nav.stack, ['/']);
        unawaited(nav.push(second));
        await tester.pumpAndSettle();
        expect(find.text('home'), findsNothing);
        expect(nav.stack, ['/', '/second']);
      },
      variant: TargetPlatformVariant.only(TargetPlatform.android),
    );

    testWidgets('Android: the predictive back gesture follows the finger, then '
        'cancels or goes back', (tester) async {
      final nav = await app(tester);
      final result = nav.push<int>(second);
      await tester.pumpAndSettle();

      await backGesture(tester, 'startBackGesture');
      await backGesture(tester, 'updateBackGestureProgress', 0.5);
      await tester.pump();
      expect(find.text('home'), findsOneWidget); // shown under it
      final shrink = tester
          .widgetList<Transform>(
            find.ancestor(
              of: find.text('second'),
              matching: find.byType(Transform),
            ),
          )
          .map((t) => t.transform.storage[0])
          .reduce((a, b) => a < b ? a : b);
      expect(shrink, inExclusiveRange(0.9, 1.0));
      await backGesture(tester, 'cancelBackGesture');
      await tester.pumpAndSettle();
      expect(nav.stack, ['/', '/second']);
      expect(find.text('home'), findsNothing);

      await backGesture(tester, 'startBackGesture');
      await backGesture(tester, 'updateBackGestureProgress', 0.7);
      await tester.pump();
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(await result, isNull);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('desktop: the page zooms in', (tester) async {
      final nav = await app(tester);
      unawaited(nav.push(second));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(
        all<ScaleTransition>(tester, 'second').map((s) => s.scale.value),
        contains(inExclusiveRange(0.85, 1.0)),
      );
      await tester.pumpAndSettle();
      expect(find.text('home'), findsNothing);
      await nav.back();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

    testWidgets('NavStyle.platform picks the transitions', (tester) async {
      final nav = await app(
        tester,
        style: const NavStyle(platform: TargetPlatform.iOS),
      );
      unawaited(nav.push(second));
      await tester.pumpAndSettle();
      final drag = await tester.startGesture(const Offset(5, 300));
      await drag.moveBy(const Offset(20, 0));
      await drag.moveBy(const Offset(500, 0));
      await drag.up();
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
    });
  });

  group('FR-61 dialogs, sheets and snack bars', () {
    testWidgets('a dialog fades in; its barrier closes it with null', (
      tester,
    ) async {
      final nav = await app(tester);
      final answer = nav.dialog<String>(const Center(child: Text('sure?')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      expect(above<FadeTransition>(tester, 'sure?').opacity.value, isNot(1.0));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('sure?'), findsNothing);
      expect(await answer, isNull);

      final kept = nav.dialog<String>(
        const Center(child: Text('must answer')),
        barrierDismissible: false,
      );
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();
      expect(find.text('must answer'), findsOneWidget);
      await nav.back('ok');
      await tester.pumpAndSettle();
      expect(await kept, 'ok');
    });

    testWidgets('a sheet slides up, is dragged down to close, and is framed '
        'by NavStyle', (tester) async {
      final nav = await app(
        tester,
        style: NavStyle(
          sheetMaxWidth: 400,
          sheetFrame: (context, child) =>
              KeyedSubtree(key: const Key('frame'), child: child),
        ),
      );
      final picked = nav.sheet<int>(
        const SizedBox(height: 200, child: Text('pick')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      final top = tester.getTopLeft(find.byKey(const Key('frame'))).dy;
      expect(top, inExclusiveRange(400.0, 600.0)); // on its way up
      await tester.pumpAndSettle();
      expect(
        tester.getSize(find.byKey(const Key('frame'))),
        const Size(400, 200),
      );
      expect(
        tester.getTopLeft(find.byKey(const Key('frame'))),
        const Offset(200, 400),
      );

      // A small drag springs back.
      await tester.drag(find.text('pick'), const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(find.text('pick'), findsOneWidget);

      await tester.fling(find.text('pick'), const Offset(0, 150), 1500);
      await tester.pumpAndSettle();
      expect(find.text('pick'), findsNothing);
      expect(await picked, isNull);
    });

    testWidgets('a sheet screen closes from its barrier', (tester) async {
      final pick = Screen(
        '/pick',
        () => const SizedBox(height: 100, child: Text('pick')),
        kind: ScreenKind.sheet,
      );
      final nav = await app(tester, screens: [home, pick]);
      final result = nav.push<int>(pick);
      await tester.pumpAndSettle();
      expect(nav.location, '/pick');
      expect(find.text('home'), findsOneWidget); // under it
      await tester.tapAt(const Offset(400, 100));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(await result, isNull);
    });

    testWidgets('snack bars show one at a time and hide themselves', (
      tester,
    ) async {
      final nav = await app(tester);
      var undone = 0;
      nav
        ..snack('one')
        ..snack(
          Snack(
            const Text('two'),
            duration: const Duration(seconds: 2),
            action: SnackAction(label: 'Undo', onPressed: () => undone++),
          ),
        )
        ..snack(const Text('three'));
      await tester.pump();
      expect(find.text('one'), findsOneWidget);
      expect(find.text('two'), findsNothing);

      await tester.pumpAndSettle(); // in
      await tester.pump(const Duration(milliseconds: 3900));
      expect(find.text('one'), findsOneWidget); // still shown
      await tester.pump(const Duration(milliseconds: 200)); // 4 s up
      await tester.pumpAndSettle(); // out
      expect(find.text('one'), findsNothing);
      expect(find.text('two'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(undone, 1);
      expect(find.text('two'), findsNothing);
      expect(find.text('three'), findsOneWidget);

      nav.hideSnack();
      await tester.pumpAndSettle();
      expect(find.text('three'), findsNothing);

      // Over every screen, including dialogs.
      unawaited(nav.dialog<void>(const Center(child: Text('dialog'))));
      await tester.pumpAndSettle();
      nav.snack('saved');
      await tester.pumpAndSettle();
      expect(find.text('saved'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 4100));
      await tester.pumpAndSettle();
      expect(find.text('saved'), findsNothing);

      expect(() => nav.snack(42), throwsArgumentError);
    });

    testWidgets('a snack bar keeps clear of a SnackClear bar', (tester) async {
      var barTaps = 0;
      final withBar = Screen(
        '/',
        () => Column(
          children: [
            Expanded(child: page('home')),
            SnackClear(
              child: GestureDetector(
                onTap: () => barTaps++,
                child: const SizedBox(
                  key: Key('bar'),
                  height: 64,
                  width: double.infinity,
                  child: ColoredBox(color: Color(0xFF000000)),
                ),
              ),
            ),
          ],
        ),
      );
      final nav = await app(tester, screens: [withBar, second]);
      final bar = tester.getRect(find.byKey(const Key('bar')));
      final screen = tester.getRect(find.byType(WidgetsApp));

      nav.snack('saved');
      await tester.pumpAndSettle();
      final snack = tester.getRect(
        find
            .ancestor(of: find.text('saved'), matching: find.byType(ColoredBox))
            .first,
      );
      expect(snack.bottom, bar.top); // sits on the bar, not over it
      await tester.tap(find.byKey(const Key('bar')));
      expect(barTaps, 1); // the bar still takes taps

      // A screen without the bar: back to the bottom.
      nav.hideSnack();
      await tester.pumpAndSettle();
      unawaited(nav.push(second));
      await tester.pumpAndSettle();
      nav.snack('moved');
      await tester.pumpAndSettle();
      expect(find.text('moved'), findsOneWidget);
      expect(
        tester
            .getRect(
              find
                  .ancestor(
                    of: find.text('moved'),
                    matching: find.byType(ColoredBox),
                  )
                  .first,
            )
            .bottom,
        screen.bottom,
      );

      // Back on the screen with the bar: above it again.
      nav.hideSnack();
      await tester.pumpAndSettle();
      unawaited(nav.back());
      await tester.pumpAndSettle();
      nav.snack('again');
      await tester.pumpAndSettle();
      expect(
        tester
            .getRect(
              find
                  .ancestor(
                    of: find.text('again'),
                    matching: find.byType(ColoredBox),
                  )
                  .first,
            )
            .bottom,
        bar.top,
      );
    });

    testWidgets('a snack bar can be swiped away', (tester) async {
      final nav = await app(tester);
      nav.snack('swipe me');
      await tester.pumpAndSettle();
      await tester.fling(find.text('swipe me'), const Offset(0, 100), 1000);
      await tester.pumpAndSettle();
      expect(find.text('swipe me'), findsNothing);
    });
  });

  group('FR-63 default not-found page', () {
    testWidgets('shows the path; its back button goes back', (tester) async {
      final broken = Screen(
        '/broken',
        () => page('broken'),
        guard: (to) => throw StateError('no'),
      );
      final nav = await app(tester, screens: [home, broken]);
      nav.goUrl('/nowhere');
      await tester.pumpAndSettle();
      expect(find.text('Page not found'), findsOneWidget);
      expect(find.text('Nothing at /nowhere'), findsOneWidget);
      expect(find.bySemanticsLabel('Back'), findsNothing); // nothing below

      nav.go(home);
      await tester.pumpAndSettle();
      unawaited(nav.push(broken));
      await tester.pumpAndSettle();
      expect(find.text('Page not found'), findsOneWidget);
      expect(nav.stack.length, 2);
      await tester.tap(find.bySemanticsLabel('Back'));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/']);
      expect(find.text('home'), findsOneWidget);
    });
  });
}
