// Checks of lucia_net's own built-in behaviour (no wrapper code).
// Each test documents a measured fact used in RESULTS.md.

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net_comparison/harness/contract.dart';
import 'package:lucia_net_comparison/harness/server.dart';

void main() {
  late TestServer server;
  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = await TestServer.start();
  });
  setUp(() => server.reset());
  tearDownAll(() => server.close());

  test('F1: built-in retry does not retry HTTP 500 (only 429/502/503/504)', () async {
    final net = Net(baseUrl: server.baseUrl);
    addTearDown(net.close);
    await expectLater(net.get('/flaky', query: {'key': 'a'}, as: Item.fromJson),
        throwsA(isA<NetHttpError>().having((e) => e.status, 'status', 500)));
    expect(server.flakyHits['a'], 1);
    // 503 is retried: 1 + 2 retries.
    await expectLater(net.get('/always503'), throwsA(isA<NetHttpError>()));
    expect(server.hits['/always503'], 3);
  });

  test('F2 fixed: cancel during the built-in retry wait is noticed at once', () async {
    final net = Net(
      baseUrl: server.baseUrl,
      retry: const RetryPolicy(times: 2, delay: Duration(seconds: 2)),
    );
    addTearDown(net.close);
    final cancel = CancelToken();
    final clock = Stopwatch()..start();
    final call = net.get<Object?>('/always503', cancel: cancel);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    cancel.cancel();
    await expectLater(call, throwsA(isA<NetCancelled>()));
    // ignore: avoid_print
    print('F2 cancel noticed after ${clock.elapsedMilliseconds} ms');
    expect(clock.elapsedMilliseconds, lessThan(1000));
  });

  test('F3 fixed: a stale 401 after the refresh ended does not refresh again', () async {
    final tokens = TokenStore(server.baseUrl);
    final net = Net(
      baseUrl: server.baseUrl,
      interceptors: [AuthInterceptor(token: () => tokens.token, refresh: tokens.refresh)],
    );
    addTearDown(net.close);
    await Future.wait([
      net.get('/secure', as: Item.fromJson),
      net.get('/secure', query: {'delay': 300}, as: Item.fromJson),
    ]);
    // ignore: avoid_print
    print('F3 refreshes: ${server.refreshCalls}');
    expect(server.refreshCalls, 1);
  });

  test('F4 fixed: interceptors see the failure of the request re-sent after onError', () async {
    final seen = <String>[];
    final net = Net(
      baseUrl: server.baseUrl,
      interceptors: [
        _Spy(seen),
        // A refresh that "succeeds" but does not fix the token.
        AuthInterceptor(token: () => 'bad', refresh: () async => true),
      ],
    );
    addTearDown(net.close);
    await expectLater(net.get('/secure'), throwsA(isA<NetHttpError>()));
    expect(server.secureHits, 2);
    expect(seen, ['req', 'err', 'req', 'err']); // the re-sent 401 reaches onError
  });

  test('F5 fixed: stream() runs the auth refresh and the retried call succeeds', () async {
    final tokens = TokenStore(server.baseUrl);
    final net = Net(
      baseUrl: server.baseUrl,
      interceptors: [AuthInterceptor(token: () => tokens.token, refresh: tokens.refresh)],
    );
    addTearDown(net.close);
    final stream = await net.stream(NetRequest('GET', '/secure'));
    expect(stream, isA<NetStream>());
    expect(server.refreshCalls, 1);
  });
}

class _Spy extends Interceptor {
  _Spy(this.seen);
  final List<String> seen;
  @override
  NetRequest onRequest(NetRequest r) {
    seen.add('req');
    return r;
  }

  @override
  NetRequest? onError(NetError e, NetRequest r) {
    seen.add('err');
    return null;
  }
}
