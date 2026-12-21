// AOT benchmark (dart compile exe). GetConnect is left out: package:get
// imports Flutter, so it cannot be compiled outside the Flutter engine.
import 'dart:convert';
import 'dart:io';

import 'package:lucia/lucia.dart';
import 'package:lucia_net_comparison/clients/chopper_client.dart';
import 'package:lucia_net_comparison/clients/dio_client.dart';
import 'package:lucia_net_comparison/clients/http_client.dart';
import 'package:lucia_net_comparison/clients/lucia_net_client.dart';
import 'package:lucia_net_comparison/clients/retrofit_client.dart';
import 'package:lucia_net_comparison/harness/bench.dart';
import 'package:lucia_net_comparison/harness/contract.dart';
import 'package:lucia_net_comparison/harness/server.dart';
import 'package:lucia_net_comparison/harness/server_isolate.dart';

Future<void> main() async {
  Lucia.logger = Logger(level: LogLevel.off);
  final (baseUrl, iso) = await spawnServer();
  final makers = <String, ApiClient Function(ClientConfig)>{
    'lucia_net': LuciaNetClient.new,
    'http': HttpPackageClient.new,
    'dio': DioClient.new,
    'chopper': ChopperApiClient.new,
    'retrofit': RetrofitClient.new,
  };
  final results = <String, Map<String, double>>{};
  final names = makers.keys.toList();
  for (final order in [names, names.reversed.toList()]) {
    for (final name in order) {
      final c = makers[name]!(ClientConfig(
          baseUrl: baseUrl, tokens: TokenStore(baseUrl, token: 't0'), log: (_) {}));
      final r = await benchClient(c);
      c.close();
      final p = results[name];
      results[name] = p == null
          ? r
          : {
              'seq_rps': p['seq_rps']! > r['seq_rps']! ? p['seq_rps']! : r['seq_rps']!,
              'par_rps': p['par_rps']! > r['par_rps']! ? p['par_rps']! : r['par_rps']!,
              'download_ms': p['download_ms']! < r['download_ms']! ? p['download_ms']! : r['download_ms']!,
            };
      print('$name $r');
    }
  }
  results['lucia_net (stream download)'] = {'download_ms': await luciaStreamDownloadMs(baseUrl)};
  iso.kill();
  Directory('results').createSync();
  File('results/bench_aot.json')
      .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(results));
}
