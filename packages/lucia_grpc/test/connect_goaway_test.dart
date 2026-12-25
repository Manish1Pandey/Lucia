// Regression: a connection that the server closes (SETTINGS then GOAWAY in
// one write) before the channel takes it must not leave the call hanging.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';

final _m = Method<List<int>, List<int>>('/a/B', (r) => r, (b) => b);

void main() {
  test(
    'SETTINGS + GOAWAY at once: the call ends quickly and reconnects later',
    () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final sockets = <Socket>[];
      server.listen((s) {
        sockets.add(s);
        s.listen((_) {}, onError: (Object _) {});
        s.add(
          Uint8List.fromList([
            // SETTINGS, empty.
            0, 0, 0, 4, 0, 0, 0, 0, 0,
            // GOAWAY, last stream 0, NO_ERROR.
            0, 0, 8, 7, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
          ]),
        );
      });
      final channel = Http2Channel(
        '127.0.0.1',
        port: server.port,
        security: const ChannelSecurity.insecure(),
        connection: const ConnectionOptions(
          backoffBase: Duration(milliseconds: 50),
          backoffMax: Duration(milliseconds: 100),
        ),
      );
      final clock = Stopwatch()..start();
      Object? error;
      try {
        await channel.unary(
          _m,
          const [1],
          options: const CallOptions(timeout: Duration(seconds: 5)),
        );
      } on Object catch (e) {
        error = e;
      }
      // Before the fix: DEADLINE_EXCEEDED after 5 s, state ready.
      expect(error, isA<GrpcError>());
      expect((error! as GrpcError).code, StatusCode.unavailable);
      expect(clock.elapsedMilliseconds, lessThan(3000));
      expect(channel.state.peek, isNot(ChannelState.ready));

      // A later call starts a new connect instead of hanging.
      final before = sockets.length;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      await expectLater(
        channel.unary(
          _m,
          const [1],
          options: const CallOptions(timeout: Duration(seconds: 5)),
        ),
        throwsA(isA<GrpcError>()),
      );
      expect(sockets.length, greaterThan(before));

      await channel.terminate();
      for (final s in sockets) {
        s.destroy();
      }
      await server.close();
    },
    timeout: const Timeout(Duration(seconds: 30)),
  );
}
