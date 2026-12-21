import 'package:flutter_test/flutter_test.dart';
import 'package:row7_bench/core.dart';

void main() {
  for (final (row, contenders) in [('plain', plainRow), ('derived', derivedRow)])
    for (final MapEntry(key: name, value: run) in contenders.entries) {
      if (!(name == 'Lucia')) continue;
      test('$name: $row', () async {
        await run(); // warm-up (JIT)
        final times = <int>[];
        int? sink;
        for (var i = 0; i < 5; i++) {
          final timer = Stopwatch()..start();
          sink = await run();
          times.add(timer.elapsedMicroseconds);
        }
        times.sort();
        final listenerCalls = sink! - n * (n + 1);
        // ignore: avoid_print
        print('LONLY $row $name ${(times[2] * 1000 / n).round()} $listenerCalls');
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
}
