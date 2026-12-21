// The scenarios every router runs, and the timing harness. Each router's test
// file gives a [Harness]; the scenarios and their assertions are shared, so
// the three implementations are held to exactly the same behaviour.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// What a router implementation gives the shared scenarios.
abstract class Harness {
  String get name;

  /// A fresh app (fresh router, signed out).
  Widget createApp();

  /// Navigates by URL string through the router's own API.
  void openUrl(String url);

  /// Pushes the detail screen for [id] and returns its result.
  Future<Object?> pushDetail(int id);

  /// Pops the top screen with [result] through the router's API.
  void pop(Object? result);

  /// The current location as the router reports it.
  String get location;

  /// The selected index of the tab bar (each app has its own NavigationBar
  /// type: GetX's comes from the deprecated package:flutter/material.dart).
  int selectedTab(WidgetTester tester);

  /// Per-test cleanup.
  void tearDown() {}

  /// Scenario ids (`S7`) this router fails, with the reason. They are
  /// skipped with the reason in their name, unless RUN_KNOWN_FAILURES.
  Map<String, String> get knownFailures => const {};

  /// Scenario ids about the browser (`S7`) that this router serves only on
  /// the web, where the platform hears locations: skipped off the web, with
  /// the reason in their name. Run them with `--platform chrome`.
  Map<String, String> get webOnly => const {};
}

/// Everything the platform was told about the URL (web URL sync).
final reportedUrls = <String>[];

/// The same reports with their history state, as the browser would store
/// them in its history entries.
final reportedEntries = <({String uri, Object? state})>[];

Future<void> launch(WidgetTester tester, Harness h) async {
  reportedUrls.clear();
  reportedEntries.clear();
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.navigation,
    (call) async {
      if (call.method == 'routeInformationUpdated') {
        final args = call.arguments as Map;
        final uri = '${args['uri'] ?? args['location']}';
        reportedUrls.add(uri);
        reportedEntries.add((uri: uri, state: args['state']));
      }
      return null;
    },
  );
  await tester.pumpWidget(_Restartable(h.createApp));
  await tester.pumpAndSettle();
}

/// Creates the app in initState, so `restartAndRestore` (a simulated process
/// death) gets a brand-new router that only has the restoration data.
class _Restartable extends StatefulWidget {
  const _Restartable(this.create);
  final Widget Function() create;

  @override
  State<_Restartable> createState() => _RestartableState();
}

class _RestartableState extends State<_Restartable> {
  late final Widget app = widget.create();

  @override
  Widget build(BuildContext context) => app;
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> systemBack(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

Future<void> platformDeepLink(WidgetTester tester, String url) async {
  await tester.binding.handlePushRoute(url);
  await tester.pumpAndSettle();
}

/// What the engine sends when the browser goes back or forward to a history
/// entry: its URL and the state the app stored in it.
Future<void> browserGoesTo(
  WidgetTester tester,
  ({String uri, Object? state}) entry,
) async {
  const codec = JSONMethodCodec();
  await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
    SystemChannels.navigation.name,
    codec.encodeMethodCall(
      MethodCall('pushRouteInformation', {
        'location': entry.uri,
        'state': entry.state,
      }),
    ),
    (_) {},
  );
  await tester.pumpAndSettle();
}

Future<void> signIn(WidgetTester tester) async {
  expect(find.text('Login'), findsOneWidget);
  await tapText(tester, 'Sign in');
}

Finder shown(String text) => find.text(text, skipOffstage: true);

void runScenarios(Harness h) => group(h.name, () => _scenarios(h));

void _scenarios(Harness h) {
  void scenario(String name, Future<void> Function(WidgetTester) body) {
    final id = name.split(' ').first;
    final why = h.knownFailures[id];
    final web = kIsWeb ? null : h.webOnly[id];
    if (web != null) {
      testWidgets('$name [WEB ONLY: $web]', (tester) async {}, skip: true);
      return;
    }
    testWidgets(
      why == null ? name : '$name [KNOWN FAILURE: $why]',
      (tester) async {
        addTearDown(h.tearDown);
        await body(tester);
      },
      // --dart-define=RUN_KNOWN_FAILURES=true runs them, to see them fail.
      skip: why != null && !const bool.fromEnvironment('RUN_KNOWN_FAILURES'),
    );
  }

  scenario('S1 auth guard: signed out at / shows login, sign in → home', (
    tester,
  ) async {
    await launch(tester, h);
    await signIn(tester);
    expect(shown('Home'), findsOneWidget);
  });

  scenario('S2 home → list → detail/:id?ref, typed id, result to caller', (
    tester,
  ) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    expect(shown('List'), findsOneWidget);
    await tapText(tester, 'Item 2');
    expect(shown('Detail 2'), findsOneWidget);
    expect(shown('ref: list'), findsOneWidget);
    expect(shown('next: 3'), findsOneWidget); // id arrived as an int
    await tapText(tester, 'Pick');
    expect(shown('List'), findsOneWidget);
    expect(shown('Result: picked 2'), findsOneWidget);
  });

  scenario('S2b router API reports the pushed location', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    await tapText(tester, 'Item 2');
    expect(h.location, '/list/2?ref=list');
  });

  scenario('S3 tab shell keeps each tab stack and widget state', (
    tester,
  ) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    await tapText(tester, 'Item 2');
    await tapText(tester, 'Tab B');
    expect(shown('Settings'), findsOneWidget);
    await tapText(tester, 'Taps: 0');
    expect(shown('Taps: 1'), findsOneWidget);
    await tapText(tester, 'Open about');
    expect(shown('About'), findsOneWidget);
    await tapText(tester, 'Tab A');
    expect(shown('Detail 2'), findsOneWidget);
    await tapText(tester, 'Tab B');
    expect(shown('About'), findsOneWidget);
    await systemBack(tester);
    expect(shown('Settings'), findsOneWidget);
    expect(shown('Taps: 1'), findsOneWidget);
  });

  scenario('S4 guarded deep link: login, then back to the original link', (
    tester,
  ) async {
    await launch(tester, h);
    await platformDeepLink(tester, '/list/7?ref=mail');
    expect(shown('Login'), findsOneWidget);
    await tapText(tester, 'Sign in');
    expect(shown('Detail 7'), findsOneWidget);
    expect(shown('ref: mail'), findsOneWidget);
    await systemBack(tester);
    expect(shown('List'), findsOneWidget);
    await systemBack(tester);
    expect(shown('Home'), findsOneWidget);
  });

  scenario('S5 404 page for unknown URL and for a non-int id', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await platformDeepLink(tester, '/nope');
    expect(find.textContaining('Not found'), findsOneWidget);
    h.openUrl('/list/abc');
    await tester.pumpAndSettle();
    expect(find.textContaining('Not found'), findsOneWidget);
  });

  scenario('S5b 404 page receives the unknown URL', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await platformDeepLink(tester, '/nope');
    expect(shown('Not found: /nope'), findsOneWidget);
  });

  scenario('S6 deep link from a URL string into a tab, with parents', (
    tester,
  ) async {
    await launch(tester, h);
    await signIn(tester);
    h.openUrl('/settings/about');
    await tester.pumpAndSettle();
    expect(shown('About'), findsOneWidget);
    expect(h.selectedTab(tester), 1);
    await systemBack(tester);
    expect(shown('Settings'), findsOneWidget);
  });

  scenario('S8 signing out anywhere re-runs the guard → login', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Tab B');
    await tapText(tester, 'Sign out');
    expect(shown('Login'), findsOneWidget);
  });

  scenario('S9 restoration after process death: both tab stacks', (
    tester,
  ) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    await tapText(tester, 'Item 2');
    await tapText(tester, 'Tab B');
    await tapText(tester, 'Open about');
    await tester.restartAndRestore();
    await tester.pumpAndSettle();
    expect(shown('About'), findsOneWidget);
    await tapText(tester, 'Tab A');
    expect(shown('Detail 2'), findsOneWidget);
    await systemBack(tester);
    expect(shown('List'), findsOneWidget);
    await systemBack(tester);
    expect(shown('Home'), findsOneWidget);
  });

  scenario('S6b deep link into tab A keeps tab B stack', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Tab B');
    await tapText(tester, 'Open about');
    h.openUrl('/list/7?ref=x');
    await tester.pumpAndSettle();
    expect(shown('Detail 7'), findsOneWidget);
    await tapText(tester, 'Tab B');
    expect(shown('About'), findsOneWidget);
  });

  scenario('S10 browser back to an entry with a pushed screen', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    await tapText(tester, 'Item 3');
    await tapText(tester, 'Pick');
    await tapText(tester, 'Tab B');
    final entry = reportedEntries.lastWhere(
      (e) => e.uri == '/list/3?ref=list',
      orElse: () => fail('no history entry was made for /list/3?ref=list'),
    );
    await browserGoesTo(tester, entry);
    expect(shown('Detail 3'), findsOneWidget);
    await systemBack(tester);
    expect(shown('List'), findsOneWidget);
    await systemBack(tester);
    expect(shown('Home'), findsOneWidget);
  });

  scenario('S7 web URL sync: platform told every location', (tester) async {
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');
    await tapText(tester, 'Item 3');
    expect(reportedUrls.last, '/list/3?ref=list');
    await tapText(tester, 'Pick');
    expect(reportedUrls.last, '/list');
    await tapText(tester, 'Tab B');
    expect(reportedUrls.last, '/settings');
  });
}

// ------------------------------------------------------------------- timing

/// [op] runs one operation and returns the µs of its timed part. Runs it 20
/// times to warm up, then takes 5 samples, each of at least 0.5 s of timed
/// work, and returns the median µs per op.
Future<double> measure(Future<int> Function() op) async {
  for (var i = 0; i < 20; i++) {
    await op();
  }
  final samples = <double>[];
  for (var s = 0; s < 5; s++) {
    var timed = 0;
    var runs = 0;
    while (timed < 500000) {
      timed += await op();
      runs++;
    }
    samples.add(timed / runs);
  }
  samples.sort();
  return samples[2];
}

/// Times [action] plus the one frame that shows its result. The page
/// transition is then finished untimed, so the numbers do not depend on
/// each router's default transition length.
Future<int> timedFrame(WidgetTester tester, void Function() action) async {
  final watch = Stopwatch()..start();
  action();
  await tester.pump();
  final us = watch.elapsedMicroseconds;
  await tester.pumpAndSettle();
  return us;
}

void runBenchmarks(Harness h) {
  testWidgets('bench: push+pop and deep-link resolve', (tester) async {
    addTearDown(h.tearDown);
    await launch(tester, h);
    await signIn(tester);
    await tapText(tester, 'Open list');

    // Push detail (timed: call + first frame), pop it with a result (timed:
    // call + first frame); the result must reach the caller.
    final pushPop = await measure(() async {
      late Future<Object?> result;
      var us = await timedFrame(tester, () => result = h.pushDetail(1));
      expect(shown('Detail 1'), findsOneWidget);
      us += await timedFrame(tester, () => h.pop('x'));
      expect(await result, 'x');
      return us;
    });

    // Alternate between two deep links in different tabs: every op parses
    // the URL, runs the guard, builds the parents and switches tab.
    var flip = false;
    final deepLink = await measure(() async {
      flip = !flip;
      final us = await timedFrame(
        tester,
        () => h.openUrl(flip ? '/list/2?ref=bench' : '/settings/about'),
      );
      expect(shown(flip ? 'Detail 2' : 'About'), findsOneWidget);
      return us;
    });

    final out = {
      'router': h.name,
      'pushPopUs': pushPop,
      'deepLinkUs': deepLink,
    };
    // ignore: avoid_print
    print('BENCH ${jsonEncode(out)}');
    Directory('results').createSync();
    File('results/bench_${h.name}.json').writeAsStringSync(jsonEncode(out));
  });
}
