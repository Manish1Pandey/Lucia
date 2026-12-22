// Row 11 (Mac JIT, one frame per cart add), precision method (2026-12-22,
// "frames"): the same shops and the same timed loop as the "frame cost"
// tests in scenario_test.dart (`microsPerAdd`, imported, unchanged), with
// less noise per round, the same way for every library:
//
// * All 10 shops in one process, each warmed first (50 adds + 3 runs of
//   200), so no library pays the framework's JIT warm-up for the others.
// * Interleaved: [cycles] passes over all shops, one timed run of 200 adds
//   per shop per pass, start position rotated by one every pass (and by ROT
//   between processes); a slow moment of the machine lands on every shop
//   alike instead of on one library's process.
// * The round's value is the median of the [cycles] runs (was the median
//   of 5 in a separate process per library).
// * `Get.reset()` after every run for every shop, as in scenario_test.dart.
//
// Writes nothing (scenario_test.dart's tearDownAll, which rewrites
// results/scenario.json, is not run from here).
//
// Run: flutter test --dart-define=ROT=n test/frame_interleaved_bench_test.dart
import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_comparison/lucia_watchtext_shop.dart';
import 'package:lucia_comparison/shared.dart';

import 'scenario_test.dart' as s;

const rot = int.fromEnvironment('ROT');
const cycles = int.fromEnvironment('CYCLES', defaultValue: 30);

/// The shops of scenario_test.dart, plus Lucia with the opt-in `WatchText`
/// for the cart count and total (lib/lucia_watchtext_shop.dart).
final shops = <String, s.Shop>{
  for (final MapEntry(:key, :value) in s.shops.entries) key: value.$1,
  'Lucia WatchText': LuciaWatchTextShop.new,
};

/// scenario_test.dart's `microsPerAdd`: the same timed loop for every shop.
/// Only the closing check differs: it also finds text a `WatchText` shows
/// (it is on screen, but not a `Text` widget): a painted paragraph reads
/// "Cart: <adds>", the same check for every shop.
Future<double> microsPerAdd(WidgetTester tester, s.Shop build, int adds) async {
  final api = FakeApi();
  await tester.pumpWidget(app(build(api)));
  await tester.enterText(find.byType(EditableText), 'apple');
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump();
  final button = find.text('Add apple').first;
  final timer = Stopwatch()..start();
  for (var i = 0; i < adds; i++) {
    await tester.tap(button);
    await tester.pump();
  }
  timer.stop();
  expect(
    tester.allRenderObjects
        .whereType<RenderParagraph>()
        .any((p) => p.text.toPlainText() == 'Cart: $adds'),
    isTrue,
  );
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
  return timer.elapsedMicroseconds / adds;
}

void main() {
  final names = shops.keys.toList();
  List<String> rotated(int k) => [
    ...names.skip(k % names.length),
    ...names.take(k % names.length),
  ];
  testWidgets('frame interleaved', (tester) async {
    for (final name in rotated(rot)) {
      final build = shops[name]!;
      await microsPerAdd(tester, build, 50);
      Get.reset();
      for (var i = 0; i < 3; i++) {
        await microsPerAdd(tester, build, 200);
        Get.reset();
      }
    }
    final t = {for (final n in names) n: <double>[]};
    for (var k = 0; k < cycles; k++) {
      for (final name in rotated(rot + k)) {
        final us = await microsPerAdd(tester, shops[name]!, 200);
        t[name]!.add(us);
        // Each pass, every shop back to back: pairs for a paired test.
        // ignore: avoid_print
        print('PASS $k $name ${us.toStringAsFixed(1)}');
        Get.reset();
      }
    }
    for (final name in names) {
      final xs = t[name]!..sort();
      final n = xs.length;
      final med = n.isOdd ? xs[n ~/ 2] : (xs[n ~/ 2 - 1] + xs[n ~/ 2]) / 2;
      // ignore: avoid_print
      print('FRAME $name ${med.toStringAsFixed(1)}');
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}
