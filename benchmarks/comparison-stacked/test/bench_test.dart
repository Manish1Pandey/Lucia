// stacked vs Lucia in the same process. Same rule for every contender:
// warm-up of 20 runs or 0.5 s (whichever comes first), then median of 5.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison_stacked/bench/collections.dart' as coll;
import 'package:lucia_comparison_stacked/bench/core.dart' as core;

typedef Run = Future<int> Function();

void main() {
  final results = <String, Map<String, Object>>{
    'plain': {},
    'derived': {'stacked': '-'},
    'collection': {},
  };

  final rows = <(String, Map<String, Run>, int updates, int expectedSum)>[
    ('plain', core.plainRow, core.n, core.n * (core.n + 1)),
    ('derived', core.derivedRow, core.n, core.n * (core.n + 1)),
    ('collection', coll.collectionRow, coll.n, coll.collectionLengths),
  ];

  for (final (row, contenders, updates, expectedSum) in rows) {
    for (final MapEntry(key: name, value: run) in contenders.entries) {
      test('$name: $row', () async {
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
        final ns = (times[2] * 1000 / updates).round();
        // sink = listener calls + the values read back by hand.
        final listenerCalls = sink! - expectedSum;
        results[row]![name] = {
          'ns_per_update_median': ns,
          'listener_calls': listenerCalls,
        };
        // ignore: avoid_print
        print('BENCH $row $name $ns ns/update, $listenerCalls listener calls');
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/bench.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
