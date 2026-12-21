// Same behaviour, every client. Run: flutter test test/behaviour_test.dart
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net_comparison/harness/clients.dart';
import 'package:lucia_net_comparison/harness/contract.dart';
import 'package:lucia_net_comparison/harness/server.dart';

void main() {
  late TestServer server;
  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = await TestServer.start();
  });
  tearDownAll(() => server.close());

  for (final MapEntry(key: name, value: make) in allClients.entries) {
    group(name, () {
      late ApiClient client;
      late TokenStore tokens;
      late List<String> log;
      setUp(() {
        server.reset();
        log = [];
        tokens = TokenStore(server.baseUrl, token: 't0');
        client = make(ClientConfig(baseUrl: server.baseUrl, tokens: tokens, log: log.add));
      });
      tearDown(() => client.close());

      test('typed GET + logging hook', () async {
        final item = await client.getItem(1);
        expect((item.id, item.name), (1, 'item 1'));
        expect(log, contains('-> GET /items/1'));
        expect(log, contains('<- 200 /items/1'));
      });

      test('typed POST JSON', () async {
        final item = await client.createItem('abc');
        expect((item.id, item.name), (101, 'abc'));
      });

      test('retry with backoff: 500, 500, 200', () async {
        final item = await client.flaky('k');
        expect(item.name, 'flaky k');
        expect(server.flakyHits['k'], 3);
      });

      test('retry gives up: 3 tries then ApiHttpError(500)', () async {
        await expectLater(client.always500(),
            throwsA(isA<ApiHttpError>().having((e) => e.status, 'status', 500)));
        expect(server.always500Hits, 3);
      });

      test('4xx is not retried, maps to ApiHttpError(404)', () async {
        await expectLater(client.getItem(999),
            throwsA(isA<ApiHttpError>().having((e) => e.status, 'status', 404)));
        expect(server.hits['/items/999'], 1);
      });

      test('wrong JSON shape maps to ApiDecode', () async {
        await expectLater(client.badJson(), throwsA(isA<ApiDecode>()));
      });

      test('timeout maps to ApiTimeout and closes the socket', () async {
        final clock = Stopwatch()..start();
        await expectLater(
            client.slow('t', timeout: const Duration(milliseconds: 300)),
            throwsA(isA<ApiTimeout>()));
        expect(clock.elapsedMilliseconds, lessThan(1500));
        expect(await server.slowOutcome('t'), 'closed');
      });

      test('cancel maps to ApiCancelled and the server sees the socket close', () async {
        final cancel = Cancel();
        final clock = Stopwatch()..start();
        final call = client.slow('c', cancel: cancel);
        await Future<void>.delayed(const Duration(milliseconds: 100));
        cancel.cancel();
        await expectLater(call, throwsA(isA<ApiCancelled>()));
        expect(clock.elapsedMilliseconds, lessThan(600));
        expect(await server.slowOutcome('c'), 'closed');
      });

      test('401: 10 parallel calls share one token refresh', () async {
        tokens.token = 'stale';
        final items = await Future.wait([for (var i = 0; i < 10; i++) client.secure()]);
        expect(items.every((i) => i.name == 'secret'), isTrue);
        expect(server.refreshCalls, 1);
      });

      test('unreachable server maps to ApiNetwork', () async {
        final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = s.port;
        await s.close();
        final dead = make(ClientConfig(
            baseUrl: 'http://127.0.0.1:$port', tokens: tokens, log: (_) {}, retries: 0));
        addTearDown(dead.close);
        await expectLater(dead.getItem(1), throwsA(isA<ApiNetwork>()));
      });

      test('5 MB download', () async {
        expect(await client.download(), TestServer.largeSize);
      });
    });
  }
}
