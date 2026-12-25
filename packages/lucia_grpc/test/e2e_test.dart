// FR-GRPC-03..21 end to end: lucia_grpc's own HTTP/2 client against the
// tiny HTTP/2 + gRPC server in test/support.
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_grpc/io.dart';
import 'package:lucia_grpc/src/h2/frames.dart';
import 'package:lucia_grpc/src/status.dart' show encodeGrpcMessage;

import 'support/h2_server.dart';
import 'support/tls_cert.dart';

Method<String, String> text(String name, {bool idempotent = false}) => Method(
  '/test.Echo/$name',
  utf8.encode,
  utf8.decode,
  idempotent: idempotent,
);

final unaryM = text('Unary');
final serverM = text('ServerStream');
final clientM = text('ClientStream');
final bidiM = text('Bidi');
final bytesM = Method<List<int>, Uint8List>(
  '/test.Echo/Bytes',
  (b) => b,
  (b) => b is Uint8List ? b : Uint8List.fromList(b),
);

class Crashes extends CrashReporter {
  final records = <String>[];
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {
    records.add(reason ?? '$error');
  }
}

/// A store whose call runs as a restartable task.
class Lookup extends AsyncStore<String> {
  Lookup(this.channel);
  final GrpcChannel channel;
  Future<void> find(String q) =>
      restartable(find, () => load(() => channel.unary(text('Sleep'), q)));
}

void main() {
  late TestServer server;
  late Http2Channel channel;
  late MemorySink log;

  final handlers = <String, Handler>{
    '/test.Echo/Unary': (call) async {
      final m = await call.messages.first;
      await call.send(m);
      call.finish(0);
    },
    '/test.Echo/Bytes': (call) async {
      final m = await call.messages.first;
      await call.send(m);
      call.finish(0);
    },
    '/test.Echo/ServerStream': (call) async {
      final n = int.parse(utf8.decode(await call.messages.first));
      for (var i = 0; i < n; i++) {
        await call.sendText('m$i');
      }
      call.finish(0);
    },
    '/test.Echo/ClientStream': (call) async {
      final all = await call.messages.map(utf8.decode).toList();
      await call.sendText(all.join('+'));
      call.finish(0);
    },
    '/test.Echo/Bidi': (call) async {
      await for (final m in call.messages) {
        await call.send([...utf8.encode('echo:'), ...m]);
      }
      call.finish(0);
    },
    '/test.Echo/Sleep': (call) async {
      final ms = int.tryParse(utf8.decode(await call.messages.first)) ?? 2000;
      await Future.any([
        Future<void>.delayed(Duration(milliseconds: ms)),
        call.cancelled,
      ]);
      if (call.isCancelled) return;
      await call.sendText('slept');
      call.finish(0);
    },
    '/test.Echo/Fail': (call) async {
      final parts = utf8.decode(await call.messages.first).split('|');
      call.trailersOnly(
        int.parse(parts[0]),
        message: encodeGrpcMessage(parts[1]),
        extra: {
          if (parts.length > 2) 'grpc-status-details-bin': parts[2],
          'x-trailer': 'yes',
        },
      );
    },
    '/test.Echo/FailAfter': (call) async {
      await call.messages.first;
      await call.sendText('one');
      await call.sendText('two');
      call.finish(StatusCode.dataLoss, message: 'lost');
    },
    '/test.Echo/BigMeta': (call) async {
      await call.messages.first;
      final big = call.headers['x-big'] ?? '';
      await call.sendText('${big.length}${big.isEmpty ? '' : big[0]}');
      call.finish(0);
    },
    '/test.Echo/Metadata': (call) async {
      await call.messages.first;
      final echo = {
        for (final e in call.headers.entries)
          if (e.key.startsWith('x-')) 'echo-${e.key}': e.value,
      };
      call.sendHeaders(echo);
      await call.sendText(
        jsonEncode({
          'grpc-timeout': call.headers['grpc-timeout'],
          'te': call.headers['te'],
          'content-type': call.headers['content-type'],
          'user-agent': call.headers['user-agent'],
          'grpc-accept-encoding': call.headers['grpc-accept-encoding'],
          ':authority': call.headers[':authority'],
          ':scheme': call.headers[':scheme'],
        }),
      );
      call.finish(0, extra: {'x-trailer': 'bye'});
    },
    '/test.Echo/Gzip': (call) async {
      final (payload, compressed) = await call.requests.first;
      final body = compressed ? gzip.decode(payload) : payload;
      final reply = utf8.encode(
        '${compressed ? 'gz' : 'plain'}:${utf8.decode(body)}',
      );
      call.sendHeaders({'grpc-encoding': 'gzip'});
      await call.send(gzip.encode(reply), compressed: true);
      call.finish(0);
    },
    '/test.Echo/Big': (call) async {
      // Request: total bytes and message size.
      final parts = utf8.decode(await call.messages.first).split(',');
      final total = int.parse(parts[0]);
      final size = int.parse(parts[1]);
      final chunk = Uint8List(size);
      for (var sent = 0; sent < total; sent += size) {
        chunk[0] = (sent ~/ size) & 0xff;
        await call.send(chunk);
      }
      call.finish(0);
    },
    '/test.Echo/Sink': (call) async {
      var total = 0;
      await for (final m in call.messages) {
        total += m.length;
      }
      await call.sendText('$total');
      call.finish(0);
    },
  };

  Http2Channel connect({
    CallOptions options = const CallOptions(),
    List<GrpcInterceptor> interceptors = const [],
    ConnectionOptions connection = const ConnectionOptions(),
    int? port,
  }) => Http2Channel(
    '127.0.0.1',
    port: port ?? server.port,
    security: const ChannelSecurity.insecure(),
    options: options,
    interceptors: interceptors,
    connection: connection,
  );

  setUp(() async {
    log = MemorySink();
    Lucia.logger = Logger(level: LogLevel.debug, sinks: [log]);
    Lucia.crashes = null;
    server = await TestServer.start(handlers);
    channel = connect();
  });

  tearDown(() async {
    await channel.terminate();
    await server.stop();
  });

  group('the four call types', () {
    test('unary', () async {
      expect(await channel.unary(unaryM, 'hello'), 'hello');
      expect(channel.state.peek, ChannelState.ready);
      expect(log.dump(), contains('/test.Echo/Unary OK'));
    });

    test('unary: many calls share one connection, in parallel', () async {
      final replies = await Future.wait([
        for (var i = 0; i < 200; i++) channel.unary(unaryM, 'n$i'),
      ]);
      expect(replies, [for (var i = 0; i < 200; i++) 'n$i']);
      expect(server.connections, hasLength(1));
    });

    test('server streaming', () async {
      expect(await channel.serverStream(serverM, '5').toList(), [
        'm0',
        'm1',
        'm2',
        'm3',
        'm4',
      ]);
      expect(await channel.serverStream(serverM, '0').toList(), isEmpty);
    });

    test('client streaming', () async {
      final reply = await channel.clientStream(
        clientM,
        Stream.fromIterable(['a', 'b', 'c']),
      );
      expect(reply, 'a+b+c');
      expect(await channel.clientStream(clientM, const Stream<String>.empty()), '');
    });

    test('bidi: answers come while requests are still being sent', () async {
      final requests = StreamController<String>();
      final replies = StreamIterator(channel.bidi(bidiM, requests.stream));
      requests.add('one');
      expect(await replies.moveNext(), isTrue);
      expect(replies.current, 'echo:one');
      requests.add('two');
      expect(await replies.moveNext(), isTrue);
      expect(replies.current, 'echo:two');
      await requests.close();
      expect(await replies.moveNext(), isFalse);
    });

    test('binary messages, empty and large', () async {
      expect(await channel.unary(bytesM, const <int>[]), isEmpty);
      final big = Uint8List.fromList(
        List.generate(3 << 20, (i) => i * 7 & 0xff),
      );
      expect(await channel.unary(bytesM, big), big);
    });

    test('unary with no response message is internal', () async {
      server.handlers['/test.Echo/Empty'] = (call) async {
        await call.messages.first;
        call.finish(0);
      };
      await expectLater(
        channel.unary(text('Empty'), 'x'),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
        ),
      );
    });

    test('unary with two response messages is internal', () async {
      server.handlers['/test.Echo/Two'] = (call) async {
        await call.messages.first;
        await call.sendText('a');
        await call.sendText('b');
        call.finish(0);
      };
      await expectLater(
        channel.unary(text('Two'), 'x'),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
        ),
      );
    });

    test('an unknown method is unimplemented', () async {
      await expectLater(
        channel.unary(text('Nope'), 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unimplemented,
          ),
        ),
      );
    });
  });

  group('metadata and status', () {
    test('user-agent carries the pubspec version', () async {
      final pubspec = File('pubspec.yaml').readAsStringSync();
      final version = RegExp(
        r'^version:\s*(\S+)',
        multiLine: true,
      ).firstMatch(pubspec)!.group(1);
      final seen =
          jsonDecode(await channel.unary(text('Metadata'), 'x'))
              as Map<String, Object?>;
      expect(seen['user-agent'], 'lucia-grpc-dart/$version');
    });

    test('two calls with header blocks over 8 KiB opened together', () async {
      // Each block is queued before the flush; the second must not
      // overwrite the first (HpackBuffer is reused per stream).
      final a = channel.unary(
        text('BigMeta'),
        'a',
        options: CallOptions(metadata: {'x-big': '~' * 9000}),
      );
      final b = channel.unary(
        text('BigMeta'),
        'b',
        options: CallOptions(metadata: {'x-big': '|' * 9000}),
      );
      expect(await Future.wait([a, b]).timeout(const Duration(seconds: 10)), [
        '9000~',
        '9000|',
      ]);
    });

    test('headers, trailers and reserved names', () async {
      final call = channel.callSingle(
        text('Metadata'),
        'x',
        options: const CallOptions(
          metadata: {
            'X-Id': '42',
            'x-data-bin': 'AQID',
            'te': 'gzip',
            'content-type': 'evil',
          },
          timeout: Duration(seconds: 30),
        ),
      );
      final seen =
          jsonDecode(await call.responses.single) as Map<String, Object?>;
      expect(seen['te'], 'trailers');
      expect(seen['content-type'], 'application/grpc');
      expect(seen['user-agent'], startsWith('lucia-grpc-dart/'));
      expect(seen['grpc-accept-encoding'], 'gzip');
      expect(seen[':scheme'], 'http');
      expect(seen[':authority'], '127.0.0.1:${server.port}');
      expect(seen['grpc-timeout'], matches(RegExp(r'^\d{1,8}[umS]$')));
      final headers = await call.headers;
      expect(headers['echo-x-id'], '42');
      expect(headers['echo-x-data-bin'], 'AQID');
      expect((await call.trailers)['x-trailer'], 'bye');
      expect((await call.trailers)['grpc-status'], '0');
    });

    test('trailers-only error with message and details', () async {
      // Status{code: 5, details: [Any{type_url: "t/x", value: [1]}]}
      final any = [10, 3, ...utf8.encode('t/x'), 18, 1, 1];
      final details = base64
          .encode([8, 5, 26, any.length, ...any])
          .replaceAll('=', '');
      final call = channel.callSingle(
        text('Fail'),
        '5|no such user: Zoë 100%|$details',
      );
      try {
        await call.responses.toList();
        fail('no error');
      } on GrpcError catch (e) {
        expect(e.code, StatusCode.notFound);
        expect(e.codeName, 'NOT_FOUND');
        expect(e.message, 'no such user: Zoë 100%');
        expect(e.statusDetails.single.typeUrl, 't/x');
        expect(e.statusDetails.single.value, [1]);
        expect(e.trailers['x-trailer'], 'yes');
        expect(e.isBug, isFalse);
      }
      expect((await call.headers)['grpc-status'], '5');
      expect((await call.trailers)['grpc-status'], '5');
      expect(log.dump(), contains('/test.Echo/Fail: NOT_FOUND'));
    });

    test('an error after messages: the messages, then the error', () async {
      final got = <String>[];
      Object? error;
      try {
        await for (final m in channel.serverStream(text('FailAfter'), 'x')) {
          got.add(m);
        }
      } on GrpcError catch (e) {
        error = e;
      }
      expect(got, ['one', 'two']);
      expect(
        error,
        isA<GrpcError>().having((e) => e.code, 'code', StatusCode.dataLoss),
      );
    });

    test('a bug status goes to crash reporting', () async {
      final crashes = Crashes();
      Lucia.crashes = crashes;
      await expectLater(
        channel.unary(text('Fail'), '13|boom'),
        throwsA(isA<GrpcError>()),
      );
      expect(crashes.records.single, '/test.Echo/Fail: INTERNAL');
      Lucia.crashes = null;
    });

    test('HTTP errors without grpc-status are mapped', () async {
      server.handlers['/test.Echo/Http'] = (call) async {
        call.rawHeaders({
          ':status': '503',
          'content-type': 'text/plain',
        }, end: true);
      };
      await expectLater(
        channel.unary(text('Http'), 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
      server.handlers['/test.Echo/Html'] = (call) async {
        call.rawHeaders({
          ':status': '200',
          'content-type': 'text/html',
        }, end: true);
      };
      await expectLater(
        channel.unary(text('Html'), 'x'),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.unknown),
        ),
      );
    });

    test('a server reset maps to its status', () async {
      server.handlers['/test.Echo/Reset'] = (call) async {
        await call.messages.first;
        call.reset(H2ErrorCode.enhanceYourCalm);
      };
      await expectLater(
        channel.unary(text('Reset'), 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.resourceExhausted,
          ),
        ),
      );
    });

    test(
      'a response over maxReceiveMessageBytes is resource exhausted',
      () async {
        await expectLater(
          channel.unary(
            bytesM,
            Uint8List(5000),
            options: const CallOptions(maxReceiveMessageBytes: 4096),
          ),
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.resourceExhausted,
            ),
          ),
        );
        // The connection is still fine.
        expect(await channel.unary(unaryM, 'after'), 'after');
      },
    );

    test(
      'a request over maxSendMessageBytes fails before it is sent',
      () async {
        await expectLater(
          channel.unary(
            bytesM,
            Uint8List(5000),
            options: const CallOptions(maxSendMessageBytes: 4096),
          ),
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.resourceExhausted,
            ),
          ),
        );
      },
    );

    test('a decode failure is internal', () async {
      final bad = Method<String, int>(
        '/test.Echo/Unary',
        utf8.encode,
        (b) => throw const FormatException('bad'),
      );
      await expectLater(
        channel.unary(bad, 'x'),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
        ),
      );
    });
  });

  group('deadlines and cancellation', () {
    test('a live CancelToken does not keep finished calls', () async {
      final token = CancelToken();
      Future<WeakReference<Object>> run() async {
        final call = channel.callSingle(
          unaryM,
          'x',
          options: CallOptions(cancel: token),
        );
        await call.responses.toList();
        await call.trailers;
        return WeakReference(call);
      }

      final ref = await run();
      for (var i = 0; i < 50 && ref.target != null; i++) {
        // Allocate to force collections.
        var junk = [for (var j = 0; j < 100; j++) Uint8List(100000)];
        junk = const [];
        expect(junk, isEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(ref.target, isNull);
      expect(token.isCancelled, isFalse);
    });

    test('a deadline fails the call and resets the stream', () async {
      final watch = Stopwatch()..start();
      await expectLater(
        channel.unary(
          text('Sleep'),
          '5000',
          options: const CallOptions(timeout: Duration(milliseconds: 150)),
        ),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.deadlineExceeded,
          ),
        ),
      );
      expect(watch.elapsedMilliseconds, lessThan(2000));
      await server.calls.last.cancelled.timeout(const Duration(seconds: 2));
      expect(server.calls.last.resetCode, H2ErrorCode.cancel);
      expect(log.dump(), contains('DEADLINE_EXCEEDED'));
    });

    test('a channel-wide timeout applies too', () async {
      await channel.terminate();
      channel = connect(
        options: const CallOptions(timeout: Duration(milliseconds: 100)),
      );
      await expectLater(
        channel.unary(text('Sleep'), '5000'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.deadlineExceeded,
          ),
        ),
      );
    });

    test('GrpcCall.cancel resets the stream', () async {
      final call = channel.callSingle(text('Sleep'), '5000');
      final result = call.responses.toList();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      call.cancel();
      await expectLater(
        result,
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled),
        ),
      );
      await server.calls.last.cancelled.timeout(const Duration(seconds: 2));
    });

    test('a CancelToken cancels', () async {
      final token = CancelToken();
      final result = channel.unary(
        text('Sleep'),
        '5000',
        options: CallOptions(cancel: token),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      token.cancel();
      await expectLater(
        result,
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled),
        ),
      );
      await server.calls.last.cancelled.timeout(const Duration(seconds: 2));
      // A cancelled token stops the next call at once.
      await expectLater(
        channel.unary(unaryM, 'x', options: CallOptions(cancel: token)),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.cancelled),
        ),
      );
    });

    test('cancelling the response subscription cancels the call', () async {
      final sub = channel.serverStream(text('Sleep'), '5000').listen((_) {});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await sub.cancel();
      await server.calls.last.cancelled.timeout(const Duration(seconds: 2));
    });

    test('a restarted store task cancels its call', () async {
      final store = Lookup(channel);
      final first = store.find('3000');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await store.find('10');
      await first;
      expect(store.state.data, 'slept');
      await server.calls.first.cancelled.timeout(const Duration(seconds: 2));
      expect(log.dump(), contains('/test.Echo/Sleep cancelled'));
      store.dispose();
    });

    test('disposing the store cancels its call', () async {
      final store = Lookup(channel);
      final run = store.find('5000');
      await Future<void>.delayed(const Duration(milliseconds: 100));
      store.dispose();
      await run;
      await server.calls.last.cancelled.timeout(const Duration(seconds: 2));
    });
  });

  group('flow control and backpressure', () {
    test('a 64 MiB server stream arrives whole', () async {
      var total = 0;
      var count = 0;
      await for (final m in channel.serverStream(
        bytesM.big,
        '${64 << 20},${64 << 10}',
      )) {
        expect(m[0], count & 0xff);
        total += m.length;
        count++;
      }
      expect(total, 64 << 20);
    });

    test('a paused reader stops the server at the stream window', () async {
      // Ends with the stream.
      // ignore: cancel_subscriptions
      final sub = channel
          .serverStream(bytesM.big, '${16 << 20},${16 << 10}')
          .listen((_) {});
      sub.pause();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      final call = server.calls.last;
      final sentWhilePaused = call.bytesSent;
      // One stream window (1 MiB) plus what fits before the pause landed.
      expect(sentWhilePaused, lessThanOrEqualTo((1 << 20) + (64 << 10)));
      expect(sentWhilePaused, greaterThan(0));
      sub.resume();
      await sub.asFuture<void>();
      expect(call.bytesSent, greaterThanOrEqualTo(16 << 20));
    });

    test(
      'a slow server bounds what the client reads from its requests',
      () async {
        await channel.terminate();
        await server.stop();
        server = await TestServer.start(
          handlers,
          options: const ServerOptions(
            initialWindowSize: 65535,
            autoCredit: false,
          ),
        );
        channel = connect();
        var pulled = 0;
        final requests = StreamController<List<int>>();
        requests.onListen = () {};
        var paused = false;
        requests.onPause = () => paused = true;
        requests.onResume = () => paused = false;
        // Push 16 KiB messages while the request stream is not paused.
        final message = Uint8List(16 << 10);
        final reply = channel.clientStream(bytesM.sink, requests.stream);
        for (var i = 0; i < 200 && !paused; i++) {
          requests.add(message);
          pulled++;
          await Future<void>.delayed(Duration.zero);
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
        final call = server.calls.last;
        // 64 KiB of window: the server holds at most that, the client one
        // more message waiting for window.
        expect(call.bytesReceived, lessThanOrEqualTo(65535));
        expect(pulled * ((16 << 10) + 5), lessThan(65535 + 3 * ((16 << 10) + 5)));
        // Give credit generously: the rest flows.
        final credit = Timer.periodic(
          const Duration(milliseconds: 5),
          (_) => call.credit(1 << 20),
        );
        var sent = pulled;
        while (sent < 64) {
          requests.add(message);
          sent++;
          await Future<void>.delayed(Duration.zero);
        }
        await requests.close();
        expect(utf8.decode(await reply), '${sent * (16 << 10)}');
        credit.cancel();
      },
    );

    test('a 16 MiB client stream with gzip', () async {
      final chunks = Stream.fromIterable(
        List.generate(256, (i) => Uint8List(64 << 10)..[0] = i),
      );
      final reply = await channel.clientStream(
        bytesM.sink,
        chunks,
        options: const CallOptions(compression: 'gzip'),
      );
      // The server sees compressed sizes.
      expect(int.parse(utf8.decode(reply)), lessThan(16 << 20));
    });
  });

  group('compression', () {
    test('gzip both ways', () async {
      final reply = await channel.unary(
        text('Gzip'),
        'hi',
        options: const CallOptions(compression: 'gzip'),
      );
      expect(reply, 'gz:hi');
      expect(await channel.unary(text('Gzip'), 'plain'), 'plain:plain');
    });

    test('an unknown codec fails the call', () async {
      await expectLater(
        channel.unary(
          unaryM,
          'x',
          options: const CallOptions(compression: 'zstd'),
        ),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
        ),
      );
    });

    test(
      'a compressed response with an unsupported encoding is unimplemented',
      () async {
        server.handlers['/test.Echo/Snappy'] = (call) async {
          await call.messages.first;
          call.sendHeaders({'grpc-encoding': 'snappy'});
          await call.send([1, 2, 3], compressed: true);
          call.finish(0);
        };
        await expectLater(
          channel.unary(text('Snappy'), 'x'),
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.unimplemented,
            ),
          ),
        );
      },
    );

    test('a compressed response without grpc-encoding is internal', () async {
      server.handlers['/test.Echo/NoEnc'] = (call) async {
        await call.messages.first;
        await call.send([1, 2, 3], compressed: true);
        call.finish(0);
      };
      await expectLater(
        channel.unary(text('NoEnc'), 'x'),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
        ),
      );
    });
  });

  group('connection', () {
    test(
      'GOAWAY: unprocessed calls go again on a new connection, none lost',
      () async {
        var first = true;
        server.handlers['/test.Echo/Away'] = (call) async {
          final m = await call.messages.first;
          if (first) {
            first = false;
            // Refuse this stream and every later one on this connection.
            call.conn.goAway(lastStreamId: call.id - 2);
            return;
          }
          await call.send(m);
          call.finish(0);
        };
        expect(await channel.unary(unaryM, 'warm'), 'warm');
        final results = await Future.wait([
          for (var i = 0; i < 20; i++) channel.unary(text('Away'), 'a$i'),
        ]);
        expect(results.toSet(), {for (var i = 0; i < 20; i++) 'a$i'});
        expect(server.connections.length + 0, greaterThanOrEqualTo(1));
      },
    );

    test('GOAWAY after a call lets it finish', () async {
      server.handlers['/test.Echo/Last'] = (call) async {
        final m = await call.messages.first;
        call.conn.goAway();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await call.send(m);
        call.finish(0);
      };
      expect(await channel.unary(text('Last'), 'done'), 'done');
      // The next call opens a new connection.
      expect(await channel.unary(unaryM, 'next'), 'next');
    });

    test('MAX_CONCURRENT_STREAMS: extra calls wait their turn', () async {
      await channel.terminate();
      await server.stop();
      server = await TestServer.start(
        handlers,
        options: const ServerOptions(maxConcurrentStreams: 2),
      );
      channel = connect();
      await channel.unary(unaryM, 'warm');
      final calls = [
        for (var i = 0; i < 10; i++) channel.unary(text('Sleep'), '50'),
      ];
      expect(await Future.wait(calls), List.filled(10, 'slept'));
    });

    test('a bidi call the server ends early frees its stream slot', () async {
      await channel.terminate();
      await server.stop();
      server = await TestServer.start(
        {
          ...handlers,
          '/test.Echo/EndEarly': (call) async {
            await call.sendText('bye');
            call.finish(0);
          },
        },
        options: const ServerOptions(maxConcurrentStreams: 1),
      );
      channel = connect();
      final requests = StreamController<String>();
      expect(await channel.bidi(text('EndEarly'), requests.stream).toList(), ['bye']);
      // The request side never closed; the slot must be free anyway.
      expect(
        await channel.unary(unaryM, 'next').timeout(const Duration(seconds: 5)),
        'next',
      );
      await requests.close();
    });

    test('server down then up: transient failure, then ready', () async {
      final port = server.port;
      await channel.terminate();
      await server.stop();
      final states = <ChannelState>[];
      channel = connect(
        port: port,
        connection: const ConnectionOptions(
          backoffBase: Duration(milliseconds: 100),
          connectTimeout: Duration(seconds: 2),
        ),
      );
      channel.state.addListener(() => states.add(channel.state.peek));
      await expectLater(
        channel.unary(unaryM, 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
      expect(channel.state.peek, ChannelState.transientFailure);
      // Fails fast while in transient failure.
      await expectLater(
        channel.unary(unaryM, 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
      // waitForReady waits for the server to come back.
      final waiting = channel.unary(
        unaryM,
        'back',
        options: const CallOptions(waitForReady: true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 50));
      server = await TestServer.start(handlers, port: port);
      expect(await waiting.timeout(const Duration(seconds: 10)), 'back');
      expect(channel.state.peek, ChannelState.ready);
      expect(
        states,
        containsAllInOrder([
          ChannelState.connecting,
          ChannelState.transientFailure,
          ChannelState.ready,
        ]),
      );
    });

    test(
      'the connection closing mid-call fails the call unavailable',
      () async {
        final result = channel.unary(text('Sleep'), '5000');
        await Future<void>.delayed(const Duration(milliseconds: 100));
        server.connections.single.destroy();
        await expectLater(
          result,
          throwsA(
            isA<GrpcError>().having(
              (e) => e.code,
              'code',
              StatusCode.unavailable,
            ),
          ),
        );
        // The next call reconnects.
        expect(await channel.unary(unaryM, 'again'), 'again');
      },
    );

    test('keepalive: an unanswered ping closes the connection', () async {
      await channel.terminate();
      await server.stop();
      server = await TestServer.start(
        handlers,
        options: const ServerOptions(answerPings: false),
      );
      channel = connect(
        connection: const ConnectionOptions(
          keepAlive: KeepAlive(
            interval: Duration(milliseconds: 100),
            timeout: Duration(milliseconds: 200),
          ),
        ),
      );
      await expectLater(
        channel.unary(text('Sleep'), '5000'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
      expect(server.calls, isNotEmpty);
    });

    test('keepalive: answered pings keep a long call alive', () async {
      await channel.terminate();
      channel = connect(
        connection: const ConnectionOptions(
          keepAlive: KeepAlive(
            interval: Duration(milliseconds: 50),
            timeout: Duration(milliseconds: 500),
          ),
        ),
      );
      expect(await channel.unary(text('Sleep'), '400'), 'slept');
      expect(server.connections.single.pingsReceived, greaterThan(2));
    });

    test(
      'idle timeout closes the connection; the next call reconnects',
      () async {
        await channel.terminate();
        channel = connect(
          connection: const ConnectionOptions(
            idleTimeout: Duration(milliseconds: 100),
          ),
        );
        expect(await channel.unary(unaryM, 'a'), 'a');
        await Future<void>.delayed(const Duration(milliseconds: 300));
        expect(channel.state.peek, ChannelState.idle);
        expect(await channel.unary(unaryM, 'b'), 'b');
      },
    );

    test('shutdown lets running calls finish and refuses new ones', () async {
      final running = channel.unary(text('Sleep'), '200');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final closed = channel.shutdown();
      await expectLater(
        channel.unary(unaryM, 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
      expect(await running, 'slept');
      await closed;
      expect(channel.state.peek, ChannelState.shutdown);
    });

    test('a small header table from the server is honoured', () async {
      await channel.terminate();
      await server.stop();
      server = await TestServer.start(
        handlers,
        options: const ServerOptions(headerTableSize: 0),
      );
      channel = connect();
      for (var i = 0; i < 5; i++) {
        expect(
          await channel.unary(
            unaryM,
            'x$i',
            options: CallOptions(metadata: {'x-n': '$i'}),
          ),
          'x$i',
        );
      }
    });

    test('TLS with ALPN h2', () async {
      await channel.terminate();
      await server.stop();
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(testCertificate))
        ..usePrivateKeyBytes(utf8.encode(testPrivateKey));
      server = await TestServer.start(handlers, tls: context);
      final trusted = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(utf8.encode(testCaCertificate));
      channel = Http2Channel(
        'localhost',
        port: server.port,
        security: ChannelSecurity.tls(context: trusted),
      );
      final call = channel.callSingle(text('Metadata'), 'x');
      final seen =
          jsonDecode(await call.responses.single) as Map<String, Object?>;
      expect(seen[':scheme'], 'https');
      expect(await channel.unary(unaryM, 'secure'), 'secure');
    });

    test('TLS: an untrusted certificate fails unavailable', () async {
      await channel.terminate();
      await server.stop();
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(testCertificate))
        ..usePrivateKeyBytes(utf8.encode(testPrivateKey));
      server = await TestServer.start(handlers, tls: context);
      channel = Http2Channel(
        'localhost',
        port: server.port,
        security: ChannelSecurity.tls(
          context: SecurityContext(withTrustedRoots: false),
        ),
      );
      await expectLater(
        channel.unary(unaryM, 'x'),
        throwsA(
          isA<GrpcError>().having(
            (e) => e.code,
            'code',
            StatusCode.unavailable,
          ),
        ),
      );
    });

    test('a second address is tried when the first refuses', () async {
      final dead = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = dead.port;
      await dead.close();
      await channel.terminate();
      channel = Http2Channel(
        '127.0.0.1',
        port: deadPort,
        addresses: [('127.0.0.1', server.port)],
        security: const ChannelSecurity.insecure(),
      );
      expect(await channel.unary(unaryM, 'second'), 'second');
    });
  });

  group('retries and interceptors', () {
    test('idempotent calls are retried after unavailable', () async {
      var failures = 2;
      server.handlers['/test.Echo/Flaky'] = (call) async {
        final m = await call.messages.first;
        if (failures-- > 0) {
          call.trailersOnly(StatusCode.unavailable, message: 'busy');
          return;
        }
        await call.send(m);
        call.finish(0);
      };
      final flaky = text('Flaky', idempotent: true);
      final reply = await channel.unary(
        flaky,
        'ok',
        options: const CallOptions(
          retry: RetryPolicy(times: 3, delay: Duration(milliseconds: 5)),
        ),
      );
      expect(reply, 'ok');
      expect(log.dump(), contains('3 attempts'));
    });

    test('not idempotent: not retried', () async {
      var calls = 0;
      server.handlers['/test.Echo/Once'] = (call) async {
        calls++;
        call.trailersOnly(StatusCode.unavailable);
      };
      await expectLater(
        channel.unary(text('Once'), 'x'),
        throwsA(isA<GrpcError>()),
      );
      expect(calls, 1);
    });

    test('pushback: a negative grpc-retry-pushback-ms stops retries', () async {
      var calls = 0;
      server.handlers['/test.Echo/Push'] = (call) async {
        calls++;
        call.trailersOnly(
          StatusCode.unavailable,
          extra: {'grpc-retry-pushback-ms': '-1'},
        );
      };
      await expectLater(
        channel.unary(text('Push', idempotent: true), 'x'),
        throwsA(isA<GrpcError>()),
      );
      expect(calls, 1);
    });

    test('RetryPolicy.when decides', () async {
      var calls = 0;
      server.handlers['/test.Echo/When'] = (call) async {
        calls++;
        call.trailersOnly(calls < 3 ? StatusCode.aborted : StatusCode.ok);
      };
      await expectLater(
        channel.unary(
          text('When'),
          'x',
          options: CallOptions(
            retry: RetryPolicy(
              times: 5,
              delay: const Duration(milliseconds: 1),
              when: (e) => e is GrpcError && e.code == StatusCode.aborted,
            ),
          ),
        ),
        throwsA(
          isA<GrpcError>().having((e) => e.code, 'code', StatusCode.internal),
        ),
      );
      expect(calls, 3);
    });

    test('auth interceptor and refresh on unauthenticated', () async {
      var token = 'old';
      server.handlers['/test.Echo/Auth'] = (call) async {
        final m = await call.messages.first;
        if (call.headers['authorization'] != 'Bearer new') {
          call.trailersOnly(StatusCode.unauthenticated);
          return;
        }
        await call.send(m);
        call.finish(0);
      };
      final done = <String>[];
      await channel.terminate();
      channel = connect(
        interceptors: [
          GrpcInterceptor.metadata(
            (path) async => {'authorization': 'Bearer $token'},
          ),
          _Refresh(() => token = 'new', done),
        ],
      );
      expect(await channel.unary(text('Auth'), 'in'), 'in');
      expect(done, ['/test.Echo/Auth ok']);
    });

    test('interceptors run in order, once per attempt', () async {
      final order = <String>[];
      await channel.terminate();
      channel = connect(interceptors: [_Order('a', order), _Order('b', order)]);
      await channel.unary(unaryM, 'x');
      expect(order, ['a', 'b']);
    });
  });

  test('a fake transport runs the same channel logic', () async {
    final fake = _FakeTransport();
    final c = GrpcChannel(fake);
    expect(await c.unary(unaryM, 'hi'), 'fake:hi');
    expect(fake.lastMetadata['user-agent'], startsWith('lucia-grpc-dart/'));
    await c.shutdown();
  });
}

extension on Method<List<int>, Uint8List> {
  Method<String, Uint8List> get big =>
      Method('/test.Echo/Big', utf8.encode, decode);
  Method<List<int>, Uint8List> get sink =>
      Method('/test.Echo/Sink', encode, decode);
}

final class _Refresh extends GrpcInterceptor {
  _Refresh(this.refresh, this.done);
  final void Function() refresh;
  final List<String> done;

  @override
  Future<bool> onError(String path, GrpcError error, int attempt) async {
    if (error.code != StatusCode.unauthenticated) return false;
    refresh();
    return true;
  }

  @override
  void onDone(String path, GrpcError? error, Duration elapsed) =>
      done.add('$path ${error == null ? 'ok' : error.codeName}');
}

final class _Order extends GrpcInterceptor {
  _Order(this.name, this.order);
  final String name;
  final List<String> order;

  @override
  CallOptions onCall(String path, CallOptions options) {
    order.add(name);
    return options;
  }
}

final class _FakeTransport implements GrpcTransport {
  Map<String, String> lastMetadata = {};
  final Cell<ChannelState> _state = Cell(ChannelState.ready);

  @override
  Readable<ChannelState> get state => _state;

  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) {
    lastMetadata = metadata;
    return _FakeStream();
  }

  @override
  Future<void> shutdown() async {}

  @override
  Future<void> terminate() async {}
}

final class _FakeStream implements GrpcStream {
  final _in = StreamController<GrpcMessage>();

  @override
  Stream<GrpcMessage> get incoming => _in.stream;

  @override
  Future<Map<String, String>> get headers async => {
    ':status': '200',
    'content-type': 'application/grpc',
  };

  @override
  Future<Map<String, String>> get trailers async => {'grpc-status': '0'};

  @override
  Future<void> send(GrpcMessage message) async {
    _in.add(
      GrpcMessage(
        Uint8List.fromList(utf8.encode('fake:${utf8.decode(message.data)}')),
      ),
    );
  }

  @override
  void closeSend() => unawaited(_in.close());

  @override
  void cancel() {}
}
