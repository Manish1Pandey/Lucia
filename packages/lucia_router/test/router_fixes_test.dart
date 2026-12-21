// lucia_router: regressions found in review — refresh and dispose while an
// async guard runs, back with a dialog over a nested stack (button, system
// back, predictive back), and a cancelled predictive back gesture.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_router/lucia_router.dart';

const white = Color(0xFFFFFFFF);

Widget page(String text) => ColoredBox(
  color: white,
  child: Center(child: Text(text)),
);

Future<Nav> show(WidgetTester tester, Nav nav) async {
  addTearDown(nav.dispose);
  await tester.pumpWidget(WidgetsApp.router(color: white, routerConfig: nav));
  await tester.pumpAndSettle();
  return nav;
}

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
  group('async guards', () {
    testWidgets('refresh while a guarded push waits does not cancel it', (
      tester,
    ) async {
      final a = Screen('/', () => page('a'));
      final b = Screen(
        '/b',
        () => page('b'),
        guard: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return null;
        },
      );
      final nav = await show(tester, Nav(screens: [a, b]));
      var completed = false;
      unawaited(nav.push(b).then((_) => completed = true));
      nav.refresh();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 100)); // the recheck
      expect(nav.stack, ['/', '/b']);
      expect(find.text('b'), findsOneWidget);
      expect(completed, isFalse);
    });

    testWidgets('refresh while a push waits checks again once it lands', (
      tester,
    ) async {
      var allowed = true;
      late final Screen a;
      a = Screen('/', () => page('a'));
      final b = Screen(
        '/b',
        () => page('b'),
        guard: (_) async {
          final ok = allowed; // read before the wait
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return ok ? null : a;
        },
      );
      final nav = await show(tester, Nav(screens: [a, b]));
      unawaited(nav.push(b));
      allowed = false;
      nav.refresh();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(nav.location, '/');
      expect(find.text('b'), findsNothing);
    });

    testWidgets('a guarded push still waiting is dropped by dispose', (
      tester,
    ) async {
      final a = Screen('/', () => page('a'));
      final b = Screen(
        '/b',
        () => page('b'),
        guard: (_) async {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          return null;
        },
      );
      final nav = Nav(screens: [a, b]);
      await tester.pumpWidget(
        WidgetsApp.router(color: white, routerConfig: nav),
      );
      await tester.pumpAndSettle();
      Object? result = 'open';
      var completed = false;
      unawaited(
        nav.push<Object?>(b).then((r) {
          completed = true;
          result = r;
        }),
      );
      await tester.pumpWidget(const SizedBox());
      nav.dispose();
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(completed, isTrue);
      expect(result, isNull);
    });
  });

  group('back with a dialog over a nested stack', () {
    late Screen detail;
    late Screen feed;
    late Screen me;

    Future<Nav> tabsApp(WidgetTester tester) async {
      detail = Screen('detail', () => page('detail'));
      feed = Screen('/feed', () => page('feed'), children: [detail]);
      me = Screen('/me', () => page('me'));
      final nav = await show(
        tester,
        Nav(
          screens: [
            Tabs(tabs: [feed, me], builder: (c, tv) => tv.view),
          ],
          initial: '/feed',
        ),
      );
      unawaited(nav.push(detail));
      await tester.pumpAndSettle();
      expect(nav.stack, ['/feed', '/feed/detail']);
      return nav;
    }

    testWidgets('nav.back closes the dialog, not the page under it', (
      tester,
    ) async {
      final nav = await tabsApp(tester);
      Object? closed = 'open';
      unawaited(nav.dialog<int>(const Text('dlg')).then((v) => closed = v));
      await tester.pumpAndSettle();
      expect(nav.isDialogOpen, isTrue);
      expect(await nav.back(7), isTrue);
      await tester.pumpAndSettle();
      expect(nav.isDialogOpen, isFalse);
      expect(closed, 7);
      expect(nav.stack, ['/feed', '/feed/detail']);
    });

    testWidgets('system back closes the sheet first', (tester) async {
      final nav = await tabsApp(tester);
      unawaited(nav.sheet<void>(const Text('sheet')));
      await tester.pumpAndSettle();
      expect(nav.isSheetOpen, isTrue);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(nav.isSheetOpen, isFalse);
      expect(nav.stack, ['/feed', '/feed/detail']);
    });

    testWidgets('the predictive back gesture closes the dialog first', (
      tester,
    ) async {
      final nav = await tabsApp(tester);
      unawaited(nav.dialog<void>(const Text('dlg')));
      await tester.pumpAndSettle();
      await backGesture(tester, 'startBackGesture');
      await backGesture(tester, 'updateBackGestureProgress', 0.7);
      await tester.pump();
      await backGesture(tester, 'commitBackGesture');
      await tester.pumpAndSettle();
      expect(nav.isDialogOpen, isFalse);
      expect(nav.stack, ['/feed', '/feed/detail']);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));
  });

  testWidgets('Android: a cancelled back gesture leaves the page as it was', (
    tester,
  ) async {
    final home = Screen('/', () => page('home'));
    final second = Screen('/second', () => page('second'));
    final third = Screen('/third', () => page('third'));
    final nav = await show(tester, Nav(screens: [home, second, third]));
    unawaited(nav.push(second));
    await tester.pumpAndSettle();
    await backGesture(tester, 'startBackGesture');
    await backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    await backGesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/second']);

    // A gesture on the page above: the cancelled page below stays still,
    // drawn as a plain page, not as a page under a gesture.
    unawaited(nav.push(third));
    await tester.pumpAndSettle();
    await backGesture(tester, 'startBackGesture');
    await backGesture(tester, 'updateBackGestureProgress', 0.5);
    await tester.pump();
    expect(
      find.ancestor(
        of: find.text('second', skipOffstage: false),
        matching: find.byType(ClipRRect),
      ),
      findsNothing,
    );
    await backGesture(tester, 'cancelBackGesture');
    await tester.pumpAndSettle();
    expect(nav.stack, ['/', '/second', '/third']);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
