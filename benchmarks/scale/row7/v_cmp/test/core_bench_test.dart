import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bench/core.dart';

void main() {
  final results = <String, Map<String, Object>>{'plain': {}, 'derived': {}};

  for (final (row, contenders) in [
    ('plain', plainRow),
    ('derived', derivedRow),
  ])
    for (final MapEntry(key: name, value: run) in contenders.entries) {
      test('$name: $row $n updates', () async {
        await run(); // warm-up (JIT)
        final times = <int>[];
        int? sink;
        for (var i = 0; i < 5; i++) {
          final timer = Stopwatch()..start();
          sink = await run();
          times.add(timer.elapsedMicroseconds);
        }
        times.sort();
        final listenerCalls =
            sink! - n * (n + 1); // sink = listener calls + sum(2i)
        results[row]![name] = {
          'ns_per_update_median': (times[2] * 1000 / n).round(),
          'listener_calls': listenerCalls,
        };
        // ignore: avoid_print
        print(
          'CORE $row $name ${(times[2] * 1000 / n).round()} $listenerCalls',
        );
      }, timeout: const Timeout(Duration(minutes: 5)));
    }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/core_bench.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
