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
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';

import 'scenario_test.dart' as s;

const rot = int.fromEnvironment('ROT');
const cycles = int.fromEnvironment('CYCLES', defaultValue: 30);

void main() {
  final names = s.shops.keys.toList();
  List<String> rotated(int k) => [
    ...names.skip(k % names.length),
    ...names.take(k % names.length),
  ];
  testWidgets('frame interleaved', (tester) async {
    for (final name in rotated(rot)) {
      final build = s.shops[name]!.$1;
      await s.microsPerAdd(tester, build, 50);
      Get.reset();
      for (var i = 0; i < 3; i++) {
        await s.microsPerAdd(tester, build, 200);
        Get.reset();
      }
    }
    final t = {for (final n in names) n: <double>[]};
    for (var k = 0; k < cycles; k++) {
      for (final name in rotated(rot + k)) {
        t[name]!.add(await s.microsPerAdd(tester, s.shops[name]!.$1, 200));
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
