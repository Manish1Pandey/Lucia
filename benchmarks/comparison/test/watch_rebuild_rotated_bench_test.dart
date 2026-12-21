// Order-fair rerun of watch_rebuild_bench_test.dart: every contender runs in
// the same process after a shared warm-up, in an order rotated by ROT.
// Prints per-contender median of 5 runs. Run with --dart-define=ROT=n.
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'watch_rebuild_bench_test.dart' as b;

const rot = int.fromEnvironment('ROT');

Future<int> _run(WidgetTester tester, b.Contender c) async {
  final timer = Stopwatch()..start();
  for (var i = 0; i < b.steps; i++) {
    c.change();
    await tester.pump();
  }
  return timer.elapsedMicroseconds;
}

void main() {
  final all = <String, b.Contender Function()>{
    'counter lucia direct': b.luciaDirectCounter,
    'counter lucia scope': b.luciaScopeCounter,
    'counter provider watch': b.providerWatchCounter,
    'counter provider consumer': b.providerConsumerCounter,
    'counter getx': b.getxCounter,
    'counter signals': b.signalsCounter,
    'list lucia scope': b.luciaScopeList,
    'list getx': b.getxList,
    'list provider': b.providerList,
  };
  final names = all.keys.toList();
  final order = [...names.skip(rot % names.length), ...names.take(rot % names.length)];
  testWidgets('rotated', (tester) async {
    // Shared warm-up of the framework.
    final w = b.plainCounter();
    await tester.pumpWidget(w.widget);
    for (var i = 0; i < 30; i++) {
      await _run(tester, w);
    }
    for (final name in order) {
      final c = all[name]!();
      await tester.pumpWidget(c.widget);
      final warm = Stopwatch()..start();
      var runs = 0;
      while (runs < 20 || warm.elapsedMilliseconds < 500) {
        await _run(tester, c);
        runs++;
      }
      final t = <int>[];
      for (var i = 0; i < 5; i++) {
        t.add(await _run(tester, c));
      }
      t.sort();
      // ignore: avoid_print
      print('ROT $name ${(t[2] / b.steps).toStringAsFixed(2)}');
      await tester.pumpWidget(const SizedBox());
      c.dispose?.call();
    }
  }, timeout: const Timeout(Duration(minutes: 10)));
}
