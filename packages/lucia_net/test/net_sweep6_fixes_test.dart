// Regression tests for the sixth sweep of lucia_net fixes.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

/// Drains each request body and answers 200 with an empty body; keeps
/// nothing, so only Net itself could keep a request alive.
final class _DrainTransport implements Transport {
  Completer<void>? hold;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    await request.body?.drain<void>();
    final gate = hold;
    if (gate != null) {
      await Future.any([gate.future, request.abort]);
    }
    return TransportResponse(
      status: 200,
      headers: const {},
      body: const Stream.empty(),
      contentLength: 0,
    );
  }

  @override
  void close() {}
}

/// Allocates until [probe] is collected (or gives up after many rounds).
Future<void> _collect(WeakReference<Object> probe) async {
  for (var round = 0; round < 200 && probe.target != null; round++) {
    var junk = <Uint8List>[];
    for (var i = 0; i < 16; i++) {
      junk.add(Uint8List(1 << 20));
    }
    junk = [];
    expect(junk, isEmpty);
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  test('a long-lived CancelToken does not keep finished calls alive', () async {
    final net = Net(baseUrl: 'https://x.dev', transport: _DrainTransport());
    final token = CancelToken();
    final withToken = <WeakReference<Object>>[];
    // Each body lives only in its own helper call, so the test's frames
    // do not keep one alive.
    Future<void> sendWithToken() async {
      final body = Uint8List(1 << 20);
      withToken.add(WeakReference(body));
      await net.send(NetRequest('POST', '/up', bytes: body, cancel: token));
    }

    for (var i = 0; i < 10; i++) {
      await sendWithToken();
    }
    late WeakReference<Object> control;
    Future<void> sendControl() async {
      final body = Uint8List(1 << 20);
      control = WeakReference(body);
      await net.send(NetRequest('POST', '/up', bytes: body));
    }

    await sendControl();
    await _collect(control);
    expect(control.target, isNull, reason: 'GC did not run');
    expect(
      withToken.where((w) => w.target != null).length,
      0,
      reason: 'finished calls kept alive by the token',
    );
    expect(token.isCancelled, isFalse);
    net.close();
  });

  test('a shared token still cancels the running call after finished ones',
      () async {
    final transport = _DrainTransport();
    final net = Net(baseUrl: 'https://x.dev', transport: transport);
    final token = CancelToken();
    for (var i = 0; i < 3; i++) {
      await net.send(NetRequest('GET', '/a', cancel: token));
    }
    transport.hold = Completer<void>();
    final running = net.send(NetRequest('GET', '/b', cancel: token));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    token.cancel();
    await expectLater(running, throwsA(isA<NetCancelled>()));
    net.close();
  });

  test('a shared token cancels a call waiting for a retry', () async {
    final fake = FakeTransport()
      ..on('GET', '/r', (_) => FakeResponse.json(null, status: 503));
    final net = Net(
      baseUrl: 'https://x.dev',
      transport: fake,
      retry: const RetryPolicy(times: 3, delay: Duration(seconds: 20)),
    );
    final token = CancelToken();
    final call = net.send(NetRequest('GET', '/r', cancel: token));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final clock = Stopwatch()..start();
    token.cancel();
    await expectLater(call, throwsA(isA<NetCancelled>()));
    expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
    net.close();
  });

  test('an upper-case CHARSET parameter is used to decode the body', () async {
    final fake = FakeTransport()
      ..on(
        'GET',
        '/t',
        (_) => FakeResponse.bytes(
          [0x63, 0x61, 0x66, 0xE9],
          headers: {'content-type': 'text/plain; CHARSET=ISO-8859-1'},
        ),
      )
      ..on(
        'GET',
        '/j',
        (_) => FakeResponse.bytes(
          [0x7B, 0x22, 0x6E, 0x22, 0x3A, 0x22, 0x63, 0x61, 0x66, 0xE9, 0x22, 0x7D],
          headers: {'content-type': 'application/json; CHARSET=ISO-8859-1'},
        ),
      );
    final net = Net(baseUrl: 'https://x.dev', transport: fake);
    final r = await net.send(NetRequest('GET', '/t'));
    expect(r.text, 'café');
    final j = await net.send(NetRequest('GET', '/j'));
    expect(j.json, {'n': 'café'});
    final typed = await net.get<String>(
      '/j',
      as: (json) => json['n'] as String,
    );
    expect(typed, 'café');
    net.close();
  });
}
