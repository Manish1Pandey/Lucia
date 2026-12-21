// Rows 17/18 re-check (tiesweep 2026-12-20): the same method as
// watch_rebuild_rotated_bench_test.dart (shared warm-up, every contender in
// one process, order rotated by ROT, median of 5 runs of 200 pump steps),
// plus the setState floor and the opt-in lean cells (LeanIntCell, ItemsCell)
// as extra Lucia contenders. Run with --dart-define=ROT=n.
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart' as lucia;
import 'package:flutter_test/flutter_test.dart';

import 'watch_rebuild_bench_test.dart' as b;

const rot = int.fromEnvironment('ROT');

Widget _host(Widget child) =>
    Directionality(textDirection: TextDirection.ltr, child: child);

b.Contender luciaLeanCounter() {
  final cell = lucia.LeanIntCell(0);
  return b.Contender(
    _host(lucia.Watch((_) => Text('${cell.value}'))),
    () => cell.value++,
    dispose: cell.dispose,
  );
}

b.Contender luciaItemsScopeList() {
  late lucia.ItemsCell<int> cart;
  return b.Contender(
    _host(
      lucia.Scope(
        create: [() => cart = lucia.ItemsCell<int>()],
        child: lucia.Watch(
          (context) => Text('${context.of<lucia.ItemsCell<int>>().length}'),
        ),
      ),
    ),
    () => cart.add(1),
  );
}

b.Contender luciaItemsDirectList() {
  final cart = lucia.ItemsCell<int>();
  return b.Contender(
    _host(lucia.Watch((_) => Text('${cart.length}'))),
    () => cart.add(1),
    dispose: cart.dispose,
  );
}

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
    'counter floor setState': b.plainCounter,
    'counter lucia direct': b.luciaDirectCounter,
    'counter lucia scope': b.luciaScopeCounter,
    'counter lucia lean': luciaLeanCounter,
    'counter provider watch': b.providerWatchCounter,
    'counter provider consumer': b.providerConsumerCounter,
    'counter getx': b.getxCounter,
    'list lucia scope': b.luciaScopeList,
    'list lucia items scope': luciaItemsScopeList,
    'list lucia items direct': luciaItemsDirectList,
    'list getx': b.getxList,
    'list provider': b.providerList,
  };
  final names = all.keys.toList();
  final order = [
    ...names.skip(rot % names.length),
    ...names.take(rot % names.length),
  ];
  testWidgets('rotated', (tester) async {
    final w = b.plainCounter();
    await tester.pumpWidget(w.widget);
    for (var i = 0; i < 30; i++) {
      await _run(tester, w);
    }
    // Unmount the warm-up tree, so a floor contender that comes first gets
    // a fresh State (same widget type at the same place would be reused).
    await tester.pumpWidget(const SizedBox());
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
