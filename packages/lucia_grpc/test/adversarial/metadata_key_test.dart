// Metadata keys and the user agent reach HPACK, which keeps only a
// character's low byte: a key outside printable ASCII must fail the call,
// and a user agent outside it is sent percent-encoded, never as raw or
// cut bytes.
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart' show Logger, LogLevel, Lucia;
import 'package:lucia_grpc/io.dart';
import 'package:lucia_grpc/src/h2/hpack.dart';

import 'support/hostile_server.dart';

final _raw = Method<List<int>, List<int>>('/adv.Svc/Call', (r) => r, (b) => b);

Future<(List<String>, Object?)> _call(
  Map<String, String> metadata, {
  String? userAgent,
}) async {
  final names = <String>[];
  final server = await HostileServer.start((p) async {
    p.handshake();
    final req = await p.waitRequest();
    final f = p.received.firstWhere((f) => f.type == Ft.headers);
    HpackDecoder().decode(f.payload, (n, v) => names.add('$n=$v'));
    await p.requestEnd(req.stream);
    p.respondOk(req.stream, [
      [1],
    ]);
  });
  final channel = Http2Channel(
    '127.0.0.1',
    port: server.port,
    security: const ChannelSecurity.insecure(),
    userAgent: userAgent,
  );
  Object? result;
  try {
    result = await channel.unary<List<int>, List<int>>(_raw, const [
      1,
    ], options: CallOptions(metadata: metadata));
  } on GrpcError catch (e) {
    result = e;
  }
  await channel.terminate();
  await server.close();
  return (names, result);
}

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  for (final key in ['x-š', 'x a', 'x-\u0000', 'x-K']) {
    test('key ${key.codeUnits} fails the call with internal', () async {
      final (names, result) = await _call({key: 'v'});
      expect(
        result,
        isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
      );
      expect(names.where((n) => n.endsWith('=v')), isEmpty);
    });
  }

  test('a printable key still goes out, lower-cased', () async {
    final (names, result) = await _call({'X-Trace_ID.1': 'v'});
    expect(result, [1]);
    expect(names, contains('x-trace_id.1=v'));
  });

  test('a non-ASCII user agent is percent-encoded', () async {
    final (names, result) = await _call(const {}, userAgent: 'app-é 50%');
    expect(result, [1]);
    final agent = names.firstWhere((n) => n.startsWith('user-agent='));
    expect(agent, startsWith('user-agent=app-%C3%A9 50% lucia-grpc-dart/'));
    expect(agent.codeUnits.every((c) => c >= 0x20 && c <= 0x7e), isTrue);
  });
}
