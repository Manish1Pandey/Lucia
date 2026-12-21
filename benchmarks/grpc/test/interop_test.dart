// Interop: lucia_grpc (its own HTTP/2 client) against the official
// package:grpc Dart server, with protoc-generated messages
// (protos/interop.proto -> lib/src/generated, made with protoc 34 and
// protoc_plugin 25.1.0 on the work Mac).
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:grpc/grpc.dart' as grpc;
import 'package:grpc/src/generated/google/protobuf/any.pb.dart' as pb_any;
import 'package:grpc/src/generated/google/rpc/status.pb.dart' as pb_status;
import 'package:lucia_grpc/io.dart';
import 'package:lucia_grpc_comparison/src/generated/interop.pbgrpc.dart' as gen;
import 'package:lucia_grpc_comparison/src/generated/interop.pb.dart';
import 'package:test/test.dart';

import 'tls_cert.dart';

/// The client an app writes for lucia_grpc: one line per RPC.
class InteropClient {
  InteropClient(this.channel);
  final GrpcChannel channel;

  static final _unary = Method<Echo, Echo>.proto('/interop.Interop/Unary', Echo.fromBuffer, idempotent: true);
  static final _serverStream = Method<Echo, Echo>.proto('/interop.Interop/ServerStream', Echo.fromBuffer);
  static final _clientStream = Method<Echo, Echo>.proto('/interop.Interop/ClientStream', Echo.fromBuffer);
  static final _bidi = Method<Echo, Echo>.proto('/interop.Interop/Bidi', Echo.fromBuffer);
  static final _metadata = Method<Echo, Echo>.proto('/interop.Interop/Metadata', Echo.fromBuffer);
  static final _fail = Method<Echo, Echo>.proto('/interop.Interop/Fail', Echo.fromBuffer);
  static final _sleep = Method<Echo, Echo>.proto('/interop.Interop/Sleep', Echo.fromBuffer);
  static final _lastSleep = Method<Echo, Echo>.proto('/interop.Interop/LastSleepCancelled', Echo.fromBuffer);

  Future<Echo> unary(Echo r, {CallOptions? options}) => channel.unary(_unary, r, options: options);
  Stream<Echo> serverStream(Echo r, {CallOptions? options}) => channel.serverStream(_serverStream, r, options: options);
  Future<Echo> clientStream(Stream<Echo> r, {CallOptions? options}) =>
      channel.clientStream(_clientStream, r, options: options);
  Stream<Echo> bidi(Stream<Echo> r, {CallOptions? options}) => channel.bidi(_bidi, r, options: options);
  GrpcCall<Echo> metadata(Echo r, {CallOptions? options}) => channel.callSingle(_metadata, r, options: options);
  Future<Echo> fail(Echo r) => channel.unary(_fail, r);
  Future<Echo> sleep(Echo r, {CallOptions? options}) => channel.unary(_sleep, r, options: options);
  Future<Echo> lastSleepCancelled() => channel.unary(_lastSleep, Echo());
}

class InteropService extends gen.InteropServiceBase {
  bool sleepSawCancel = false;

  @override
  Future<Echo> unary(grpc.ServiceCall call, Echo request) async => request;

  @override
  Stream<Echo> serverStream(grpc.ServiceCall call, Echo request) async* {
    for (var i = 0; i < request.count; i++) {
      yield Echo(text: '${request.text}$i', body: request.body);
    }
  }

  @override
  Future<Echo> clientStream(grpc.ServiceCall call, Stream<Echo> request) async {
    final texts = <String>[];
    var bytes = 0;
    await for (final r in request) {
      texts.add(r.text);
      bytes += r.body.length;
    }
    return Echo(text: texts.join('+'), count: bytes);
  }

  @override
  Stream<Echo> bidi(grpc.ServiceCall call, Stream<Echo> request) =>
      request.map((r) => Echo(text: 'echo:${r.text}', body: r.body));

  @override
  Future<Echo> metadata(grpc.ServiceCall call, Echo request) async {
    final md = call.clientMetadata!;
    call.headers!.addAll({
      for (final e in md.entries)
        if (e.key.startsWith('x-')) 'echo-${e.key}': e.value,
    });
    call.trailers!['x-trailer'] = 'bye';
    return Echo(text: jsonEncode({'grpc-timeout': md['grpc-timeout'], 'user-agent': md['user-agent']}));
  }

  @override
  Future<Echo> fail(grpc.ServiceCall call, Echo request) async {
    final status = pb_status.Status(
      code: request.status,
      message: request.text,
      details: [pb_any.Any.pack(ErrorInfo(reason: 'NO_USER', domain: 'interop'))],
    );
    call.trailers!['grpc-status-details-bin'] = base64.encode(status.writeToBuffer()).replaceAll('=', '');
    throw grpc.GrpcError.custom(request.status, request.text);
  }

  @override
  Future<Echo> sleep(grpc.ServiceCall call, Echo request) async {
    sleepSawCancel = false;
    final end = DateTime.now().add(Duration(milliseconds: request.sleepMs));
    while (DateTime.now().isBefore(end)) {
      if (call.isCanceled) {
        sleepSawCancel = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    return Echo(text: 'slept');
  }

  @override
  Future<Echo> lastSleepCancelled(grpc.ServiceCall call, Echo request) async =>
      Echo(text: '$sleepSawCancel');
}

void main() {
  late grpc.Server server;
  late InteropService service;
  late Http2Channel channel;
  late InteropClient client;

  setUp(() async {
    service = InteropService();
    server = grpc.Server.create(
      services: [service],
      codecRegistry: grpc.CodecRegistry(codecs: const [grpc.GzipCodec(), grpc.IdentityCodec()]),
    );
    await server.serve(address: InternetAddress.loopbackIPv4, port: 0);
    channel = Http2Channel('127.0.0.1', port: server.port!, security: const ChannelSecurity.insecure());
    client = InteropClient(channel);
  });

  tearDown(() async {
    await channel.terminate();
    await server.shutdown();
  });

  test('unary with a protoc-generated message', () async {
    final body = Uint8List.fromList(List.generate(1000, (i) => i & 0xff));
    final reply = await client.unary(Echo(text: 'héllo', body: body, count: 7));
    expect(reply.text, 'héllo');
    expect(reply.body, body);
    expect(reply.count, 7);
  });

  test('200 unary calls in parallel on one connection', () async {
    final replies = await Future.wait([for (var i = 0; i < 200; i++) client.unary(Echo(text: 'n$i'))]);
    expect(replies.map((r) => r.text), [for (var i = 0; i < 200; i++) 'n$i']);
  });

  test('server streaming', () async {
    final replies = await client.serverStream(Echo(text: 'm', count: 5)).toList();
    expect(replies.map((r) => r.text), ['m0', 'm1', 'm2', 'm3', 'm4']);
  });

  test('server streaming: 2000 messages of 16 KiB (flow control)', () async {
    var n = 0;
    var bytes = 0;
    await for (final r in client.serverStream(Echo(text: '', count: 2000, body: Uint8List(16 << 10)))) {
      n++;
      bytes += r.body.length;
    }
    expect(n, 2000);
    expect(bytes, 2000 * (16 << 10));
  });

  test('client streaming', () async {
    final reply = await client.clientStream(
      Stream.fromIterable([for (var i = 0; i < 100; i++) Echo(text: 't$i', body: Uint8List(64 << 10))]),
    );
    expect(reply.text, [for (var i = 0; i < 100; i++) 't$i'].join('+'));
    expect(reply.count, 100 * (64 << 10));
  });

  test('bidi interleaves', () async {
    final requests = StreamController<Echo>();
    final replies = StreamIterator(client.bidi(requests.stream));
    for (var i = 0; i < 10; i++) {
      requests.add(Echo(text: 'r$i'));
      expect(await replies.moveNext(), isTrue);
      expect(replies.current.text, 'echo:r$i');
    }
    await requests.close();
    expect(await replies.moveNext(), isFalse);
  });

  test('metadata: request headers, response headers and trailers', () async {
    final call = client.metadata(
      Echo(),
      options: const CallOptions(metadata: {'x-user': 'ada', 'x-key-bin': 'AQID'}, timeout: Duration(seconds: 20)),
    );
    final reply = await call.responses.single;
    final seen = jsonDecode(reply.text) as Map<String, Object?>;
    expect(seen['grpc-timeout'], isNotNull);
    expect(seen['user-agent'], startsWith('lucia-grpc-dart/'));
    final headers = await call.headers;
    expect(headers['echo-x-user'], 'ada');
    expect(headers['echo-x-key-bin'], isNotNull);
    expect((await call.trailers)['x-trailer'], 'bye');
  });

  test('errors: status, message and google.rpc.Status details', () async {
    try {
      await client.fail(Echo(status: StatusCode.notFound, text: 'no user Zoë'));
      fail('no error');
    } on GrpcError catch (e) {
      expect(e.code, StatusCode.notFound);
      expect(e.message, 'no user Zoë');
      final detail = e.statusDetails.single;
      expect(detail.typeUrl, 'type.googleapis.com/interop.ErrorInfo');
      final info = ErrorInfo.fromBuffer(detail.value);
      expect(info.reason, 'NO_USER');
      expect(info.domain, 'interop');
    }
  });

  test('deadline: deadline exceeded, the server sees the cancel', () async {
    await expectLater(
      client.sleep(Echo(sleepMs: 3000), options: const CallOptions(timeout: Duration(milliseconds: 200))),
      throwsA(isA<GrpcError>().having((e) => e.code, 'code', StatusCode.deadlineExceeded)),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await client.lastSleepCancelled()).text, 'true');
  });

  test('cancellation with a CancelToken', () async {
    final token = CancelToken();
    final call = client.sleep(Echo(sleepMs: 3000), options: CallOptions(cancel: token));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    token.cancel();
    await expectLater(call, throwsA(isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled)));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect((await client.lastSleepCancelled()).text, 'true');
  });

  test('gzip both ways', () async {
    final body = Uint8List(256 << 10); // zeros: compresses well
    final reply = await client.unary(Echo(text: 'gz', body: body), options: const CallOptions(compression: 'gzip'));
    expect(reply.body, body);
    expect(reply.text, 'gz');
  });

  test('unimplemented method', () async {
    final m = Method<Echo, Echo>.proto('/interop.Interop/Nope', Echo.fromBuffer);
    await expectLater(
      channel.unary(m, Echo()),
      throwsA(isA<GrpcError>().having((e) => e.code, 'code', StatusCode.unimplemented)),
    );
  });

  test('server shutdown (GOAWAY) lets a running stream finish; then reconnect', () async {
    final stream = client.serverStream(Echo(text: 'x', count: 2000, body: Uint8List(1024)));
    final counted = stream.length;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final closing = server.shutdown();
    expect(await counted, 2000);
    await closing;
    await expectLater(
      client.unary(Echo(text: 'gone')),
      throwsA(isA<GrpcError>().having((e) => e.code, 'code', StatusCode.unavailable)),
    );
    server = grpc.Server.create(services: [service]);
    await server.serve(address: InternetAddress.loopbackIPv4, port: 0);
    await channel.terminate();
    channel = Http2Channel('127.0.0.1', port: server.port!, security: const ChannelSecurity.insecure());
    client = InteropClient(channel);
    expect((await client.unary(Echo(text: 'back'))).text, 'back');
  });

  test('TLS with ALPN h2 against the official server', () async {
    await server.shutdown();
    server = grpc.Server.create(services: [service]);
    await server.serve(
      address: InternetAddress.loopbackIPv4,
      port: 0,
      security: grpc.ServerTlsCredentials(
        certificate: utf8.encode(testCertificate),
        privateKey: utf8.encode(testPrivateKey),
      ),
    );
    await channel.terminate();
    final trusted = SecurityContext(withTrustedRoots: false)..setTrustedCertificatesBytes(utf8.encode(testCaCertificate));
    channel = Http2Channel('localhost', port: server.port!, security: ChannelSecurity.tls(context: trusted));
    client = InteropClient(channel);
    expect((await client.unary(Echo(text: 'secure'))).text, 'secure');
    expect(await client.serverStream(Echo(text: 's', count: 3)).length, 3);
  });
}
