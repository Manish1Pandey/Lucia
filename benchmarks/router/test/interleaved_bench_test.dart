// The same push + pop and deep-link timings as `runBenchmarks`, but for all
// three routers in one test process, in alternating rounds. On a busy
// machine, separate `flutter test` runs drift by up to 2x; rounds that
// alternate the routers see the same load, so their ranking is fairer.
//
//   flutter test test/interleaved_bench_test.dart --dart-define=INTERLEAVED=true
//
// After one untimed round of each router, the router that starts a round
// rotates. Each round launches a fresh app per router, warms up 30
// operations, then times 60 push + pop pairs and 120 deep links (call +
// first frame, as in `timedFrame`). Prints, per router, every round's µs per
// operation sorted, and writes results/interleaved.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show MaterialApp;

import 'getx_test.dart' as getx;
import 'go_router_test.dart' as go;
import 'lucia_router_test.dart' as lucia;
import 'support/harness.dart';

/// lucia_router with the app's restoration off: the GetX app has no
/// restoration, so this line compares the same amount of work. The
/// headline lucia_router line keeps restoration on.
class _LuciaNoRestore extends lucia.LuciaHarness {
  @override
  String get name => 'lucia_router_norestore';
  @override
  Widget createApp() {
    final app = super.createApp() as MaterialApp;
    return MaterialApp.router(routerConfig: app.routerConfig);
  }
}

const _rounds = 6;
// Untimed rounds of every router before the timed ones (1 = the original
// method). More rounds let the debug VM's JIT reach a steady state for every
// router alike.
const _warmRounds = int.fromEnvironment('WARM_ROUNDS', defaultValue: 1);
const _warmUp = 30;
const _n = 60;

Future<({double pushPop, double deepLink})> _round(
  WidgetTester tester,
  Harness h,
) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  await launch(tester, h);
  await signIn(tester);
  await tapText(tester, 'Open list');
  var pushPop = 0;
  var deepLink = 0;
  for (var i = 0; i < _warmUp + _n; i++) {
    late Future<Object?> result;
    var us = await timedFrame(tester, () => result = h.pushDetail(1));
    us += await timedFrame(tester, () => h.pop('x'));
    expect(await result, 'x');
    if (i >= _warmUp) pushPop += us;
  }
  for (var i = 0; i < _warmUp + 2 * _n; i++) {
    final url = i.isEven ? '/list/2?ref=bench' : '/settings/about';
    final us = await timedFrame(tester, () => h.openUrl(url));
    expect(shown(i.isEven ? 'Detail 2' : 'About'), findsOneWidget);
    if (i >= _warmUp) deepLink += us;
  }
  h.tearDown();
  return (pushPop: pushPop / _n, deepLink: deepLink / (2 * _n));
}

void main() {
  testWidgets(
    'interleaved bench: push+pop and deep link, all routers',
    (tester) async {
      final routers = <Harness>[
        lucia.LuciaHarness(),
        go.GoHarness(),
        getx.GetXHarness(),
        _LuciaNoRestore(),
      ];
      final results = {for (final h in routers) h.name: <Map<String, num>>[]};
      // One untimed round of every router first: the first rounds of a
      // fresh test process run cold (JIT, caches) for whoever goes first.
      for (var w = 0; w < _warmRounds; w++) {
        for (final h in routers) {
          await _round(tester, h);
        }
      }
      for (var r = 0; r < _rounds; r++) {
        // The router that starts a round rotates by one each round.
        for (var k = 0; k < routers.length; k++) {
          final h = routers[(k + r) % routers.length];
          final t = await _round(tester, h);
          results[h.name]!.add({
            'pushPopUs': t.pushPop,
            'deepLinkUs': t.deepLink,
          });
        }
      }
      for (final MapEntry(key: name, value: runs) in results.entries) {
        String sorted(String key) {
          final v = runs.map((m) => m[key]!.round()).toList()..sort();
          return '${v.join(' / ')} (median ${v[v.length ~/ 2 - 1]}–${v[v.length ~/ 2]})';
        }

        // ignore: avoid_print
        print(
          'INTERLEAVED $name push+pop ${sorted('pushPopUs')}; '
          'deep link ${sorted('deepLinkUs')}',
        );
      }
      Directory('results').createSync();
      File('results/interleaved.json').writeAsStringSync(jsonEncode(results));
    },
    skip: !const bool.fromEnvironment('INTERLEAVED'),
    timeout: const Timeout(Duration(minutes: 40)),
  );
}
