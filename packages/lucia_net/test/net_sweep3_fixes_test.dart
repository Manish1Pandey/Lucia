// Regression tests for the third sweep of lucia_net fixes.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

final class _SlowInterceptor extends Interceptor {
  _SlowInterceptor(this.gate);
  final Completer<void> gate;

  @override
  Future<NetRequest> onRequest(NetRequest request) async {
    await gate.future;
    return request;
  }
}

void main() {
  testWidgets('stream: an unencodable body leaves no timer behind', (t) async {
    final fake = FakeTransport()..on('*', '/**', (_) => FakeResponse.json({}));
    final net = Net(baseUrl: 'https://x.test', transport: fake);
    Object? error;
    unawaited(
      net
          .stream(NetRequest('POST', '/x', json: Object()))
          .then((_) {}, onError: (Object e) => error = e),
    );
    await t.pump(const Duration(milliseconds: 10));
    expect(error, isA<JsonUnsupportedObjectError>());
    // The widget test fails here with 'A Timer is still pending' if the
    // call's timeout timer was left behind.
  });

  test('close() during a retry wait ends the call with NetCancelled', () async {
    final fake = FakeTransport()
      ..on('GET', '/x', (_) => FakeResponse.offline());
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      retry: const RetryPolicy(times: 2, delay: Duration(seconds: 5)),
      deadline: const Duration(seconds: 60),
    );
    final clock = Stopwatch()..start();
    final future = net.send(NetRequest('GET', '/x'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    net.close();
    final before = fake.requests.length;
    await expectLater(future, throwsA(isA<NetCancelled>()));
    expect(fake.requests.length, before);
    // Woken by close, not by the end of the 5 s wait.
    expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
  });

  test('close() during an async onRequest sends nothing', () async {
    final gate = Completer<void>();
    final fake = FakeTransport()..on('GET', '/x', (_) => FakeResponse.json({}));
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      interceptors: [_SlowInterceptor(gate)],
    );
    final future = net.send(NetRequest('GET', '/x'));
    await Future<void>.delayed(Duration.zero);
    net.close();
    gate.complete();
    await expectLater(future, throwsA(isA<NetCancelled>()));
    expect(fake.requests, isEmpty);
  });

  test('close fails a shareInFlight follower too, and sends nothing more',
      () async {
    final fake = FakeTransport()
      ..on(
        'GET',
        '/a',
        (_) => FakeResponse.json(
          {'ok': 1},
          delay: const Duration(milliseconds: 50),
        ),
      );
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      shareInFlight: true,
    );
    final leader = net.send(NetRequest('GET', '/a'));
    final follower = net.send(NetRequest('GET', '/a'));
    final leaderDone = expectLater(leader, throwsA(isA<NetCancelled>()));
    final followerDone = expectLater(follower, throwsA(isA<NetCancelled>()));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    net.close();
    await leaderDone;
    await followerDone;
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(fake.requests, hasLength(1));
  });
}
