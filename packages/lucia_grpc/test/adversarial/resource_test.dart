// Resource tests: many calls on one connection leave nothing behind (no
// stream-table entries, no pending timers, flat memory), and mass
// cancellation cleans up the same way.
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';
import 'package:lucia_grpc/src/io/connection.dart';

import 'support/echo_server.dart';

final raw = Method<List<int>, List<int>>('/adv.Svc/Echo', (r) => r, (b) => b);

Http2Channel channelTo(EchoServer s) => Http2Channel(
  '127.0.0.1',
  port: s.port,
  security: const ChannelSecurity.insecure(),
  connection: const ConnectionOptions(connectTimeout: Duration(seconds: 2)),
  options: const CallOptions(timeout: Duration(seconds: 30)),
);

/// Collects pieces and the end of one raw H2 stream.
final class _Sink implements H2StreamHandler {
  final done = Completer<void>();
  int bytes = 0;
  @override
  void onStreamData(Uint8List piece) => bytes += piece.length;
  @override
  void onStreamEnd() => done.isCompleted ? null : done.complete();
  @override
  void onStreamHeaders(Map<String, String> headers, bool endStream) {
    if (endStream && !done.isCompleted) done.complete();
  }

  @override
  void onStreamReset(
    int errorCode,
    String reason, {
    required bool unprocessed,
  }) {
    if (!done.isCompleted)
      done.completeError(StateError('reset $errorCode $reason'));
  }
}

void main() {
  test('10 000 sequential calls: one connection, nothing left behind', () async {
    final server = await EchoServer.start();
    final timers = TimerTracker();
    final channel = timers.run(() => channelTo(server));
    final startRss = ProcessInfo.currentRss;
    var midRss = 0;
    await timers.run(() async {
      for (var i = 0; i < 10000; i++) {
        final r = await channel.unary<List<int>, List<int>>(raw, [
          i & 0xff,
          i >> 8,
        ]);
        expect(r, [i & 0xff, i >> 8]);
        if (i == 2000) midRss = ProcessInfo.currentRss;
      }
    });
    final endRss = ProcessInfo.currentRss;
    expect(server.server.connections, 1);
    expect(server.requests, 10000);
    expect(server.open, isEmpty);
    // Deadline timers are cancelled: at most the connection's idle timer
    // (and a keepalive, off here) remains while the channel is open.
    expect(
      timers.pending,
      lessThanOrEqualTo(1),
      reason: 'pending timers after 10k calls',
    );
    await channel.shutdown();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(timers.pending, 0, reason: 'pending timers after shutdown');
    // Memory after warm-up stays flat (8 000 more calls).
    expect(
      (endRss - midRss) >> 20,
      lessThan(32),
      reason:
          'RSS start ${startRss >> 20} MiB, at 2k ${midRss >> 20}, end ${endRss >> 20}',
    );
    await server.close();
  }, timeout: const Timeout(Duration(minutes: 3)));

  test(
    '1 000 concurrent streams on one connection, then the table is empty',
    () async {
      final server = await EchoServer.start(maxConcurrentStreams: 1000)
        ..holdUntil = 1000;
      final timers = TimerTracker();
      final channel = timers.run(() => channelTo(server));
      final results = await timers.run(
        () => Future.wait([
          for (var i = 0; i < 1000; i++)
            channel.unary<List<int>, List<int>>(raw, [i & 0xff, i >> 8]),
        ]),
      );
      for (var i = 0; i < 1000; i++) {
        expect(results[i], [i & 0xff, i >> 8]);
      }
      expect(server.server.connections, 1);
      expect(server.open, isEmpty);
      // Again, proving no stream slot leaked: with MAX_CONCURRENT_STREAMS 1000
      // and the server holding answers until 1000 wait, a single leaked slot
      // makes this round hang.
      final again = await timers.run(
        () => Future.wait([
          for (var i = 0; i < 1000; i++)
            channel.unary<List<int>, List<int>>(raw, [1]),
        ]),
      );
      expect(again, hasLength(1000));
      expect(timers.pending, lessThanOrEqualTo(1));
      await channel.shutdown();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(timers.pending, 0);
      await server.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    '1 000 concurrent raw streams: H2Connection.activeStreams returns to 0',
    () async {
      final server = await EchoServer.start()
        ..holdUntil = 1000;
      final conn = await H2Connection.connect(
        '127.0.0.1',
        server.port,
        secure: false,
      );
      final sinks = <_Sink>[];
      for (var i = 0; i < 1000; i++) {
        final sink = _Sink();
        sinks.add(sink);
        final s = conn.open(sink, [
          (':method', 'POST'),
          (':scheme', 'http'),
          (':path', '/adv.Svc/Echo'),
          (':authority', '127.0.0.1'),
          ('content-type', 'application/grpc'),
          ('te', 'trailers'),
        ]);
        unawaited(
          s.send(
            Uint8List.fromList([0, 0, 0, 0, 1]),
            Uint8List.fromList([i & 0xff]),
          ),
        );
        s.end();
      }
      expect(conn.activeStreams, 1000);
      await Future.wait([for (final s in sinks) s.done.future]);
      expect(conn.activeStreams, 0);
      conn.close();
      await server.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'cancelling 10 000 calls in flight: all cancelled, slots and timers freed',
    () async {
      final server = await EchoServer.start(maxConcurrentStreams: 1000)
        ..silent = true;
      final timers = TimerTracker();
      final channel = timers.run(() => channelTo(server));
      final token = CancelToken();
      final calls = timers.run(
        () => [
          for (var i = 0; i < 10000; i++)
            channel
                .unary<List<int>, List<int>>(raw, [
                  1,
                ], options: CallOptions(cancel: token))
                .then<Object?>((r) => r, onError: (Object e) => e),
        ],
      );
      // Let the first 1 000 go out (the rest wait for a stream slot).
      final sw = Stopwatch()..start();
      while (server.requests < 1000 &&
          sw.elapsed < const Duration(seconds: 10)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(server.requests, 1000);
      token.cancel();
      final outcomes = await Future.wait(
        calls,
      ).timeout(const Duration(seconds: 10));
      expect(
        outcomes
            .where((o) => o is GrpcError && o.code == StatusCode.cancelled)
            .length,
        10000,
        reason:
            'first non-cancelled: ${outcomes.firstWhere((o) => !(o is GrpcError && o.code == StatusCode.cancelled), orElse: () => null)}',
      );
      // Every stream that went out was reset with CANCEL (0x8).
      final sw2 = Stopwatch()..start();
      while (server.resets.length < 1000 &&
          sw2.elapsed < const Duration(seconds: 5)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(server.resets.length, 1000);
      expect(server.resets.values.toSet(), {8});
      expect(server.open, isEmpty);
      // Waiting calls never reached the wire.
      expect(server.requests, 1000);
      // No slot leaked: 1 000 new concurrent calls all get a stream.
      server
        ..silent = false
        ..holdUntil = 1000;
      final again = await timers
          .run(
            () => Future.wait([
              for (var i = 0; i < 1000; i++)
                channel.unary<List<int>, List<int>>(raw, [2]),
            ]),
          )
          .timeout(const Duration(seconds: 20));
      expect(again, hasLength(1000));
      expect(server.server.connections, 1);
      expect(timers.pending, lessThanOrEqualTo(1));
      await channel.shutdown();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(timers.pending, 0);
      await server.close();
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
