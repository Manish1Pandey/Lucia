// Regressions: the timeout, cancel token, retry policy and idempotent flag
// a GrpcInterceptor.onCall returns are used, not only its metadata.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

final _m = Method<List<int>, List<int>>('/a/B', (r) => r, (b) => b);

/// A stream that never answers, or answers Trailers-Only with [status].
final class _Stream implements GrpcStream {
  _Stream(this.status);
  final String? status;
  final _c = StreamController<GrpcMessage>();
  final _never = Completer<Map<String, String>>();
  bool cancelled = false;

  @override
  Stream<GrpcMessage> get incoming {
    if (status != null) scheduleMicrotask(() => unawaited(_c.close()));
    return _c.stream;
  }

  Map<String, String> get _trailersOnly => {
    ':status': '200',
    'content-type': 'application/grpc',
    'grpc-status': status!,
  };

  @override
  Future<Map<String, String>> get headers =>
      status == null ? _never.future : Future.value(_trailersOnly);
  @override
  Future<Map<String, String>> get trailers =>
      status == null ? _never.future : Future.value(_trailersOnly);
  @override
  Future<void> send(GrpcMessage message) async {}
  @override
  void closeSend() {}
  @override
  void cancel() => cancelled = true;
}

final class _Transport implements GrpcTransport {
  _Transport([this.status]);
  final String? status;
  final starts = <Map<String, String>>[];
  final streams = <_Stream>[];

  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) {
    starts.add(Map.of(metadata));
    final s = _Stream(status);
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

final class _Merge extends GrpcInterceptor {
  _Merge(this.extra, {this.delay});
  final CallOptions extra;
  final Duration? delay;
  @override
  FutureOr<CallOptions> onCall(String path, CallOptions options) async {
    if (delay != null) await Future<void>.delayed(delay!);
    return options.merge(extra);
  }
}

Future<Object?> _outcome(Future<List<int>> call) => call
    .then<Object?>((v) => v, onError: (Object e) => e)
    .timeout(const Duration(seconds: 2), onTimeout: () => 'hung');

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  test('a timeout an interceptor returns is sent and enforced', () async {
    final transport = _Transport();
    final channel = GrpcChannel(
      transport,
      interceptors: [
        _Merge(const CallOptions(timeout: Duration(milliseconds: 50))),
      ],
    );
    final watch = Stopwatch()..start();
    final result = await _outcome(channel.unary(_m, const [1]));
    expect(result, isA<GrpcError>());
    expect((result! as GrpcError).code, StatusCode.deadlineExceeded);
    expect(watch.elapsedMilliseconds, lessThan(1000));
    expect(transport.starts.single['grpc-timeout'], isNotNull);
    expect(transport.streams.single.cancelled, isTrue);
  });

  test('an interceptor timeout counts from the start of the call', () async {
    final transport = _Transport();
    final channel = GrpcChannel(
      transport,
      interceptors: [
        _Merge(
          const CallOptions(timeout: Duration(milliseconds: 300)),
          delay: const Duration(milliseconds: 200),
        ),
      ],
    );
    final watch = Stopwatch()..start();
    final result = await _outcome(channel.unary(_m, const [1]));
    expect((result! as GrpcError).code, StatusCode.deadlineExceeded);
    final ms = watch.elapsedMilliseconds;
    expect(ms, greaterThanOrEqualTo(300));
    // Counted from after the interceptor it would be 500 ms.
    expect(ms, lessThan(460));
    // What was left after the interceptor, not the full 300 ms.
    final sent = transport.starts.single['grpc-timeout']!;
    final value = int.parse(sent.substring(0, sent.length - 1));
    final unit = sent[sent.length - 1];
    final micros = switch (unit) {
      'u' => value,
      'm' => value * 1000,
      'S' => value * 1000000,
      _ => value ~/ 1000,
    };
    expect(micros, lessThan(200000));
  });

  test('a cancel token an interceptor returns cancels the call', () async {
    final transport = _Transport();
    final token = CancelToken();
    final channel = GrpcChannel(
      transport,
      interceptors: [_Merge(CallOptions(cancel: token))],
    );
    final pending = _outcome(channel.unary(_m, const [1]));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    token.cancel();
    final result = await pending;
    expect(result, isA<GrpcError>());
    expect((result! as GrpcError).code, StatusCode.cancelled);
  });

  test('an already cancelled interceptor token fails the call', () async {
    final transport = _Transport();
    final token = CancelToken()..cancel();
    final channel = GrpcChannel(
      transport,
      interceptors: [_Merge(CallOptions(cancel: token))],
    );
    final result = await _outcome(channel.unary(_m, const [1]));
    expect((result! as GrpcError).code, StatusCode.cancelled);
    expect(transport.starts, isEmpty);
  });

  test('retry and idempotent an interceptor returns are used', () async {
    final transport = _Transport('14');
    final channel = GrpcChannel(
      transport,
      interceptors: [
        _Merge(
          const CallOptions(
            idempotent: true,
            retry: RetryPolicy(times: 2, delay: Duration(milliseconds: 1)),
          ),
        ),
      ],
    );
    final result = await _outcome(channel.unary(_m, const [1]));
    expect((result! as GrpcError).code, StatusCode.unavailable);
    expect(transport.starts, hasLength(3));
  });
}
