import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';
import 'package:lucia_net/lucia_net.dart';

final _raw = Method<List<int>, List<int>>(
  '/a/B',
  (r) => r,
  (b) => b,
  idempotent: true,
);

final class _Down implements Transport {
  int sends = 0;
  @override
  Future<TransportResponse> send(TransportRequest request) async {
    sends++;
    throw NetOffline('POST', request.url, 'down');
  }

  @override
  void close() {}
}

final class _ThrowingCloseSend implements GrpcStream {
  final _c = StreamController<GrpcMessage>();
  @override
  Stream<GrpcMessage> get incoming => _c.stream;
  @override
  Future<Map<String, String>> get headers =>
      Completer<Map<String, String>>().future;
  @override
  Future<Map<String, String>> get trailers =>
      Completer<Map<String, String>>().future;
  @override
  Future<void> send(GrpcMessage message) async {}
  @override
  void closeSend() => throw StateError('closeSend bug');
  @override
  void cancel() {}
}

final class _T implements GrpcTransport {
  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) => _ThrowingCloseSend();
  @override
  Readable<ChannelState> get state => Cell(ChannelState.ready);
  @override
  Future<void> shutdown() async {}
  @override
  Future<void> terminate() async {}
}

Future<(Object?, List<Object>)> _run(Future<Object?> Function() body) async {
  final uncaught = <Object>[];
  Object? result;
  await runZonedGuarded(() async {
    try {
      result = await body().timeout(const Duration(seconds: 1));
    } on Object catch (e) {
      result = e;
    }
  }, (e, s) => uncaught.add(e));
  return (result, uncaught);
}

void main() {
  test('gRPC-Web retry after shutdown() fails with unavailable', () async {
    final fake = _Down();
    final channel = GrpcWebChannel(Uri.parse('http://x'), http: fake);
    final f = channel.unary<List<int>, List<int>>(
      _raw,
      const [1],
      options: const CallOptions(
        retry: RetryPolicy(times: 3, delay: Duration(milliseconds: 50)),
      ),
    );
    Object? err;
    final done = f.catchError((Object e) {
      err = e;
      return <int>[];
    });
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(fake.sends, 1);
    unawaited(channel.shutdown());
    await done;
    expect(err, isA<GrpcError>());
    expect((err! as GrpcError).code, StatusCode.unavailable);
    expect(fake.sends, 1);
  });

  group('a transport whose closeSend() throws', () {
    final m = Method<List<int>, List<int>>('/a/B', (r) => r, (b) => b);

    test('unary fails with internal, no uncaught error', () async {
      final (r, uncaught) = await _run(
        () => GrpcChannel(_T()).unary(m, const [1]),
      );
      expect(uncaught, isEmpty);
      expect(r, isA<GrpcError>());
      expect((r! as GrpcError).code, StatusCode.internal);
      expect('$r', contains('closeSend bug'));
    });

    test('server stream fails with internal', () async {
      final (r, uncaught) = await _run(
        () => GrpcChannel(_T()).serverStream(m, const [1]).toList(),
      );
      expect(uncaught, isEmpty);
      expect((r! as GrpcError).code, StatusCode.internal);
    });

    test('client stream fails with internal', () async {
      final (r, uncaught) = await _run(
        () => GrpcChannel(_T()).clientStream(
          m,
          Stream.fromIterable(const [
            [1],
          ]),
        ),
      );
      expect(uncaught, isEmpty);
      expect((r! as GrpcError).code, StatusCode.internal);
    });

    test('bidi fails with internal', () async {
      final (r, uncaught) = await _run(
        () => GrpcChannel(_T())
            .bidi(
              m,
              Stream.fromIterable(const [
                [1],
              ]),
            )
            .toList(),
      );
      expect(uncaught, isEmpty);
      expect((r! as GrpcError).code, StatusCode.internal);
    });
  });
}
