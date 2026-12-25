// Regression: GrpcChannel.shutdown() lets a call that started before it but
// is still awaiting an async interceptor (the README's auth pattern) finish,
// while new calls and retries after shutdown are still refused.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';
import 'package:lucia_net/lucia_net.dart';

import 'support/h2_server.dart';

Method<String, String> _text(String name, {bool idempotent = false}) => Method(
  '/test.Echo/$name',
  utf8.encode,
  utf8.decode,
  idempotent: idempotent,
);

Matcher _code(int c) =>
    throwsA(isA<GrpcError>().having((e) => e.code, 'code', c));

GrpcInterceptor _slowAuth() => GrpcInterceptor.metadata((path) async {
  await Future<void>.delayed(const Duration(milliseconds: 10));
  return {'authorization': 'Bearer t'};
});

final class _Ok implements Transport {
  int sent = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    sent++;
    final t = ascii.encode('grpc-status:0\r\n');
    final m = utf8.encode('hi');
    return TransportResponse(
      status: 200,
      headers: {'content-type': 'application/grpc-web+proto'},
      body: Stream.fromIterable([
        [0, 0, 0, 0, m.length, ...m],
        [0x80, 0, 0, 0, t.length, ...t],
      ]),
    );
  }

  @override
  void close() {}
}

void main() {
  final handlers = <String, Handler>{
    '/test.Echo/Hi': (call) async {
      await call.messages.first;
      expect(call.headers['authorization'], 'Bearer t');
      await call.sendText('hi');
      call.finish(0);
    },
    '/test.Echo/Down': (call) async {
      await call.messages.first;
      call.trailersOnly(StatusCode.unavailable, message: 'try again');
    },
  };

  Future<Http2Channel> open() async {
    final server = await TestServer.start(handlers);
    addTearDown(server.stop);
    final channel = Http2Channel(
      '127.0.0.1',
      port: server.port,
      security: const ChannelSecurity.insecure(),
      interceptors: [_slowAuth()],
    );
    addTearDown(channel.terminate);
    return channel;
  }

  test(
    'HTTP/2: a call in an async interceptor at shutdown() finishes',
    () async {
      final channel = await open();
      expect(await channel.unary(_text('Hi'), 'x'), 'hi');
      final f = channel.unary(_text('Hi'), 'x');
      final done = channel.shutdown();
      expect(await f, 'hi');
      await done.timeout(const Duration(seconds: 5));
      await expectLater(
        channel.unary(_text('Hi'), 'x'),
        _code(StatusCode.unavailable),
      );
    },
  );

  test('HTTP/2: same before the first connection', () async {
    final channel = await open();
    final f = channel.unary(_text('Hi'), 'x');
    final done = channel.shutdown();
    expect(await f, 'hi');
    await done.timeout(const Duration(seconds: 5));
  });

  test('HTTP/2: a retry after shutdown() is still refused', () async {
    final channel = await open();
    expect(await channel.unary(_text('Hi'), 'x'), 'hi');
    final f = channel.unary(
      _text('Down', idempotent: true),
      'x',
      options: const CallOptions(
        retry: RetryPolicy(delay: Duration(milliseconds: 50)),
      ),
    );
    final done = channel.shutdown();
    await expectLater(f, _code(StatusCode.unavailable));
    await done.timeout(const Duration(seconds: 5));
  });

  test('HTTP/2: terminate() still ends a call in its interceptor', () async {
    final channel = await open();
    expect(await channel.unary(_text('Hi'), 'x'), 'hi');
    final f = channel.unary(_text('Hi'), 'x');
    final done = channel.shutdown();
    unawaited(channel.terminate());
    await expectLater(f, _code(StatusCode.cancelled));
    await done.timeout(const Duration(seconds: 5));
  });

  group('terminate() with calls the transport does not know yet', () {
    Future<(Http2Channel, Completer<void>)> gated() async {
      final server = await TestServer.start(handlers);
      addTearDown(server.stop);
      final gate = Completer<void>();
      var first = true;
      final channel = Http2Channel(
        '127.0.0.1',
        port: server.port,
        security: const ChannelSecurity.insecure(),
        interceptors: [
          GrpcInterceptor.metadata((path) async {
            if (first) {
              first = false;
            } else {
              await gate.future;
            }
            return {'authorization': 'Bearer t'};
          }),
        ],
      );
      addTearDown(() {
        if (!gate.isCompleted) gate.complete();
        return channel.terminate();
      });
      expect(await channel.unary(_text('Hi'), 'x'), 'hi');
      return (channel, gate);
    }

    test('shutdown() then terminate() completes while the interceptor '
        'still waits', () async {
      final (channel, _) = await gated();
      final f = channel.unary(_text('Hi'), 'x');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final done = channel.shutdown();
      await channel.terminate();
      await done.timeout(const Duration(milliseconds: 500));
      await expectLater(
        f.timeout(const Duration(milliseconds: 500)),
        _code(StatusCode.cancelled),
      );
    });

    test('terminate() cancels a call in its interceptor at once', () async {
      final (channel, _) = await gated();
      final f = channel.unary(_text('Hi'), 'x');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      unawaited(channel.terminate());
      await expectLater(
        f.timeout(const Duration(milliseconds: 500)),
        _code(StatusCode.cancelled),
      );
    });

    test('terminate() cancels a call waiting between retries', () async {
      final channel = await open();
      expect(await channel.unary(_text('Hi'), 'x'), 'hi');
      final sw = Stopwatch()..start();
      final f = channel.unary(
        _text('Down', idempotent: true),
        'x',
        options: const CallOptions(
          retry: RetryPolicy(delay: Duration(milliseconds: 500)),
        ),
      );
      // The first attempt fails with unavailable within ~100 ms; the retry
      // then waits 400-600 ms.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      unawaited(channel.terminate());
      await expectLater(f, _code(StatusCode.cancelled));
      expect(sw.elapsedMilliseconds, lessThan(350));
    });
  });

  test(
    'gRPC-Web: a call in an async interceptor at shutdown() finishes',
    () async {
      final http = _Ok();
      final channel = GrpcChannel(
        GrpcWebTransport(Uri.parse('http://x'), http: http),
        interceptors: [_slowAuth()],
      );
      final f = channel.unary(_text('Hi'), 'x');
      final done = channel.shutdown();
      expect(await f, 'hi');
      await done.timeout(const Duration(seconds: 5));
      expect(http.sent, 1);
      await expectLater(
        channel.unary(_text('Hi'), 'x'),
        _code(StatusCode.unavailable),
      );
    },
  );

  test('a call ended in an interceptor that never completes does not hold '
      'shutdown()', () async {
    final http = _Ok();
    final channel = GrpcChannel(
      GrpcWebTransport(Uri.parse('http://x'), http: http),
      interceptors: [
        GrpcInterceptor.metadata(
          (path) => Completer<Map<String, String>>().future,
        ),
      ],
    );
    final timed = channel.unary(
      _text('Hi'),
      'x',
      options: const CallOptions(timeout: Duration(milliseconds: 30)),
    );
    final call = channel.callSingle(_text('Hi'), 'x');
    final done = channel.shutdown();
    await expectLater(timed, _code(StatusCode.deadlineExceeded));
    call.cancel();
    await expectLater(call.responses.toList(), _code(StatusCode.cancelled));
    await done.timeout(const Duration(seconds: 5));
    expect(http.sent, 0);
  });
}
