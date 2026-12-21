// plain / derived / collection rows for async_redux and states_rebuilder,
// with Lucia's rows run in the same process as the reference.
// Same rule for every library: warm-up 20 runs or 0.5 s, whichever comes
// first, then the median of 5 timed runs.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_comparison/bench/collections.dart'
    as coll
    show collectionLengths, n;
import 'package:lucia_comparison/bench/core.dart' as core show n;
import 'package:lucia_comparison/more2/bench_more2.dart';

void main() {
  final results = <String, Map<String, Object>>{};

  for (final (row, contenders, updates, expectedSum) in [
    ('plain', plainRow, core.n, core.n * (core.n + 1)),
    ('derived', derivedRow, core.n, core.n * (core.n + 1)),
    ('collection', collectionRow, coll.n, coll.collectionLengths),
  ]) {
    results[row] = {};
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
        final listenerCalls = sink! - expectedSum;
        results[row]![name] = {
          'ns_per_update_median': ns,
          'listener_calls': listenerCalls,
          'updates': updates,
        };
        // ignore: avoid_print
        print('MORE2 $row $name $ns ns $listenerCalls/$updates calls');
        expect(listenerCalls, updates, reason: 'one listener call per update');
      }, timeout: const Timeout(Duration(minutes: 5)));
    }
  }

  tearDownAll(() {
    Directory('results').createSync();
    File('results/more2_bench.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  });
}
