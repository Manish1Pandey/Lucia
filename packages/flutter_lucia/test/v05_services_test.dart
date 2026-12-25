// v0.5 Flutter side: FR-48 catchErrors, FR-49 LuciaRouteObserver.
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Recorded extends Analytics {
  final screens = <String>[];
  @override
  void screen(String name) => screens.add(name);
}

class Crashes extends CrashReporter {
  final records = <String>[];
  final crumbs = <String>[];
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) => records.add('${fatal ? 'fatal' : 'error'} $error');
  @override
  bool get liveBreadcrumbs => true;
  @override
  void breadcrumb(String line) => crumbs.add(line);
}

class DetailScreen extends StatelessWidget {
  const DetailScreen({super.key});
  @override
  Widget build(BuildContext context) => const Text('detail');
}

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});
  @override
  Widget build(BuildContext context) => const Text('home');
}

PageRoute<void> page(Widget child, [String? name]) => PageRouteBuilder<void>(
  settings: RouteSettings(name: name),
  pageBuilder: (_, _, _) => child,
);

void main() {
  setUp(() {
    Lucia.env = LuciaEnv.staging; // analytics on
    Lucia.logger = Logger(level: LogLevel.off);
    Lucia.crashes = null;
  });

  testWidgets('FR-49 named and unnamed routes, push, pop, replace', (
    tester,
  ) async {
    final a = Recorded();
    Lucia.analytics = a;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: nav,
          observers: [LuciaRouteObserver()],
          onGenerateRoute: (_) => page(const HomeScreen(), '/'),
        ),
      ),
    );
    expect(a.screens, ['/']);
    nav.currentState!.push(page(const DetailScreen())); // unnamed
    await tester.pumpAndSettle();
    expect(a.screens, ['/', 'DetailScreen']);
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(a.screens, ['/', 'DetailScreen', '/']);
    nav.currentState!.pushReplacement(page(const DetailScreen(), '/detail'));
    await tester.pumpAndSettle();
    expect(a.screens.last, '/detail');
    // Dialogs and other popups are not screens.
    nav.currentState!.push(
      RawDialogRoute<void>(pageBuilder: (_, _, _) => const Text('dialog')),
    );
    await tester.pumpAndSettle();
    expect(a.screens.last, '/detail');
    expect(a.screens, hasLength(4));
  });

  testWidgets('FR-49 nameOf decides first; screen views are breadcrumbs', (
    tester,
  ) async {
    final c = Crashes();
    Lucia.crashes = c;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: nav,
          observers: [
            LuciaRouteObserver(
              nameOf: (r) => r.settings.name == '/' ? 'Start' : null,
            ),
          ],
          onGenerateRoute: (_) => page(const HomeScreen(), '/'),
        ),
      ),
    );
    nav.currentState!.push(page(const DetailScreen(), '/d'));
    await tester.pumpAndSettle();
    expect(c.crumbs, ['screen Start', 'screen /d']);
  });

  testWidgets('FR-48 catchErrors records Flutter and uncaught errors', (
    tester,
  ) async {
    final c = Crashes();
    Lucia.crashes = c;
    final savedFlutter = FlutterError.onError;
    final savedPlatform = PlatformDispatcher.instance.onError;
    final shown = <FlutterErrorDetails>[];
    late final bool handled;
    try {
      FlutterError.onError = shown.add; // stands for Flutter's own output
      catchErrors();
      catchErrors(); // twice: installed once
      FlutterError.onError!(
        FlutterErrorDetails(exception: StateError('layout'), library: 'test'),
      );
      handled = PlatformDispatcher.instance.onError!(
        ArgumentError('async'),
        StackTrace.current,
      );
    } finally {
      FlutterError.onError = savedFlutter;
      PlatformDispatcher.instance.onError = savedPlatform;
      debugResetCatchErrors();
    }
    expect(shown, hasLength(1)); // Flutter's output kept
    expect(handled, isTrue);
    expect(c.records, [
      'error Bad state: layout',
      'fatal Invalid argument(s): async',
    ]);
  });

  testWidgets('FR-49 closing a dialog is not a new screen view', (
    tester,
  ) async {
    final a = Recorded();
    Lucia.analytics = a;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: nav,
          observers: [LuciaRouteObserver()],
          onGenerateRoute: (_) => page(const HomeScreen(), '/'),
        ),
      ),
    );
    expect(a.screens, ['/']);
    nav.currentState!.push(
      RawDialogRoute<void>(pageBuilder: (_, _, _) => const Text('dialog')),
    );
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(a.screens, ['/']);
    // Popping a real page still reports the page underneath.
    nav.currentState!.push(page(const DetailScreen(), '/detail'));
    await tester.pumpAndSettle();
    nav.currentState!.pop();
    await tester.pumpAndSettle();
    expect(a.screens, ['/', '/detail', '/']);
  });

  testWidgets('FR-49 closing a dialog after a page opened from it reports '
      'the page underneath', (tester) async {
    final a = Recorded();
    Lucia.analytics = a;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: nav,
          observers: [LuciaRouteObserver()],
          onGenerateRoute: (_) => page(const HomeScreen(), '/'),
        ),
      ),
    );
    nav.currentState!.push(
      RawDialogRoute<void>(pageBuilder: (_, _, _) => const Text('dialog')),
    );
    await tester.pumpAndSettle();
    nav.currentState!.push(page(const DetailScreen(), '/detail'));
    await tester.pumpAndSettle();
    nav.currentState!.pop(); // back to the dialog: not a screen
    await tester.pumpAndSettle();
    expect(a.screens, ['/', '/detail']);
    nav.currentState!.pop(); // closes the dialog: '/' shows again
    await tester.pumpAndSettle();
    expect(a.screens, ['/', '/detail', '/']);
  });

  testWidgets('FR-49 replacing a hidden page is not a screen view and '
      'keeps the dialog-close skip', (tester) async {
    final a = Recorded();
    Lucia.analytics = a;
    final nav = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Navigator(
          key: nav,
          observers: [LuciaRouteObserver()],
          onGenerateRoute: (_) => page(const HomeScreen(), '/'),
        ),
      ),
    );
    final detail = page(const DetailScreen(), '/detail');
    nav.currentState!.push(detail);
    await tester.pumpAndSettle();
    nav.currentState!.replaceRouteBelow(
      anchorRoute: detail,
      newRoute: page(const HomeScreen(), '/below'),
    );
    await tester.pumpAndSettle();
    expect(a.screens, ['/', '/detail']); // '/below' is not on screen
    nav.currentState!.push(
      RawDialogRoute<void>(pageBuilder: (_, _, _) => const Text('dialog')),
    );
    await tester.pumpAndSettle();
    nav.currentState!.pop(); // closes the dialog over '/detail'
    await tester.pumpAndSettle();
    expect(a.screens, ['/', '/detail']);
    nav.currentState!.pop(); // '/below' shows now
    await tester.pumpAndSettle();
    expect(a.screens, ['/', '/detail', '/below']);
  });
}
