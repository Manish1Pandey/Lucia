// Peak RSS growth while downloading 5 MB five times. One client per process:
//   flutter test test/memory_test.dart --dart-define=CLIENT=dio
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net_comparison/harness/clients.dart';
import 'package:lucia_net_comparison/harness/contract.dart';
import 'package:lucia_net_comparison/harness/server.dart';
import 'package:lucia_net_comparison/harness/server_isolate.dart';

void main() {
  test('memory', () async {
    const name = String.fromEnvironment('CLIENT');
    Lucia.logger = Logger(level: LogLevel.off);
    final (baseUrl, iso) = await spawnServer();
    final c = allClients[name]!(ClientConfig(
        baseUrl: baseUrl, tokens: TokenStore(baseUrl, token: 't0'), log: (_) {}));
    await c.getItem(1);
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final base = ProcessInfo.currentRss;
    var peak = base;
    final timer = Timer.periodic(const Duration(milliseconds: 1), (_) {
      final r = ProcessInfo.currentRss;
      if (r > peak) peak = r;
    });
    for (var i = 0; i < 5; i++) {
      expect(await c.download(), TestServer.largeSize);
      final r = ProcessInfo.currentRss;
      if (r > peak) peak = r;
    }
    timer.cancel();
    c.close();
    iso.kill();
    Directory('results').createSync();
    final f = File('results/memory.json');
    final all = f.existsSync() ? jsonDecode(f.readAsStringSync()) as Map<String, dynamic> : <String, dynamic>{};
    all[name] = {'peak_rss_growth_mb': (peak - base) / (1024 * 1024)};
    f.writeAsStringSync(const JsonEncoder.withIndent('  ').convert(all));
  });
}
