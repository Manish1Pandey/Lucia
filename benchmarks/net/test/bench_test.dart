// Benchmarks under flutter test (JIT, all 6 clients).
// Run: flutter test test/bench_test.dart   -> writes results/bench_jit.json
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net_comparison/harness/bench.dart';
import 'package:lucia_net_comparison/harness/clients.dart';
import 'package:lucia_net_comparison/harness/contract.dart';
import 'package:lucia_net_comparison/harness/server.dart';
import 'package:lucia_net_comparison/harness/server_isolate.dart';

void main() {
  test('benchmarks', () async {
    Lucia.logger = Logger(level: LogLevel.off);
    final (baseUrl, iso) = await spawnServer();
    final results = <String, Map<String, double>>{};
    // Two passes in alternating order to even out ordering effects; keep the
    // better median of the two passes per metric.
    final names = allClients.keys.toList();
    for (final order in [names, names.reversed.toList()]) {
      for (final name in order) {
        final c = allClients[name]!(ClientConfig(
          baseUrl: baseUrl,
          tokens: TokenStore(baseUrl, token: 't0'),
          log: (_) {},
        ));
        final r = await benchClient(c);
        c.close();
        final prev = results[name];
        results[name] = prev == null
            ? r
            : {
                'seq_rps': [prev['seq_rps']!, r['seq_rps']!].reduce((a, b) => a > b ? a : b),
                'par_rps': [prev['par_rps']!, r['par_rps']!].reduce((a, b) => a > b ? a : b),
                'download_ms': [prev['download_ms']!, r['download_ms']!].reduce((a, b) => a < b ? a : b),
              };
        // ignore: avoid_print
        print('$name $r');
      }
    }
    results['lucia_net (stream download)'] = {'download_ms': await luciaStreamDownloadMs(baseUrl)};
    iso.kill();
    Directory('results').createSync();
    File('results/bench_jit.json')
        .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
  }, timeout: const Timeout(Duration(minutes: 20)));
}
