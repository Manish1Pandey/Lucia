// FR-GRPC-03/07 (spec Q11, Q12): response headers reach GrpcCall.headers
// as soon as they arrive, and a deadline never fires before it is due.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

/// A transport whose calls answer with headers and then nothing, until
/// cancelled.
final class _SilentTransport implements GrpcTransport {
  final Cell<ChannelState> _state = Cell(ChannelState.ready);
  final List<_SilentStream> started = [];

  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) => _SilentStream()..let(started.add);

  @override
  Readable<ChannelState> get state => _state;

  @override
  Future<void> shutdown() async {}

  @override
  Future<void> terminate() async {}
}

final class _SilentStream implements GrpcStream {
  final _out = StreamController<GrpcMessage>();
  final _trailers = Completer<Map<String, String>>();
  bool cancelled = false;

  void let(void Function(_SilentStream) f) => f(this);

  @override
  Stream<GrpcMessage> get incoming => _out.stream;

  @override
  Future<Map<String, String>> get headers => Future.value(const {
    ':status': '200',
    'content-type': 'application/grpc',
    'x-hello': 'early',
  });

  @override
  Future<Map<String, String>> get trailers => _trailers.future;

  @override
  Future<void> send(GrpcMessage message) async {}

  @override
  void closeSend() {}

  @override
  void cancel() {
    cancelled = true;
    if (!_trailers.isCompleted) {
      _trailers.completeError(GrpcError(StatusCode.cancelled));
      _trailers.future.ignore();
    }
    unawaited(_out.close());
  }
}

final _method = Method<List<int>, List<int>>(
  '/t.T/Wait',
  (r) => r,
  Uint8List.fromList,
);

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  test('headers complete on arrival on a stream that sends nothing', () async {
    final transport = _SilentTransport();
    final channel = GrpcChannel(transport);
    final call = channel.callSingle(_method, [1]);
    final failed = call.responses.drain<void>().catchError((Object _) {});
    final headers = await call.headers.timeout(const Duration(seconds: 2));
    expect(headers['x-hello'], 'early');
    call.cancel();
    await failed;
    expect(transport.started.single.cancelled, isTrue);
  });

  test('a deadline never fires before it is due, and not much after', () async {
    final channel = GrpcChannel(_SilentTransport());
    final late = <int>[];
    final base = <int>[];
    for (final ms in [1, 4, 6, 30, 100]) {
      for (var i = 0; i < 4; i++) {
        final clock = Stopwatch()..start();
        await expectLater(
          channel.unary(_method, [
            1,
          ], options: CallOptions(timeout: Duration(milliseconds: ms))),
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.deadlineExceeded,
            ),
          ),
        );
        final elapsed = clock.elapsedMicroseconds;
        expect(elapsed, greaterThanOrEqualTo(ms * 1000), reason: '$ms ms');
        late.add(elapsed - ms * 1000);
        // A plain timer of the same length, right after: how late this
        // machine fires timers at this moment (other test files share
        // the CPU).
        final plain = Stopwatch()..start();
        await Future<void>.delayed(Duration(milliseconds: ms));
        base.add(plain.elapsedMicroseconds - ms * 1000);
      }
    }
    late.sort();
    base.sort();
    // The deadline may be late only by what the machine adds to any
    // timer, plus a little. Compared at the fastest of 20 samples: a
    // delay Lucia adds shows in every sample, while the CPU being shared
    // with other test files only adds random spikes. The bench measures
    // the real lateness (lucia-grpc-comparison, "deadline" row).
    expect(
      late.first,
      lessThan(base.first + 5000),
      reason: 'deadline $late, plain timer $base',
    );
  });
}
