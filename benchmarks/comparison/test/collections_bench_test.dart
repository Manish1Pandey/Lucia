import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bench/collections.dart';

void main() {
  final contenders = collectionRow;
  const lengths = collectionLengths;

  for (final MapEntry(key: name, value: run) in contenders.entries) {
    test('$name: collection appends', () async {
      // Warm-up, the same rule for every library: 20 runs or 0.5 s,
      // whichever comes first, so the JIT has compiled the hot path.
      final warm = Stopwatch()..start();
      for (var i = 0; i < 20 && warm.elapsedMilliseconds < 500; i++) {
        await run();
      }
      final times = <int>[];
      int? sink;
      for (var i = 0; i < 5; i++) {
        final timer = Stopwatch()..start();
        sink = await run();
        times.add(timer.elapsedMicroseconds);
      }
      times.sort();
      final listenerCalls = sink! - lengths;
      // ignore: avoid_print
      print('COLL $name ${(times[2] * 1000 / n).round()} $listenerCalls');
    }, timeout: const Timeout(Duration(minutes: 5)));
  }
}
