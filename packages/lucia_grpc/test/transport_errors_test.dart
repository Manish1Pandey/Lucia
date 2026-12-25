// A transport that throws something unexpected still ends the call with a
// GrpcError (no hang, no uncaught error), and connectTimeout is one budget
// for TCP, TLS and the server's SETTINGS together.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/io.dart';
import 'package:lucia_net/lucia_net.dart';

import 'support/tls_cert.dart';

final _m = Method<List<int>, List<int>>('/a/B', (r) => r, (b) => b);

final class _ThrowingHttp implements Transport {
  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      throw StateError('client bug');
  @override
  void close() {}
}

final class _StartThrows implements GrpcTransport {
  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) => throw StateError('transport bug');
  @override
  Readable<ChannelState> get state => Cell(ChannelState.ready);
  @override
  Future<void> shutdown() async {}
  @override
  Future<void> terminate() async {}
}

final class _SendThrowsStream implements GrpcStream {
  final _c = StreamController<GrpcMessage>();
  bool cancelled = false;
  @override
  Stream<GrpcMessage> get incoming => _c.stream;
  @override
  Future<Map<String, String>> get headers =>
      Completer<Map<String, String>>().future;
  @override
  Future<Map<String, String>> get trailers =>
      Completer<Map<String, String>>().future;
  @override
  Future<void> send(GrpcMessage message) => throw StateError('send bug');
  @override
  void closeSend() {}
  @override
  void cancel() => cancelled = true;
}

final class _SendThrows implements GrpcTransport {
  final streams = <_SendThrowsStream>[];
  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) {
    final s = _SendThrowsStream();
    streams.add(s);
    return s;
  }

  @override
  Readable<ChannelState> get state => Cell(ChannelState.ready);
  @override
  Future<void> shutdown() async {}
  @override
  Future<void> terminate() async {}
}

/// Runs [body] in a zone that records uncaught errors.
Future<(Object?, List<Object>)> _guarded(Future<Object?> Function() body) {
  final uncaught = <Object>[];
  final done = Completer<(Object?, List<Object>)>();
  runZonedGuarded(() async {
    Object? result;
    try {
      result = await body().timeout(const Duration(seconds: 3));
    } on Object catch (e) {
      result = e;
    }
    // Let a stray uncaught error surface before reporting.
    await Future<void>.delayed(const Duration(milliseconds: 50));
    done.complete((result, uncaught));
  }, (e, s) => uncaught.add(e));
  return done.future;
}

Matcher _grpc(int code) =>
    isA<GrpcError>().having((e) => e.code, 'code', code);

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  test(
    'gRPC-Web: a Transport that throws a non-NetError ends the call',
    () async {
      final channel = GrpcWebChannel(
        Uri.parse('http://x.invalid'),
        http: _ThrowingHttp(),
      );
      final (result, uncaught) = await _guarded(
        () => channel.unary(_m, const [1]),
      );
      expect(uncaught, isEmpty);
      expect(result, _grpc(StatusCode.internal));
      expect((result! as GrpcError).cause, isA<StateError>());
      await channel.terminate();
    },
  );

  test('gRPC-Web: an unsupported URL scheme ends the call', () async {
    final channel = GrpcWebChannel(Uri.parse('ftp://127.0.0.1:1'));
    final (result, uncaught) = await _guarded(
      () => channel.unary(_m, const [1]),
    );
    expect(uncaught, isEmpty);
    expect(result, isA<GrpcError>());
    await channel.terminate();
  });

  test('GrpcChannel: a transport whose start() throws ends the call', () async {
    final channel = GrpcChannel(_StartThrows());
    final (result, uncaught) = await _guarded(
      () => channel.unary(_m, const [1]),
    );
    expect(uncaught, isEmpty);
    expect(result, _grpc(StatusCode.internal));
    expect((result! as GrpcError).cause, isA<StateError>());
  });

  test('GrpcChannel: a stream whose send() throws ends a unary call', () async {
    final transport = _SendThrows();
    final channel = GrpcChannel(transport);
    final (result, uncaught) = await _guarded(
      () => channel.unary(_m, const [1]),
    );
    expect(uncaught, isEmpty);
    expect(result, _grpc(StatusCode.internal));
    expect(transport.streams.single.cancelled, isTrue);
  });

  test(
    'GrpcChannel: a stream whose send() throws ends a client stream',
    () async {
      final transport = _SendThrows();
      final channel = GrpcChannel(transport);
      final (result, uncaught) = await _guarded(
        () => channel.clientStream(
          _m,
          Stream.fromIterable([
            const [1],
            const [2],
          ]),
        ),
      );
      expect(uncaught, isEmpty);
      expect(result, _grpc(StatusCode.internal));
    },
  );

  test('connectTimeout covers TCP, TLS and SETTINGS together', () async {
    final ctx = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(testCertificate))
      ..usePrivateKeyBytes(utf8.encode(testPrivateKey))
      ..setAlpnProtocols(['h2'], true);
    final server = await ServerSocket.bind('localhost', 0);
    final open = <Object>[];
    server.listen((s) async {
      open.add(s);
      // A slow TLS handshake, then no SETTINGS at all.
      await Future<void>.delayed(const Duration(milliseconds: 900));
      final tls = await SecureSocket.secureServer(
        s,
        ctx,
        supportedProtocols: ['h2'],
      );
      open.add(tls);
      tls.listen((_) {}, onError: (Object _) {});
    });
    final trusted = SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(utf8.encode(testCaCertificate));
    final channel = Http2Channel(
      'localhost',
      port: server.port,
      security: ChannelSecurity.tls(context: trusted),
      connection: const ConnectionOptions(
        connectTimeout: Duration(milliseconds: 1200),
      ),
    );
    final clock = Stopwatch()..start();
    await expectLater(channel.unary(_m, const [1]), throwsA(isA<GrpcError>()));
    // Before the fix: about 900 + 1200 ms.
    expect(clock.elapsedMilliseconds, lessThan(1800));
    await channel.terminate();
    for (final s in open) {
      if (s is Socket) s.destroy();
    }
    await server.close();
  }, timeout: const Timeout(Duration(seconds: 30)));
}
