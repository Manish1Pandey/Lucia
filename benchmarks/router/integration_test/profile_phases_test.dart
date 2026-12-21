// Where a push frame's time goes, per router, in profile mode on macOS:
//
//   flutter drive --profile -d macos \
//     --driver=test_driver/integration_test.dart \
//     --target=integration_test/profile_phases_test.dart
//
// For each router: 10 warm-up push + pop pairs, then 40 timed pushes. For
// each timed push, the framework's own timeline blocks of the frame that
// shows it are collected (`FlutterTimeline`): BUILD, LAYOUT, PAINT,
// COMPOSITING, FINALIZE TREE and the rest, average µs per push. A second
// pass with `debugProfileBuildsEnabled` adds every widget's build time
// (inclusive, so nested widgets count in their parents too) and prints the
// 25 most expensive widget types.
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

import '../test/getx_test.dart' as getx;
import '../test/go_router_test.dart' as go;
import '../test/lucia_router_test.dart' as lucia;
import '../test/support/harness.dart';

const _warmUp = 10;
const _n = 40;

Future<Map<String, double>> _pushes(
  WidgetTester tester,
  Harness h, {
  required bool widgets,
}) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pumpAndSettle();
  await launch(tester, h);
  await signIn(tester);
  await tapText(tester, 'Open list');
  final totals = <String, double>{};
  debugProfileBuildsEnabled = widgets;
  try {
    for (var i = 0; i < _warmUp + _n; i++) {
      FlutterTimeline.debugReset();
      late Future<Object?> result;
      result = h.pushDetail(1);
      await tester.pump();
      final timings = FlutterTimeline.debugCollect();
      FlutterTimeline.debugReset();
      if (i >= _warmUp) {
        for (final block in timings.timedBlocks) {
          totals[block.name] = (totals[block.name] ?? 0) + block.duration;
        }
      }
      await tester.pumpAndSettle();
      h.pop('x');
      await tester.pumpAndSettle();
      await result;
    }
  } finally {
    debugProfileBuildsEnabled = false;
  }
  h.tearDown();
  return {for (final e in totals.entries) e.key: e.value / _n};
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('push frame phases', (tester) async {
    FlutterTimeline.debugCollectionEnabled = true;
    final routers = <Harness>[
      lucia.LuciaHarness(),
      go.GoHarness(),
      getx.GetXHarness(),
    ];
    for (final widgets in [false, true]) {
      final results = <String, Map<String, double>>{};
      // Twice, alternating, and keep the second: the first warms up.
      for (var pass = 0; pass < 2; pass++) {
        for (final h in routers) {
          results[h.name] = await _pushes(tester, h, widgets: widgets);
        }
      }
      final names = <String>{for (final r in results.values) ...r.keys};
      final rows = names.toList()
        ..sort(
          (a, b) => (results['lucia_router']![b] ?? 0).compareTo(
            results['lucia_router']![a] ?? 0,
          ),
        );
      final shown = widgets ? rows.take(40) : rows;
      final out = StringBuffer(
        widgets
            ? 'WIDGETS (µs per push, inclusive)\n'
            : 'PHASES (µs per push)\n',
      );
      out.writeln('name | lucia_router | go_router | getx');
      for (final name in shown) {
        String f(String r) => (results[r]![name] ?? 0).toStringAsFixed(1);
        out.writeln(
          '$name | ${f('lucia_router')} | ${f('go_router')} | ${f('getx')}',
        );
      }
      // ignore: avoid_print
      print(out);
    }
    FlutterTimeline.debugCollectionEnabled = false;
  });
}
