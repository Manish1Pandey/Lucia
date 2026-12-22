// Row 16 (list append) on a real phone, paired: the libraries near the
// floor run back to back inside one pair, so they share the CPU state.
//   flutter build apk --profile --target integration_test/row16_ab_test.dart
//   (install, start the app; read the LUCIA_AB lines from the phone log)
//
// Why paired: on a phone the scheduler moves the UI thread between small
// and big cores and changes clock speed. In micro_rows_test.dart each
// library runs seconds or minutes after the others (Riverpod's list loop
// alone takes 16 s a round), so one round can see 25 ns per append and the
// next 75 ns for the same code. Here every pair starts with the same busy
// warm-up (200 ms of Provider's loop, for every library alike), then times
// each library once, in an order rotated per pair, with no pause between.
//
// The same loops as micro_rows_test.dart (collections.dart and
// floorfree.dart), each timed as 20 runs back to back (about 10 ms), since
// one run of 10 000 appends takes well under a millisecond.
// Libraries: Lucia (ListCell, the default), Lucia's IntListCell, Provider
// and GetX. The other rivals are 2x (signals) to 10 000x slower on this
// row (results/device_redmi_micro3.log) and are left out.

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_comparison/bench/collections.dart' as coll;
import 'package:lucia_comparison/bench/floorfree.dart' as ff;

const pairs = int.fromEnvironment('PAIRS', defaultValue: 60);
const repeat = 20;

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;
  testWidgets('row 16 paired', (tester) async {
    final runs = <String, Future<int> Function()>{
      'Lucia': coll.collectionRow['Lucia']!,
      'Lucia-int': coll.luciaInt,
      'Provider': coll.collectionRow['Provider']!,
      'GetX': coll.collectionRow['GetX']!,
      'Lucia/ff': ff.luciaColl2,
      'Lucia-int/ff': ff.luciaIntColl2,
      'Provider/ff': ff.providerColl2,
      'GetX/ff': ff.getxColl2,
    };
    // Each pair of methods must agree (the listener-call checks).
    expect(await ff.luciaColl2(), await coll.collectionRow['Lucia']!());
    expect(await ff.luciaIntColl2(), await coll.luciaInt());
    expect(await ff.providerColl2(), await coll.collectionRow['Provider']!());
    expect(await ff.getxColl2(), await coll.collectionRow['GetX']!());

    for (final run in runs.values) {
      for (var i = 0; i < 40; i++) {
        await run();
      }
    }
    final names = runs.keys.toList();
    for (var p = 0; p < pairs; p++) {
      // Outside the timed window: give the UI thread back to Android (no
      // "not responding" kill), then the same warm-up for every library.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final warm = Stopwatch()..start();
      while (warm.elapsedMilliseconds < 200) {
        await ff.providerColl2();
      }
      final ns = <String, double>{};
      for (var i = 0; i < names.length; i++) {
        final name = names[(i + p) % names.length];
        final run = runs[name]!;
        final timer = Stopwatch()..start();
        for (var r = 0; r < repeat; r++) {
          await run();
        }
        ns[name] =
            (timer.elapsedMicroseconds * 100000 / (repeat * coll.n)).round() /
            100;
      }
      // ignore: avoid_print
      print('LUCIA_AB ${jsonEncode({'pair': p, 'ns': ns})}');
    }
  }, timeout: const Timeout(Duration(minutes: 30)));
}
