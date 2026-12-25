// One CancelToken shared by many calls: it cancels every call still
// running, and a long-lived token does not grow with each finished call.
import 'dart:async';
import 'dart:io' show ProcessInfo;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

final _m = Method<List<int>, List<int>>('/a/B', (r) => r, (b) => b);

final class _Stream implements GrpcStream {
  _Stream(this.hold) {
    if (!hold) {
      _c.add(GrpcMessage(Uint8List(1)));
      unawaited(_c.close());
    }
  }
  final bool hold;
  final _c = StreamController<GrpcMessage>();
  final _never = Completer<Map<String, String>>();
  bool cancelled = false;

  @override
  Stream<GrpcMessage> get incoming => _c.stream;
  @override
  Future<Map<String, String>> get headers async => const {
    ':status': '200',
    'content-type': 'application/grpc',
  };
  @override
  Future<Map<String, String>> get trailers =>
      hold ? _never.future : Future.value(const {'grpc-status': '0'});
  @override
  Future<void> send(GrpcMessage message) async {}
  @override
  void closeSend() {}
  @override
  void cancel() => cancelled = true;
}

final class _Transport implements GrpcTransport {
  _Transport({this.keep = true});

  /// Whether [start] records each stream. The memory test turns it off, so
  /// its own list does not grow with every call.
  final bool keep;
  bool hold = false;
  final streams = <_Stream>[];
  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) {
    final s = _Stream(hold);
    if (keep) streams.add(s);
    return s;
  }

  @override
  Readable<ChannelState> get state => Cell(ChannelState.ready);
  @override
  Future<void> shutdown() async {}
  @override
  Future<void> terminate() async {}
}

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  test(
    'a shared token cancels every running call, not finished ones',
    () async {
      final transport = _Transport();
      final channel = GrpcChannel(transport);
      final token = CancelToken();
      final options = CallOptions(cancel: token);
      expect(await channel.unary(_m, const [1], options: options), [0]);
      transport.hold = true;
      final running = [
        for (var i = 0; i < 3; i++)
          channel
              .unary(_m, const [1], options: options)
              .then<Object?>((v) => v, onError: (Object e) => e),
      ];
      await Future<void>.delayed(Duration.zero);
      token.cancel();
      final results = await Future.wait(running);
      for (final r in results) {
        expect(
          r,
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled),
        );
      }
      expect(transport.streams.skip(1).every((s) => s.cancelled), isTrue);
      // A call on the cancelled token fails at once.
      await expectLater(
        channel.unary(_m, const [1], options: options),
        throwsA(isA<GrpcError>()),
      );
    },
  );

  test(
    'a long-lived token does not grow with each call',
    () async {
      final channel = GrpcChannel(_Transport(keep: false));
      Future<int> run(CancelToken? token, int calls) async {
        final options = CallOptions(cancel: token);
        for (var i = 0; i < calls; i++) {
          await channel.unary(_m, const [1], options: options);
        }
        for (var k = 0; k < 20; k++) {
          var junk = [for (var j = 0; j < 50; j++) Uint8List(100000)];
          junk = const [];
          expect(junk, isEmpty);
          await Future<void>.delayed(Duration.zero);
        }
        return ProcessInfo.currentRss;
      }

      await run(null, 20000);
      final base = await run(null, 20000);
      final token = CancelToken();
      await run(token, 20000);
      final after20k = await run(token, 0);
      final after80k = await run(token, 60000);
      // Before the fix: about 800 bytes per call, near +48 MiB here.
      final growth = (after80k - after20k) >> 20;
      expect(growth, lessThan(16), reason: 'grew $growth MiB (base $base)');
    },
    testOn: 'vm',
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
