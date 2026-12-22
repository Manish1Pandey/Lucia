// Rows 17/18, precision method (2026-12-22, "frames"): the same 24
// contenders and widgets as fill_rebuild_bench_test.dart (imported from
// there, unchanged), measured with less noise per round, the same way for
// every contender:
//
// * Interleaved: instead of one block of 5 runs per contender, one round
//   makes [cycles] passes over all contenders; each pass times one run of
//   [b.steps] frames per contender, with the start position rotated by one
//   every pass (and by ROT between processes). A slow moment of the machine
//   (another process, a GC, a clock change) lands on every contender alike
//   instead of on whichever block happened to run then.
// * Fresh instance per timed run: every run creates the contender, mounts
//   it, makes [b.steps] untimed changes (re-warm after the swap) and then
//   [b.steps] timed changes, then disposes it. So every contender runs on
//   the same small state (count / list length 200-400), and list
//   contenders that copy or compare the whole list are not slowed by a
//   list that grew during the warm-up.
// * The round's value is the median of the [cycles] timed runs (was the
//   median of 5), so it is far less sensitive to one bad run.
// * Same checks as before: counted builders must rebuild once per step,
//   `WatchText` must show the number of changes made.
//
// Warm-up as before: 30 runs of the setState floor, then every contender
// at least 20 runs and 500 ms on one instance, before the first pass.
//
// Run: flutter test --dart-define=ROT=n test/fill_rebuild_interleaved_bench_test.dart
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fill_rebuild_bench_test.dart' as f;
import 'watch_rebuild_bench_test.dart' as b;

const rot = int.fromEnvironment('ROT');
const cycles = int.fromEnvironment('CYCLES', defaultValue: 40);

Future<int> _run(WidgetTester tester, b.Contender c) async {
  final timer = Stopwatch()..start();
  for (var i = 0; i < b.steps; i++) {
    c.change();
    await Future<void>.microtask(() {});
    await tester.pump();
  }
  return timer.elapsedMicroseconds;
}

void main() {
  const counted = {
    'counter bloc',
    'counter riverpod',
    'counter redux',
    'counter signals builder',
    'list signals builder',
    'list bloc',
    'list riverpod',
    'list redux',
    'list provider selector',
  };
  const shown = {'counter lucia watchtext', 'list lucia watchtext'};
  final all = <String, b.Contender Function()>{
    'counter floor setState': b.plainCounter,
    'counter lucia direct': b.luciaDirectCounter,
    'counter lucia scope': b.luciaScopeCounter,
    'counter lucia watchtext': f.luciaWatchTextCounter,
    'counter provider watch': b.providerWatchCounter,
    'counter provider consumer': b.providerConsumerCounter,
    'counter getx': b.getxCounter,
    'counter signals': b.signalsCounter,
    'counter signals builder': f.signalsBuilderCounter,
    'counter mobx': b.mobxCounter,
    'counter bloc': f.blocCounter,
    'counter riverpod': f.riverpodCounter,
    'counter redux': f.reduxCounter,
    'list lucia scope': b.luciaScopeList,
    'list lucia watchtext': f.luciaWatchTextList,
    'list provider': b.providerList,
    'list provider selector': f.providerSelectorList,
    'list getx': b.getxList,
    'list signals': b.signalsList,
    'list signals builder': f.signalsBuilderList,
    'list mobx': b.mobxList,
    'list bloc': f.blocList,
    'list riverpod': f.riverpodList,
    'list redux': f.reduxList,
  };
  final names = all.keys.toList();
  List<String> rotated(int k) => [
    ...names.skip(k % names.length),
    ...names.take(k % names.length),
  ];

  Future<void> unmount(WidgetTester tester, b.Contender c) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    c.dispose?.call();
  }

  testWidgets('interleaved', (tester) async {
    final w = b.plainCounter();
    await tester.pumpWidget(w.widget);
    for (var i = 0; i < 30; i++) {
      await _run(tester, w);
    }
    await tester.pumpWidget(const SizedBox());
    for (final name in rotated(rot)) {
      final c = all[name]!();
      await tester.pumpWidget(c.widget);
      final warm = Stopwatch()..start();
      var runs = 0;
      while (runs < 20 || warm.elapsedMilliseconds < 500) {
        await _run(tester, c);
        runs++;
      }
      await unmount(tester, c);
    }
    final t = {for (final n in names) n: <int>[]};
    for (var k = 0; k < cycles; k++) {
      for (final name in rotated(rot + k)) {
        final c = all[name]!();
        await tester.pumpWidget(c.widget);
        await _run(tester, c);
        f.builds = 0;
        final us = await _run(tester, c);
        t[name]!.add(us);
        // Each pass, every contender back to back: pairs for a paired test.
        // ignore: avoid_print
        print('PASS $k $name ${(us / b.steps).toStringAsFixed(2)}');
        if (counted.contains(name)) {
          expect(f.builds, b.steps, reason: '$name rebuilt ${f.builds} times');
        }
        if (shown.contains(name)) {
          final p = tester.renderObject<RenderParagraph>(find.byType(RichText));
          expect(p.text.toPlainText(), '${2 * b.steps}');
        }
        await unmount(tester, c);
      }
    }
    for (final name in names) {
      final xs = t[name]!..sort();
      final n = xs.length;
      final med = n.isOdd ? xs[n ~/ 2] : (xs[n ~/ 2 - 1] + xs[n ~/ 2]) / 2;
      // ignore: avoid_print
      print('ROT $name ${(med / b.steps).toStringAsFixed(2)}');
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}
