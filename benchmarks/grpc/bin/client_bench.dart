// One client, one scenario, one process. Prints one JSON line.
//
//   client_bench <client> <scenario> <port>
//
// client:   lucia | grpc
// scenario: unary_seq | unary_par64 | stream | pingpong | large | cancel |
//           deadline | mem
//
// Each client is used the way its docs show:
// - lucia: Http2Channel (h2c) and a hand-written client class with one
//   `Method.proto` per RPC (lucia_grpc has no stub generator; FR-GRPC-02).
// - grpc: ClientChannel (insecure) and the protoc-generated BenchClient.
// Both use one channel (one HTTP/2 connection) for the whole process.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:grpc/grpc.dart' as g;
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/io.dart' as l;
import 'package:lucia_grpc_comparison/src/generated/bench.pbgrpc.dart';

/// Lucia's client for the Bench service, as its README shows.
final class LuciaBench {
  LuciaBench(this.channel);
  final l.GrpcChannel channel;

  static final _unary = l.Method<Payload, Payload>.proto(
    '/bench.Bench/Unary',
    Payload.fromBuffer,
  );
  static final _serverStream = l.Method<StreamRequest, Payload>.proto(
    '/bench.Bench/ServerStream',
    Payload.fromBuffer,
  );
  static final _pingPong = l.Method<Payload, Payload>.proto(
    '/bench.Bench/PingPong',
    Payload.fromBuffer,
  );
  static final _sleep = l.Method<SleepRequest, Payload>.proto(
    '/bench.Bench/Sleep',
    Payload.fromBuffer,
  );
  static final _hold = l.Method<SleepRequest, Payload>.proto(
    '/bench.Bench/Hold',
    Payload.fromBuffer,
  );
  static final _lastCancel = l.Method<Payload, Stamp>.proto(
    '/bench.Bench/LastCancel',
    Stamp.fromBuffer,
  );

  Future<Payload> unary(Payload r, {l.CallOptions? options}) =>
      channel.unary(_unary, r, options: options);
  Stream<Payload> serverStream(StreamRequest r) =>
      channel.serverStream(_serverStream, r);
  Stream<Payload> pingPong(Stream<Payload> r) => channel.bidi(_pingPong, r);
  Future<Payload> sleep(SleepRequest r, {l.CallOptions? options}) =>
      channel.unary(_sleep, r, options: options);
  l.GrpcCall<Payload> hold(SleepRequest r) => channel.callSingle(_hold, r);
  Future<Stamp> lastCancel() => channel.unary(_lastCancel, Payload());
}

/// The operations a scenario needs, for either client.
abstract class Client {
  Future<Payload> unary(Payload p);
  Stream<Payload> serverStream(StreamRequest r);
  Stream<Payload> pingPong(Stream<Payload> r);
  Future<Payload> sleepWithTimeout(int ms, Duration timeout);

  /// Starts a Hold call; completes once the server has it (20 ms), with a
  /// cancel function and the call's failure future.
  Future<(void Function(), Future<void>)> hold();
  Future<int> lastCancel();
  Future<void> close();
}

final class LuciaClient implements Client {
  LuciaClient(int port)
    : channel = l.Http2Channel(
        '127.0.0.1',
        port: port,
        security: const l.ChannelSecurity.insecure(),
        // The 10 MB row: lucia_grpc keeps gRPC's 4 MiB receive default;
        // package:grpc has no limit.
        options: const l.CallOptions(maxReceiveMessageBytes: 64 << 20),
      ) {
    api = LuciaBench(channel);
  }
  final l.Http2Channel channel;
  late final LuciaBench api;

  @override
  Future<Payload> unary(Payload p) => api.unary(p);
  @override
  Stream<Payload> serverStream(StreamRequest r) => api.serverStream(r);
  @override
  Stream<Payload> pingPong(Stream<Payload> r) => api.pingPong(r);
  @override
  Future<Payload> sleepWithTimeout(int ms, Duration timeout) => api.sleep(
    SleepRequest()..ms = ms,
    options: l.CallOptions(timeout: timeout),
  );
  @override
  Future<(void Function(), Future<void>)> hold() async {
    final call = api.hold(SleepRequest());
    final done = call.responses.drain<void>();
    await _settle();
    return (call.cancel, done);
  }

  @override
  Future<int> lastCancel() async => (await api.lastCancel()).micros.toInt();
  @override
  Future<void> close() => channel.terminate();
}

final class GrpcClient implements Client {
  GrpcClient(int port)
    : channel = g.ClientChannel(
        '127.0.0.1',
        port: port,
        options: const g.ChannelOptions(
          credentials: g.ChannelCredentials.insecure(),
        ),
      ) {
    api = BenchClient(channel);
  }
  final g.ClientChannel channel;
  late final BenchClient api;

  @override
  Future<Payload> unary(Payload p) => api.unary(p);
  @override
  Stream<Payload> serverStream(StreamRequest r) => api.serverStream(r);
  @override
  Stream<Payload> pingPong(Stream<Payload> r) => api.pingPong(r);
  @override
  Future<Payload> sleepWithTimeout(int ms, Duration timeout) => api.sleep(
    SleepRequest()..ms = ms,
    options: g.CallOptions(timeout: timeout),
  );
  @override
  Future<(void Function(), Future<void>)> hold() async {
    final call = api.hold(SleepRequest());
    final done = call.drain<void>();
    await _settle();
    return (() => unawaited(call.cancel()), done);
  }

  @override
  Future<int> lastCancel() async =>
      (await api.lastCancel(Payload())).micros.toInt();
  @override
  Future<void> close() => channel.terminate();
}

/// Time for a started call to reach the server and settle, the same for
/// both clients (lucia_grpc's `GrpcCall.headers` waits for the first
/// message, so headers cannot be the signal; spec Q11).
Future<void> _settle() =>
    Future<void>.delayed(const Duration(milliseconds: 20));

double _pct(List<int> sorted, double p) =>
    sorted[((sorted.length - 1) * p).round()].toDouble();

double _median(List<num> xs) {
  final s = [...xs]..sort();
  return s[s.length ~/ 2].toDouble();
}

Future<Map<String, Object>> run(Client c, String scenario) async {
  final small = Payload()..body = Uint8List(16);
  switch (scenario) {
    case 'unary_seq':
      for (var i = 0; i < 3000; i++) {
        await c.unary(small);
      }
      const n = 20000;
      final lat = List<int>.filled(n, 0);
      final sw = Stopwatch();
      final total = Stopwatch()..start();
      for (var i = 0; i < n; i++) {
        sw
          ..reset()
          ..start();
        await c.unary(small);
        lat[i] = sw.elapsedMicroseconds;
      }
      total.stop();
      lat.sort();
      return {
        'p50_us': _pct(lat, .5),
        'p99_us': _pct(lat, .99),
        'rps': n / total.elapsedMicroseconds * 1e6,
      };
    case 'unary_par64':
      Future<void> burst(int each) => Future.wait([
        for (var w = 0; w < 64; w++)
          () async {
            for (var i = 0; i < each; i++) {
              await c.unary(small);
            }
          }(),
      ]);
      await burst(50);
      const each = 1000;
      final total = Stopwatch()..start();
      await burst(each);
      total.stop();
      return {'rps': 64 * each / total.elapsedMicroseconds * 1e6};
    case 'stream':
      await c.serverStream(StreamRequest()..count = 500..size = 1024).drain<void>();
      const count = 10000;
      const size = 1024;
      final total = Stopwatch()..start();
      var got = 0;
      var bytes = 0;
      await for (final m in c.serverStream(
        StreamRequest()
          ..count = count
          ..size = size,
      )) {
        got++;
        bytes += m.body.length;
      }
      total.stop();
      if (got != count) throw StateError('got $got of $count');
      final s = total.elapsedMicroseconds / 1e6;
      return {'msgs_per_s': got / s, 'mb_per_s': bytes / s / 1e6};
    case 'pingpong':
      final out = StreamController<Payload>();
      final replies = StreamIterator(c.pingPong(out.stream));
      Future<int> once() async {
        final sw = Stopwatch()..start();
        out.add(small);
        if (!await replies.moveNext()) throw StateError('stream ended');
        return sw.elapsedMicroseconds;
      }

      for (var i = 0; i < 2000; i++) {
        await once();
      }
      const n = 10000;
      final lat = [for (var i = 0; i < n; i++) await once()]..sort();
      await out.close();
      await replies.cancel();
      return {'p50_us': _pct(lat, .5), 'p99_us': _pct(lat, .99)};
    case 'large':
      final big = Payload()..body = Uint8List(10 * 1000 * 1000);
      await c.unary(big);
      final times = <int>[];
      for (var i = 0; i < 10; i++) {
        final sw = Stopwatch()..start();
        final back = await c.unary(big);
        times.add(sw.elapsedMicroseconds);
        if (back.body.length != big.body.length) throw StateError('size');
      }
      return {'ms': _median(times) / 1000};
    case 'cancel':
      final fails = <int>[];
      final seen = <int>[];
      for (var i = 0; i < 60; i++) {
        final (cancel, done) = await c.hold();
        final failed = Completer<int>();
        final t0 = DateTime.now().microsecondsSinceEpoch;
        final sw = Stopwatch()..start();
        unawaited(
          done.then(
            (_) => failed.complete(sw.elapsedMicroseconds),
            onError: (Object _) => failed.complete(sw.elapsedMicroseconds),
          ),
        );
        cancel();
        final f = await failed.future;
        // Give the server time to stamp, then read the stamp.
        var stamp = 0;
        for (var k = 0; k < 100 && stamp < t0; k++) {
          await Future<void>.delayed(const Duration(milliseconds: 2));
          stamp = await c.lastCancel();
        }
        if (i < 10) continue; // warm-up
        fails.add(f);
        if (stamp >= t0) seen.add(stamp - t0);
      }
      if (seen.length < fails.length ~/ 2) throw StateError('server never saw cancels');
      return {
        'fail_us': _median(fails),
        'server_us': _median(seen),
      };
    case 'deadline':
      final lateBy = <int>[];
      const timeout = Duration(milliseconds: 100);
      for (var i = 0; i < 12; i++) {
        final sw = Stopwatch()..start();
        try {
          await c.sleepWithTimeout(1000, timeout);
          throw StateError('no deadline');
        } on StateError {
          rethrow;
        } on Object {
          lateBy.add(sw.elapsedMicroseconds - timeout.inMicroseconds);
        }
      }
      return {'late_us': _median(lateBy.sublist(2))};
    case 'mem_large' || 'mem_stream' || 'mem_par':
      final base = ProcessInfo.currentRss;
      if (scenario == 'mem_large') {
        final big = Payload()..body = Uint8List(10 * 1000 * 1000);
        for (var i = 0; i < 5; i++) {
          await c.unary(big);
        }
      } else if (scenario == 'mem_stream') {
        await c
            .serverStream(StreamRequest()..count = 10000..size = 1024)
            .drain<void>();
      } else {
        await Future.wait([for (var i = 0; i < 2000; i++) c.unary(small)]);
      }
      return {
        'base_mb': base / 1e6,
        'peak_rss_mb': ProcessInfo.maxRss / 1e6,
        'growth_mb': (ProcessInfo.maxRss - base) / 1e6,
      };
    case 'mem':
      final base = ProcessInfo.currentRss;
      final big = Payload()..body = Uint8List(10 * 1000 * 1000);
      for (var i = 0; i < 5; i++) {
        await c.unary(big);
      }
      await c.serverStream(StreamRequest()..count = 10000..size = 1024).drain<void>();
      await Future.wait([for (var i = 0; i < 2000; i++) c.unary(small)]);
      return {'peak_rss_mb': ProcessInfo.maxRss / 1e6, 'growth_mb': (ProcessInfo.maxRss - base) / 1e6};
  }
  throw ArgumentError('unknown scenario $scenario');
}

Future<void> main(List<String> args) async {
  Lucia.logger = Logger(level: LogLevel.off);
  final port = int.parse(args[2]);
  final Client c = switch (args[0]) {
    'lucia' => LuciaClient(port),
    'grpc' => GrpcClient(port),
    _ => throw ArgumentError(args[0]),
  };
  final result = await run(c, args[1]);
  await c.close();
  stdout.writeln(jsonEncode({'scenario': args[1], ...result}));
  exit(0);
}
