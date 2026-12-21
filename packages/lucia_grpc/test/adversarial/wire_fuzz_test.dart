// End-to-end wire fuzz: a valid server answer, randomly mutated, sent to the
// real client. Every call must end (deadline at worst) with a value or a
// GrpcError; nothing else may escape, nothing may stay pending.
// Seeded and repeatable: LUCIA_FUZZ_SEED, LUCIA_WIRE_ITER.
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';

import 'support/hostile_server.dart';

final int seed =
    int.tryParse(Platform.environment['LUCIA_FUZZ_SEED'] ?? '') ?? 20261220;
final int iterations =
    int.tryParse(Platform.environment['LUCIA_WIRE_ITER'] ?? '') ?? 200;

final raw = Method<List<int>, List<int>>('/adv.Svc/Call', (r) => r, (b) => b);

List<int> validAnswer(int stream, Random r) => [
  ...frame(Ft.headers, Ff.endHeaders, stream, okResponseHeaders()),
  for (var i = 0; i < r.nextInt(3); i++)
    ...frame(
      Ft.data,
      0,
      stream,
      grpcMessage(List.generate(r.nextInt(50), (_) => r.nextInt(256))),
    ),
  if (r.nextBool()) ...ping(List.filled(8, 1)),
  if (r.nextBool()) ...windowUpdate(0, 1 + r.nextInt(1000)),
  ...frame(Ft.headers, Ff.endHeaders | Ff.endStream, stream, trailers()),
];

List<int> mutate(List<int> bytes, Random r) {
  final out = [...bytes];
  for (var i = 0; i < 1 + r.nextInt(6); i++) {
    if (out.isEmpty) break;
    final at = r.nextInt(out.length);
    switch (r.nextInt(5)) {
      case 0:
        out[at] = r.nextInt(256);
      case 1:
        out[at] ^= 1 << r.nextInt(8);
      case 2:
        out.removeAt(at);
      case 3:
        out.insert(at, r.nextInt(256));
      case _:
        // Duplicate a slice (repeated frames).
        final end = min(out.length, at + 1 + r.nextInt(30));
        out.insertAll(end, out.sublist(at, end));
    }
  }
  return out;
}

void main() {
  test('mutated answers only ever end in a value or a GrpcError (seed $seed)', () async {
    final r = Random(seed);
    final outcomes = <String, int>{};
    for (var i = 0; i < iterations; i++) {
      final server = await HostileServer.start((p) async {
        p.handshake();
        final req = await p.waitRequest();
        await p.requestEnd(req.stream);
        final bytes = mutate(validAnswer(req.stream, r), r);
        // Random chunking too.
        var at = 0;
        while (at < bytes.length && !p.isClosed) {
          final n = min(bytes.length - at, 1 + r.nextInt(64));
          p.send(bytes.sublist(at, at + n));
          at += n;
          if (r.nextInt(4) == 0) await p.flush();
        }
      });
      final channel = Http2Channel(
        '127.0.0.1',
        port: server.port,
        security: const ChannelSecurity.insecure(),
        connection: const ConnectionOptions(
          connectTimeout: Duration(seconds: 1),
        ),
        options: const CallOptions(timeout: Duration(milliseconds: 300)),
      );
      try {
        await channel.unary<List<int>, List<int>>(raw, const [1]);
        outcomes.update('ok', (n) => n + 1, ifAbsent: () => 1);
      } on GrpcError catch (e) {
        outcomes.update(e.codeName, (n) => n + 1, ifAbsent: () => 1);
      } on Object catch (e, s) {
        fail('iteration $i: ${e.runtimeType} escaped: $e\n$s');
      }
      await channel.terminate();
      await server.close();
    }
    // ignore: avoid_print
    print('wire fuzz outcomes over $iterations runs: $outcomes');
  }, timeout: const Timeout(Duration(minutes: 3)));
}
