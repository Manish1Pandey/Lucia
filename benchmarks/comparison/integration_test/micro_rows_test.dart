// Rows 15 (plain update) and 16 (list append) only, compiled ahead of time
// (profile mode) and run on a real device:
//   flutter drive --profile -d <device> --driver=test_driver/perf_driver.dart \
//     --target=integration_test/micro_rows_test.dart --dart-define=DEVICE=<name>
// Writes results/micro_<name>.json. Same timing as device_bench_test.dart
// (median of 5 runs after the same warm-up), more rounds, rotated order.
// Two methods, each applied identically to every library:
//   ns_plain / ns_collection:   the loops of core.dart / collections.dart
//   ns_plain2 / ns_collection2: the same loops with the listener counting
//                               into its own variable (floorfree.dart)
// Lucia's opt-in holders are extra keys on the Lucia entry:
//   ns_plain_lean, ns_plain2_lean (LeanIntCell),
//   ns_collection_int, ns_collection2_int (IntListCell).

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia_comparison/bench/collections.dart' as coll;
import 'package:lucia_comparison/bench/core.dart' as core;
import 'package:lucia_comparison/bench/floorfree.dart' as ff;

const device = String.fromEnvironment('DEVICE', defaultValue: 'device');
const rounds = int.fromEnvironment('ROUNDS', defaultValue: 7);

double median(List<num> values) {
  final sorted = [...values]..sort();
  return sorted.isEmpty ? double.nan : sorted[sorted.length ~/ 2].toDouble();
}

/// Median ns per operation over 5 runs after the same warm-up for all
/// (as device_bench_test.dart, kept to 0.01 ns instead of whole ns).
Future<double> nsPer(Future<int> Function() run, int ops) async {
  final warm = Stopwatch()..start();
  for (var i = 0; i < 20 && warm.elapsedMilliseconds < 500; i++) {
    await run();
    await Future<void>.delayed(Duration.zero); // let the UI thread run
  }
  final times = <int>[];
  for (var i = 0; i < 5; i++) {
    final timer = Stopwatch()..start();
    await run();
    times.add(timer.elapsedMicroseconds);
    // Outside the timed window, the same for every library.
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  return (median(times) * 100000 / ops).round() / 100;
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  testWidgets('micro rows 15/16 ($device)', (tester) async {
    // Libraries that have both methods. 'signals-noobs' (signals with its
    // debug observer off) has no floor-free twin; in profile builds the
    // observer is off anyway, so it equals 'signals' here.
    final names = core.plainRow.keys
        .where((n) => ff.plainRow2.containsKey(n) && ff.collectionRow2.containsKey(n))
        .toList();
    final samples = <String, Map<String, List<num>>>{
      for (final n in names) n: {},
    };
    void add(String lib, String key, num value) =>
        samples[lib]!.putIfAbsent(key, () => []).add(value);

    // The listener-call checks: every loop returns the same total in both
    // methods, so a wrong rewrite fails here instead of giving a number.
    for (final lib in names) {
      expect(await ff.plainRow2[lib]!(), await core.plainRow[lib]!(),
          reason: '$lib plain');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(await ff.collectionRow2[lib]!(), await coll.collectionRow[lib]!(),
          reason: '$lib collection');
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(await ff.luciaLeanPlain2(), await core.luciaLeanPlain());
    expect(await ff.luciaIntColl2(), await coll.luciaInt());

    for (var round = 0; round < rounds; round++) {
      final order = [
        for (var i = 0; i < names.length; i++)
          names[(i + round * 3) % names.length],
      ];
      for (final lib in order) {
        final lucia = lib == 'Lucia';
        // Alternate the method order per round.
        final steps = <(String, Future<int> Function(), int)>[
          ('ns_plain', core.plainRow[lib]!, core.n),
          if (lucia) ('ns_plain_lean', core.luciaLeanPlain, core.n),
          ('ns_plain2', ff.plainRow2[lib]!, core.n),
          if (lucia) ('ns_plain2_lean', ff.luciaLeanPlain2, core.n),
          ('ns_collection', coll.collectionRow[lib]!, coll.n),
          if (lucia) ('ns_collection_int', coll.luciaInt, coll.n),
          ('ns_collection2', ff.collectionRow2[lib]!, coll.n),
          if (lucia) ('ns_collection2_int', ff.luciaIntColl2, coll.n),
        ];
        for (final (key, run, ops) in round.isEven ? steps : steps.reversed) {
          final t0 = DateTime.now();
          add(lib, key, await nsPer(run, ops));
          // ignore: avoid_print
          print('LUCIA_STEP r$round $lib $key ${DateTime.now().difference(t0).inMilliseconds} ms');
          // Outside the timed window: give the UI thread back to Android
          // so a long run is not killed as not responding (ANR).
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      for (final MapEntry(key: lib, value: m) in samples.entries) {
        // ignore: avoid_print
        print('LUCIA_MICRO ${jsonEncode({'device': device, 'round': round, 'lib': lib, 'samples': m})}');
      }
    }

    binding.reportData = {
      'out': 'micro_$device',
      'device': device,
      'rounds': rounds,
      'samples': samples,
      'median': {
        for (final MapEntry(key: lib, value: m) in samples.entries)
          lib: {for (final e in m.entries) e.key: median(e.value)},
      },
    };
  }, timeout: Timeout.none);
}
