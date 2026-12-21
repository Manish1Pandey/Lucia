// FR-GRPC-30..32: gRPC-Web against a dart:io gRPC-Web server. Runs on the
// VM (lucia_net's HTTP engine) and in Chrome (fetch through dart:js_interop,
// `flutter test --platform chrome`); the server runs on the VM through
// spawnHybridUri either way.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/lucia_grpc.dart';

Method<List<int>, List<int>> _m(String name) =>
    Method('/test.Echo/$name', (r) => r, (b) => b);

final _unary = _m('Unary');
final _stream = _m('Stream');
final _fail = _m('Fail');
final _failAfter = _m('FailAfter');
final _collect = _m('Collect');
final _hold = _m('Hold');
final _http500 = _m('Http500');

void main() {
  late Stream<Object?> replies;
  late StreamSink<Object?> requests;
  late Uri url;

  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    final channel = spawnHybridUri(
      'support/grpc_web_server.dart',
      stayAlive: true,
    );
    replies = channel.stream.asBroadcastStream();
    requests = channel.sink;
    final port = (await replies.first)! as num;
    url = Uri.parse('http://127.0.0.1:${port.toInt()}');
  });

  Future<Map<Object?, Object?>> stats() async {
    final reply = replies.first;
    requests.add('stats');
    return (await reply)! as Map;
  }

  Future<int> holdsClosed() async =>
      ((await stats())['holdsClosed']! as num).toInt();

  Future<void> waitForClose(int before) async {
    for (var i = 0; i < 200; i++) {
      if (await holdsClosed() > before) return;
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    fail('the server never saw the call close');
  }

  for (final mode in GrpcWebMode.values) {
    group('${mode.name} mode', () {
      late GrpcWebChannel channel;
      setUp(() => channel = GrpcWebChannel(url, mode: mode));
      tearDown(() => channel.terminate());

      test('unary: message, headers and trailers', () async {
        final call = channel.callSingle(
          _unary,
          utf8.encode('hello'),
          options: const CallOptions(metadata: {'x-meta': 'm1'}),
        );
        expect(utf8.decode(await call.responses.single), 'hello');
        expect((await call.headers)['x-echo'], 'm1');
        expect((await call.trailers)['x-trail'], 'done');
        expect(channel.state.state, ChannelState.ready);
      });

      test('server stream: every message, in order', () async {
        final got = await channel
            .serverStream(_stream, utf8.encode('50,1000,0'))
            .toList();
        expect(got, hasLength(50));
        for (var i = 0; i < 50; i++) {
          expect(got[i], hasLength(1000));
          expect(got[i].first, i);
        }
      });

      test('server stream arrives while the call runs', () async {
        final clock = Stopwatch()..start();
        final first = await channel
            .serverStream(_stream, utf8.encode('3,10,150'))
            .first;
        expect(first, hasLength(10));
        expect(clock.elapsedMilliseconds, lessThan(250));
      });

      test('a 3 MB message across many chunks', () async {
        final big = List<int>.generate(3 << 20, (i) => i & 0xff);
        final back = await channel.unary(_unary, big);
        expect(back.length, big.length);
        expect(back[123457], big[123457]);
      });

      test('Trailers-Only error maps status and message', () async {
        await expectLater(
          channel.unary(_fail, [1]),
          throwsA(
            isA<GrpcError>()
                .having((e) => e.code, 'code', StatusCode.notFound)
                .having((e) => e.message, 'message', 'not here'),
          ),
        );
      });

      test('error in the trailer frame after a message', () async {
        final seen = <List<int>>[];
        Object? error;
        try {
          await channel.serverStream(_failAfter, [0]).forEach(seen.add);
        } on GrpcError catch (e) {
          error = e;
        }
        expect(seen, [
          [1, 2, 3],
        ]);
        expect(
          error,
          isA<GrpcError>()
              .having((e) => e.code, 'code', StatusCode.internal)
              .having((e) => e.message, 'message', 'broke mid'),
        );
      });

      test('client streaming sends all requests in one body', () async {
        final n = await channel.clientStream(
          _collect,
          Stream.fromIterable([
            [1],
            [2],
            [3],
          ]),
        );
        expect(utf8.decode(n), '3');
      });
    });
  }

  group('errors and lifetime', () {
    late GrpcWebChannel channel;
    setUp(() => channel = GrpcWebChannel(url));
    tearDown(() => channel.terminate());

    test('HTTP 500 without gRPC maps to unknown', () async {
      await expectLater(
        channel.unary(_http500, [1]),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.unknown),
        ),
      );
    });

    test('a message over the receive limit is refused', () async {
      await expectLater(
        channel.unary(
          _unary,
          List.filled(5000, 1),
          options: const CallOptions(maxReceiveMessageBytes: 1000),
        ),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.resourceExhausted,
          ),
        ),
      );
    });

    test('nothing listening: unavailable', () async {
      final dead = GrpcWebChannel(Uri.parse('http://127.0.0.1:9'));
      await expectLater(
        dead.unary(_unary, [1]),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
      expect(dead.state.state, ChannelState.transientFailure);
      await dead.terminate();
    });

    test('cancel(): call fails cancelled, the server sees the close', () async {
      final before = await holdsClosed();
      final call = channel.callSingle(_hold, [1]);
      final failed = call.responses.drain<void>();
      // Headers arrive before any message (spec Q11).
      await call.headers.timeout(const Duration(seconds: 5));
      call.cancel();
      await expectLater(
        failed,
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled),
        ),
      );
      await waitForClose(before);
    });

    test('CancelToken cancels', () async {
      final before = await holdsClosed();
      final token = CancelToken();
      final reply = channel.unary(_hold, [
        1,
      ], options: CallOptions(cancel: token));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      token.cancel();
      await expectLater(
        reply,
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled),
        ),
      );
      await waitForClose(before);
    });

    test('deadline: grpc-timeout sent, deadlineExceeded, closed', () async {
      final before = await holdsClosed();
      final clock = Stopwatch()..start();
      await expectLater(
        channel.unary(_hold, [
          1,
        ], options: const CallOptions(timeout: Duration(milliseconds: 200))),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.deadlineExceeded,
          ),
        ),
      );
      expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(195));
      final s = await stats();
      expect(s['lastTimeout'], isNotNull);
      expect(s['lastUserAgent'], contains('lucia-grpc-dart'));
      await waitForClose(before);
    });

    test('shutdown waits for calls, then refuses new ones', () async {
      final reply = channel.unary(_stream, utf8.encode('1,1,100'));
      final done = channel.shutdown();
      expect(await reply, hasLength(1));
      await done;
      expect(channel.state.state, ChannelState.shutdown);
      await expectLater(channel.unary(_unary, [1]), throwsA(isA<GrpcError>()));
    });
  });

  group('stores', () {
    late GrpcWebChannel channel;
    setUp(() => channel = GrpcWebChannel(url));
    tearDown(() => channel.terminate());

    test('GrpcCell loads, reloads when its request changes', () async {
      final word = Cell('one');
      final reply = GrpcCell(
        () => utf8.encode(word.state),
        (List<int> r) => channel.unary(_unary, r),
      );
      await reply.future;
      expect(utf8.decode(reply.state.data!), 'one');
      word.value = 'two';
      await Future<void>.delayed(Duration.zero);
      await reply.future;
      for (var i = 0; i < 100 && utf8.decode(reply.state.data!) != 'two'; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(utf8.decode(reply.state.data!), 'two');
      reply.dispose();
    });

    test('GrpcCell cancels the old call when the request changes', () async {
      final before = await holdsClosed();
      final which = Cell(0);
      final cell = GrpcCell(
        () => which.state,
        (int n) =>
            n == 0 ? channel.unary(_hold, [n]) : channel.unary(_unary, [n]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      which.value = 1;
      await waitForClose(before);
      await cell.future;
      expect(cell.state.data, [1]);
      cell.dispose();
    });

    test('disposing a GrpcCell cancels its call', () async {
      final before = await holdsClosed();
      final cell = GrpcCell(() => 0, (int _) => channel.unary(_hold, [0]));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      cell.dispose();
      await waitForClose(before);
    });

    test('GrpcStreamCell holds the newest message', () async {
      final cell = GrpcStreamCell(
        () => utf8.encode('5,4,0'),
        (List<int> r) => channel.serverStream(_stream, r),
      );
      for (var i = 0; i < 200 && cell.state.data?.first != 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(cell.state.data, [4, 4, 4, 4]);
      cell.dispose();
    });

    test('disposing a GrpcStreamCell cancels the stream', () async {
      final before = await holdsClosed();
      final cell = GrpcStreamCell(
        () => [0],
        (List<int> r) => channel.serverStream(_hold, r),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      cell.dispose();
      await waitForClose(before);
    });

    test('GrpcStreamCell reopens when the request changes', () async {
      final before = await holdsClosed();
      final which = Cell(0);
      final cell = GrpcStreamCell(
        () => which.state,
        (int n) => n == 0
            ? channel.serverStream(_hold, [0])
            : channel.serverStream(_stream, utf8.encode('1,2,0')),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      which.value = 1;
      await waitForClose(before);
      for (var i = 0; i < 200 && cell.state.data == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(cell.state.data, [0, 0]);
      cell.dispose();
    });
  });
}
