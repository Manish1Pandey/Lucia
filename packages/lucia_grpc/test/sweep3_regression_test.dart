// Regressions: gRPC-Web pause before the response, terminate() cancelling
// open HTTP/2 calls, and a call on a shut-down gRPC-Web transport.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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

Uint8List _frame(List<int> p) =>
    Uint8List.fromList([0, 0, 0, 0, p.length, ...p]);

/// Answers after a short delay with a body of [frames] messages, counting
/// how many chunks the transport pulled.
final class _Many implements Transport {
  _Many(this.frames);
  final int frames;
  int pulled = 0;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    await Future<void>.delayed(const Duration(milliseconds: 20));
    Stream<List<int>> body() async* {
      for (var i = 0; i < frames; i++) {
        pulled++;
        yield _frame(utf8.encode('m$i'));
      }
      final t = ascii.encode('grpc-status:0\r\n');
      yield Uint8List.fromList([0x80, 0, 0, 0, t.length, ...t]);
    }

    return TransportResponse(
      status: 200,
      headers: {'content-type': 'application/grpc-web+proto'},
      body: body(),
    );
  }

  @override
  void close() {}
}

final class _Ok implements Transport {
  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      TransportResponse(
        status: 200,
        headers: {
          'content-type': 'application/grpc-web+proto',
          'grpc-status': '0',
        },
        body: const Stream.empty(),
      );

  @override
  void close() {}
}

void main() {
  test(
    'gRPC-Web: a pause before the response arrives holds the body back',
    () async {
      final http = _Many(1000);
      final channel = GrpcChannel(
        GrpcWebTransport(Uri.parse('http://x'), http: http),
      );
      final call = channel.callSingle(_text('B'), 'x');
      var got = 0;
      final sub = call.responses.listen((_) => got++, onError: (_) {});
      sub.pause();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(got, 0);
      expect(http.pulled, lessThan(10));
      sub.resume();
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(got, 1000);
      await sub.cancel();
      await channel.terminate();
    },
  );

  test(
    'gRPC-Web: a call on a transport shut down directly is unavailable',
    () async {
      final transport = GrpcWebTransport(Uri.parse('http://x'), http: _Ok());
      final channel = GrpcChannel(transport);
      await transport.shutdown();
      await expectLater(
        channel.unary(_text('B'), 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
    },
  );

  group('Http2Channel.terminate() cancels open calls', () {
    final handlers = <String, Handler>{
      '/test.Echo/Sleep': (call) async {
        final ms = int.tryParse(utf8.decode(await call.messages.first)) ?? 2000;
        await Future.any([
          Future<void>.delayed(Duration(milliseconds: ms)),
          call.cancelled,
        ]);
        if (call.isCancelled) return;
        await call.sendText('slept');
        call.finish(0);
      },
    };
    for (final idempotent in [false, true]) {
      test('idempotent: $idempotent', () async {
        final server = await TestServer.start(handlers);
        addTearDown(server.stop);
        final channel = Http2Channel(
          '127.0.0.1',
          port: server.port,
          security: const ChannelSecurity.insecure(),
        );
        await channel.unary(_text('Sleep'), '1');
        final sw = Stopwatch()..start();
        final f = channel.unary(_text('Sleep', idempotent: idempotent), '3000');
        await Future<void>.delayed(const Duration(milliseconds: 50));
        unawaited(channel.terminate());
        await expectLater(
          f,
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.cancelled,
            ),
          ),
        );
        // Ended now, not after a retry backoff.
        expect(sw.elapsedMilliseconds, lessThan(180));
      });
    }
  });
}
