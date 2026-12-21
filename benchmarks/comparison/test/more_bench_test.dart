// State-only speed for the libraries in lib/more/, with Lucia's own rows from
// lib/bench/ run in the same process as the reference. Same rule for every
// row and library: warm-up of 20 runs or 0.5 s (whichever comes first), then
// the median of 5 timed runs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bench/collections.dart' as coll;
import 'package:lucia_comparison/bench/core.dart' as core;
import 'package:lucia_comparison/more/bench_more.dart';

void main() {
  final results = <String, Map<String, Object>>{
    'plain': {},
    'derived': {},
    'collection': {},
  };

  for (final (row, contenders, ops, sumOfValues) in [
    ('plain', plainRow, core.n, core.n * (core.n + 1)),
    ('derived', derivedRow, core.n, core.n * (core.n + 1)),
    ('collection', collectionRow, coll.n, coll.collectionLengths),
  ]) {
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
        final ns = (times[2] * 1000 / ops).round();
        final listenerCalls = sink! - sumOfValues;
        results[row]![name] = {
          'ns_per_op_median': ns,
          'listener_calls': listenerCalls,
        };
        // ignore: avoid_print
        print('MORE $row $name $ns $listenerCalls');
      }, timeout: const Timeout(Duration(minutes: 10)));
    }
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/more_bench.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
