// An independent review of the HTTP engine on RawSocket / RawSecureSocket
// (engine_io.dart, wire_io.dart) and of the streaming JSON array reader
// (json_fast.dart): TLS, read and write paths at every byte boundary,
// socket and connection lifecycle, and parity with dart:convert.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/src/json_fast.dart';
import 'engine_client_shim.dart';

import 'tls_test_cert.dart';

/// A raw server: [onRequest] gets each request (index on its connection,
/// head, body) and the socket. Counts connections and the ones that
/// closed, so a test sees every socket the client leaves open.
class Srv {
  Srv({this.secure = false});

  final bool secure;
  late final Stream<Socket> _sockets;
  late final Future<void> Function() _close;
  late final int port;
  int connections = 0;
  int closed = 0;
  final List<String> heads = [];

  late Future<void> Function(int index, String head, Socket socket) onRequest;

  String get base => '${secure ? 'https' : 'http'}://127.0.0.1:$port';

  static SecurityContext get serverContext => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(testCertificate))
    ..usePrivateKeyBytes(utf8.encode(testPrivateKey));

  Future<void> start() async {
    if (secure) {
      final s = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        0,
        serverContext,
      );
      port = s.port;
      _sockets = s;
      _close = s.close;
    } else {
      final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      port = s.port;
      _sockets = s;
      _close = s.close;
    }
    _sockets.listen((socket) {
      connections++;
      var index = 0;
      final buf = <int>[];
      var busy = Future<void>.value();
      var done = false;
      void end() {
        if (done) return;
        done = true;
        closed++;
        socket.destroy();
      }

      socket.listen(
        (data) {
          buf.addAll(data);
          while (true) {
            final text = latin1.decode(buf);
            final at = text.indexOf('\r\n\r\n');
            if (at < 0) return;
            final head = text.substring(0, at);
            final m = RegExp(
              r'content-length: (\d+)',
              caseSensitive: false,
            ).firstMatch(head);
            final length = m == null ? 0 : int.parse(m[1]!);
            if (buf.length < at + 4 + length) return;
            buf.removeRange(0, at + 4 + length);
            heads.add(head);
            final i = index++;
            busy = busy
                .then((_) => onRequest(i, head, socket))
                .catchError((Object _) {});
          }
        },
        onDone: end,
        onError: (Object _) => end(),
      );
    }, onError: (Object _) {});
  }

  Future<void> stop() => _close();
}

String ok(String body, [String extra = '']) =>
    'HTTP/1.1 200 OK\r\ncontent-length: ${utf8.encode(body).length}\r\n'
    'content-type: application/json\r\n$extra\r\n$body';

Future<void> until(bool Function() ok, [String what = 'condition']) async {
  for (var i = 0; i < 300; i++) {
    if (ok()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out waiting for $what');
}

SecurityContext get trusted =>
    SecurityContext(withTrustedRoots: false)
      ..setTrustedCertificatesBytes(utf8.encode(testCaCertificate));

TransportRequest get(String url, {Future<void>? abort}) => TransportRequest(
  method: 'GET',
  url: Uri.parse(url),
  headers: const {},
  abort: abort ?? Completer<void>().future,
);

Future<String> text(Stream<List<int>> body) => utf8.decodeStream(body);

void main() {
  setUp(() => Lucia.logger = Logger(level: LogLevel.off));

  group('lifecycle', () {
    late Srv server;
    setUp(() async {
      server = Srv();
      await server.start();
    });
    tearDown(() => server.stop());

    test('a body paused by its listener on its last bytes, then cancelled, '
        'does not leave the pooled connection paused', () async {
      // The head comes first, the body once the listener is there, so the
      // listener's pause (await for pauses on every element) happens while
      // the engine is delivering the last bytes.
      server.onRequest = (_, _, s) async {
        s.write(
          'HTTP/1.1 200 OK\r\ncontent-length: 5\r\n'
          'content-type: text/plain\r\n\r\n',
        );
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 30));
        s.write('hello');
      };
      final t = engineTransport();
      final first = await t.send(get('${server.base}/a'));
      await for (final chunk in first.body) {
        expect(utf8.decode(chunk), 'hello');
        break;
      }
      final second = await t
          .send(get('${server.base}/b'))
          .timeout(const Duration(seconds: 3));
      expect(
        await text(second.body).timeout(const Duration(seconds: 3)),
        'hello',
      );
      expect(server.connections, 1);
      t.close();
    });

    test('a listener that pauses and resumes keeps its backpressure and '
        'the connection is reused', () async {
      server.onRequest = (_, _, s) async {
        s.write(
          'HTTP/1.1 200 OK\r\ncontent-length: 10\r\n'
          'content-type: text/plain\r\n\r\n',
        );
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        s.write('01234');
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        s.write('56789');
      };
      final t = engineTransport();
      for (var round = 0; round < 3; round++) {
        final r = await t.send(get('${server.base}/p'));
        final got = StringBuffer();
        await for (final chunk in r.body) {
          await Future<void>.delayed(const Duration(milliseconds: 5));
          got.write(utf8.decode(chunk));
        }
        expect(got.toString(), '0123456789');
      }
      expect(server.connections, 1);
      t.close();
    });

    test('a body cancelled half read: its connection is closed, the next '
        'call opens a new one', () async {
      server.onRequest = (i, _, s) async {
        if (i > 0) return;
        s.write(
          'HTTP/1.1 200 OK\r\ncontent-length: 10\r\n'
          'content-type: text/plain\r\n\r\n01234',
        );
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 200));
        s.write('56789');
      };
      final t = engineTransport();
      final r = await t.send(get('${server.base}/half'));
      final sub = r.body.listen(null);
      final first = Completer<void>();
      sub.onData((_) {
        if (!first.isCompleted) first.complete();
      });
      await first.future;
      await sub.cancel();
      await until(() => server.closed == 1, 'the half-read socket closes');
      final again = await t.send(get('${server.base}/half'));
      expect(await text(again.body), '0123456789');
      expect(server.connections, 2);
      t.close();
    });

    test('no socket stays open after any failure', () async {
      final big = 'x' * (70 * 1024);
      final answers = <String, String>{
        '/status': 'HTTP/1.1 2x0 OK\r\n\r\n',
        '/head': 'HTTP/1.1 200 OK\r\nx-big: $big\r\n\r\n',
        '/length': 'HTTP/1.1 200 OK\r\ncontent-length: 1x\r\n\r\n',
        '/chunk': 'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\nzz\r\n',
        '/gzip':
            'HTTP/1.1 200 OK\r\ncontent-encoding: gzip\r\n'
            'content-length: 10\r\n\r\nnot gzip!!',
        '/short': 'HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\n{"a":',
        '/1xx': 'HTTP/1.1 100 Continue\r\n\r\n' * 11,
        '/extra': '${ok('{}')}HTTP/1.1 200 OK\r\n',
      };
      server.onRequest = (_, head, s) async {
        final path = head.split(' ')[1];
        if (path == '/hang') return;
        s.write(answers[path]);
        if (path == '/short') {
          await s.flush();
          s.destroy();
        }
      };
      final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
      for (final path in answers.keys) {
        try {
          await n.get<Object?>(path);
        } on NetError {
          // Every one of them fails, except /extra.
        }
      }
      // A timeout and a cancel while waiting for the head.
      await expectLater(
        n.send(
          NetRequest(
            'GET',
            '/hang',
            timeout: const Duration(milliseconds: 100),
          ),
        ),
        throwsA(isA<NetTimeout>()),
      );
      final token = CancelToken();
      final call = n.get<Object?>('/hang', cancel: token);
      await until(() => server.heads.length == answers.length + 2, 'sent');
      token.cancel();
      await expectLater(call, throwsA(isA<NetCancelled>()));
      await until(
        () => server.closed == server.connections,
        'every failed socket closes (${server.closed} of '
        '${server.connections})',
      );
      n.close();
    });

    test('a gzip body that is not gzip fails its listener once', () async {
      server.onRequest = (_, _, s) async => s.write(
        'HTTP/1.1 200 OK\r\ncontent-encoding: gzip\r\n'
        'content-length: 10\r\n\r\nnot gzip!!',
      );
      final t = engineTransport();
      final r = await t.send(get('${server.base}/g'));
      final errors = <Object>[];
      final done = Completer<void>();
      r.body.listen(
        null,
        onError: errors.add,
        onDone: done.complete,
        cancelOnError: false,
      );
      await done.future;
      expect(errors, hasLength(1));
      expect(errors.single, isNot(isA<SocketException>()));
      t.close();
    });
  });

  group('read paths', () {
    late Srv server;
    setUp(() async {
      server = Srv();
      await server.start();
    });
    tearDown(() => server.stop());

    // 1xx answers, chunk extensions (one with a quoted `;`), a chunk size
    // in upper case, a last chunk with an extension and trailers.
    final answer = utf8.encode(
      'HTTP/1.1 100 Continue\r\n\r\n'
      'HTTP/1.1 103 Early Hints\r\nlink: </a>; rel=preload\r\n\r\n'
      'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n'
      'content-type: application/json\r\nx-a: b\r\n\r\n'
      '5;name="v;1"\r\n{"k":\r\n'
      'B\r\n"é€😀"\r\n'
      '1;e\r\n}\r\n'
      '0;last=1\r\ntrailer-x: y\r\nTrailer-Y: z\r\n\r\n',
    );

    test('a response cut in two at every byte, on one connection', () async {
      var split = 1;
      server.onRequest = (_, _, s) async {
        s.add(answer.sublist(0, split));
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 2));
        s.add(answer.sublist(split));
      };
      final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
      for (; split < answer.length; split++) {
        final r = await n.send(NetRequest('GET', '/s'));
        expect(r.json, {'k': 'é€😀'}, reason: 'split $split');
        expect(r.headers['x-a'], 'b');
      }
      expect(server.connections, 1);
      n.close();
    });

    test('the same response one byte at a time', () async {
      server.onRequest = (_, _, s) async {
        for (var i = 0; i < answer.length; i++) {
          s.add([answer[i]]);
          await s.flush();
        }
      };
      final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
      for (var round = 0; round < 2; round++) {
        final r = await n.send(NetRequest('GET', '/d'));
        expect(r.json, {'k': 'é€😀'});
      }
      expect(server.connections, 1);
      n.close();
    });

    test(
      'a fixed-length and a close-delimited body cut at every byte',
      () async {
        const body = '{"list":[1,2,3],"s":"ü"}';
        final fixed = utf8.encode(ok(body));
        final untilClose = utf8.encode(
          'HTTP/1.1 200 OK\r\ncontent-type: application/json\r\n\r\n$body',
        );
        var bytes = fixed;
        var split = 1;
        server.onRequest = (_, _, s) async {
          s.add(bytes.sublist(0, split));
          await s.flush();
          await Future<void>.delayed(const Duration(milliseconds: 2));
          s.add(bytes.sublist(split));
          if (identical(bytes, untilClose)) {
            await s.flush();
            s.destroy();
          }
        };
        final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
        for (final b in [fixed, untilClose]) {
          bytes = b;
          for (split = 1; split < b.length; split += 3) {
            expect(
              await n.get<Object?>('/f'),
              jsonDecode(body),
              reason: 'split $split',
            );
          }
        }
        n.close();
      },
    );

    test('HEAD, 204 and 304 carrying framing headers have no body', () async {
      server.onRequest = (_, head, s) async {
        if (head.startsWith('HEAD')) {
          s.write(
            'HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n'
            'transfer-encoding: chunked\r\n\r\n',
          );
        } else if (head.contains('/204')) {
          s.write('HTTP/1.1 204 No Content\r\ncontent-length: 7\r\n\r\n');
        } else {
          s.write('HTTP/1.1 304 Not Modified\r\ncontent-length: 7\r\n\r\n');
        }
      };
      final t = engineTransport();
      for (final (method, path) in [
        ('HEAD', '/h'),
        ('GET', '/204'),
        ('GET', '/304'),
        ('HEAD', '/h'),
      ]) {
        final r = await t.send(
          TransportRequest(
            method: method,
            url: Uri.parse('${server.base}$path'),
            headers: const {},
            abort: Completer<void>().future,
          ),
        );
        expect(await r.body.isEmpty, isTrue);
      }
      expect(server.connections, 1);
      t.close();
    });

    test('a gzip body split at every byte', () async {
      final zipped = gzip.encode(utf8.encode('{"z":"${'ab' * 40}"}'));
      final bytes = [
        ...utf8.encode(
          'HTTP/1.1 200 OK\r\ncontent-encoding: gzip\r\n'
          'content-type: application/json\r\n'
          'content-length: ${zipped.length}\r\n\r\n',
        ),
        ...zipped,
      ];
      var split = 1;
      server.onRequest = (_, _, s) async {
        s.add(bytes.sublist(0, split));
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 2));
        s.add(bytes.sublist(split));
      };
      final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
      for (; split < bytes.length; split += 2) {
        expect(await n.get<Object?>('/z'), {'z': 'ab' * 40});
      }
      expect(server.connections, 1);
      n.close();
    });
  });

  group('write paths', () {
    test('a big upload is paused while the server does not read, and '
        'arrives whole', () async {
      const total = 24 * 1024 * 1024;
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final reading = Completer<void>();
      var received = 0;
      var sum = 0;
      server.listen((s) {
        // Ends with the socket.
        // ignore: cancel_subscriptions
        final sub = s.listen(null);
        sub.pause();
        final head = <int>[];
        var inBody = false;
        sub.onData((data) {
          var from = 0;
          if (!inBody) {
            head.addAll(data);
            final at = latin1.decode(head).indexOf('\r\n\r\n');
            if (at < 0) return;
            inBody = true;
            from = data.length - (head.length - at - 4);
          }
          for (var i = from; i < data.length; i++) {
            sum = (sum + data[i]) & 0xffffffff;
          }
          received += data.length - from;
          if (received == total) {
            s.write(ok('{"n":$received,"sum":$sum}'));
          }
        });
        unawaited(reading.future.then((_) => sub.resume()));
      });
      var produced = 0;
      var expectedSum = 0;
      Stream<List<int>> source() async* {
        final chunk = Uint8List(64 * 1024);
        for (var i = 0; i < chunk.length; i++) {
          chunk[i] = i * 31;
        }
        var chunkSum = 0;
        for (final b in chunk) {
          chunkSum += b;
        }
        while (produced < total) {
          produced += chunk.length;
          expectedSum = (expectedSum + chunkSum) & 0xffffffff;
          yield chunk;
        }
      }

      final t = engineTransport();
      final response = t.send(
        TransportRequest(
          method: 'POST',
          url: Uri.parse('http://127.0.0.1:${server.port}/up'),
          headers: const {'content-type': 'application/octet-stream'},
          body: source(),
          contentLength: total,
          abort: Completer<void>().future,
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final early = produced;
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // Nothing is read on the other side: the source stays paused.
      expect(produced, early);
      expect(produced, lessThan(total));
      reading.complete();
      final r = await response;
      expect(jsonDecode(await text(r.body)), {'n': total, 'sum': expectedSum});
      t.close();
      await server.close();
    });

    test('an upload stopped by a cancel cancels its source and closes the '
        'socket', () async {
      final server = Srv();
      await server.start();
      server.onRequest = (_, _, _) async {};
      var cancelled = false;
      late final StreamController<List<int>> source;
      source = StreamController<List<int>>(
        onListen: () {
          Timer.periodic(const Duration(milliseconds: 5), (timer) {
            if (cancelled) {
              timer.cancel();
              return;
            }
            source.add(Uint8List(1024));
          });
        },
        onCancel: () => cancelled = true,
      );
      final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
      final token = CancelToken();
      final call = n.send(
        NetRequest(
          'POST',
          '/up',
          files: [
            FormFile.stream('f', source.stream, 1 << 30, filename: 'f.bin'),
          ],
          cancel: token,
        ),
      );
      await until(() => server.connections == 1, 'connected');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      token.cancel();
      await expectLater(call, throwsA(isA<NetCancelled>()));
      await until(() => cancelled, 'source cancelled');
      await until(() => server.closed == 1, 'socket closed');
      n.close();
      await server.stop();
    });
  });

  group('TLS', () {
    test('a big body, a close-delimited body ended by close_notify, and '
        'keep-alive over TLS', () async {
      final server = Srv(secure: true);
      await server.start();
      final big = Uint8List(3 * 1024 * 1024 + 7);
      for (var i = 0; i < big.length; i++) {
        big[i] = i * 13;
      }
      server.onRequest = (_, head, s) async {
        if (head.contains('/big')) {
          s.write(
            'HTTP/1.1 200 OK\r\ncontent-length: ${big.length}\r\n'
            'content-type: application/octet-stream\r\n\r\n',
          );
          s.add(big);
        } else if (head.contains('/close')) {
          s.write('HTTP/1.1 200 OK\r\ncontent-type: text/plain\r\n\r\n');
          s.write('until the end');
          await s.flush();
          await s.close();
        } else {
          s.write(ok('{"tls":true}'));
        }
      };
      final t = engineTransport(context: trusted);
      for (var i = 0; i < 2; i++) {
        final r = await t.send(get('${server.base}/big'));
        final got = BytesBuilder(copy: false);
        await r.body.forEach(got.add);
        expect(got.takeBytes(), big);
      }
      expect(server.connections, 1);
      final c = await t.send(get('${server.base}/close'));
      expect(await text(c.body), 'until the end');
      final k = await t.send(get('${server.base}/k'));
      expect(await text(k.body), '{"tls":true}');
      t.close();
      await until(() => server.closed == server.connections, 'all closed');
      await server.stop();
    });

    test('a TLS body cut short fails; a big TLS upload arrives', () async {
      final https = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        Srv.serverContext,
      );
      https.listen((request) async {
        var n = 0;
        await for (final chunk in request) {
          n += chunk.length;
        }
        request.response.write('{"n":$n}');
        await request.response.close();
      });
      final t = engineTransport(context: trusted);
      const size = 8 * 1024 * 1024 + 3;
      final r = await t.send(
        TransportRequest(
          method: 'PUT',
          url: Uri.parse('https://127.0.0.1:${https.port}/up'),
          headers: const {},
          body: Stream.fromIterable([
            for (var i = 0; i < size; i += 100000)
              Uint8List(min(100000, size - i)),
          ]),
          contentLength: size,
          abort: Completer<void>().future,
        ),
      );
      expect(jsonDecode(await text(r.body)), {'n': size});
      await https.close(force: true);

      final cut = Srv(secure: true);
      await cut.start();
      cut.onRequest = (_, _, s) async {
        s.write('HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\nonly some');
        await s.flush();
        s.destroy();
      };
      final c = await t.send(get('${cut.base}/cut'));
      await expectLater(text(c.body), throwsA(anything));
      t.close();
      await cut.stop();
    });

    test('an untrusted certificate fails and its socket is closed', () async {
      final server = Srv(secure: true);
      await server.start();
      server.onRequest = (_, _, s) async => s.write(ok('{}'));
      final n = Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));
      await expectLater(n.get<Object?>('/'), throwsA(isA<NetOffline>()));
      // The server side never sees a request; its handshake fails.
      expect(server.heads, isEmpty);
      n.close();
      await server.stop();
    });

    group('a handshake that never completes', () {
      late ServerSocket stall;
      var accepted = 0;
      var closed = 0;
      setUp(() async {
        accepted = 0;
        closed = 0;
        stall = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        stall.listen((s) {
          accepted++;
          s.listen(
            (_) {},
            onDone: () {
              closed++;
              s.destroy();
            },
            onError: (Object _) {
              closed++;
              s.destroy();
            },
          );
        });
      });
      tearDown(() => stall.close());

      test('the connect timeout covers it and closes the socket', () async {
        final n = Net(
          baseUrl: 'https://127.0.0.1:${stall.port}',
          transport: HttpTransport(
            connectTimeout: const Duration(milliseconds: 200),
          ),
          retry: const RetryPolicy(times: 0),
        );
        await expectLater(n.get<Object?>('/'), throwsA(isA<NetOffline>()));
        expect(accepted, 1);
        await until(() => closed == 1, 'the stalled socket is closed');
        n.close();
      });

      test('a cancel stops it and closes the socket', () async {
        final n = Net(
          baseUrl: 'https://127.0.0.1:${stall.port}',
          retry: const RetryPolicy(times: 0),
        );
        final token = CancelToken();
        final call = n.get<Object?>('/', cancel: token);
        await until(() => accepted == 1, 'connected');
        token.cancel();
        await expectLater(call, throwsA(isA<NetCancelled>()));
        await until(() => closed == 1, 'the stalled socket is closed');
        n.close();
      });
    });
  });

  group('JSON array reader parity with dart:convert', () {
    final sdk = utf8.decoder.fuse(const JsonDecoder());

    // What Net does with a list body (see _ListOf.finish): the elements
    // the reader gave, then the SDK's value from there (or its error).
    Object? viaReader(Uint8List bytes, Iterable<int> steps) {
      final out = <Object?>[];
      final reader = JsonElementReader(bytes.length, out.add);
      for (final end in steps) {
        reader.read(Uint8List.sublistView(bytes, 0, end));
      }
      if (reader.finish(bytes)) return out;
      final fast = bytes.isEmpty ? jsonFallback : fastJsonDecode(bytes);
      final json = identical(fast, jsonFallback)
          ? (bytes.isEmpty ? null : sdk.convert(bytes))
          : fast;
      if (reader.count == 0) return json;
      final rest = json! as List;
      expect(
        rest.length,
        greaterThanOrEqualTo(reader.count),
        reason: 'the SDK list is shorter than what the reader gave',
      );
      return [...out, ...rest.skip(reader.count)];
    }

    // Same value and same types (int against double, -0.0, key order).
    void same(Object? a, Object? b, String where) {
      if (a is double && b is double) {
        expect(a.isNegative, b.isNegative, reason: where);
        expect(a == b || (a.isNaN && b.isNaN), isTrue, reason: '$where $a $b');
        return;
      }
      if (a is Map || b is Map) {
        expect(
          a is Map<String, dynamic> && b is Map<String, dynamic>,
          isTrue,
          reason: '$where: ${a.runtimeType} vs ${b.runtimeType}',
        );
      } else if (a is List || b is List) {
        expect(
          a is List && b is List,
          isTrue,
          reason: '$where: ${a.runtimeType} vs ${b.runtimeType}',
        );
      } else {
        expect(
          a.runtimeType == b.runtimeType || (a is int && b is int),
          isTrue,
          reason: '$where: ${a.runtimeType} vs ${b.runtimeType}',
        );
      }
      if (a is Map) {
        final m = b! as Map;
        expect(a.keys.toList(), m.keys.toList(), reason: where);
        for (final k in a.keys) {
          same(a[k], m[k], '$where.$k');
        }
      } else if (a is List) {
        final l = b! as List;
        expect(a.length, l.length, reason: where);
        for (var i = 0; i < a.length; i++) {
          same(a[i], l[i], '$where[$i]');
        }
      } else {
        expect(a, b, reason: where);
      }
    }

    List<Uint8List> corpus() {
      final docs = <Object>[
        '[]',
        ' [ ] ',
        '[\n]\n',
        '[0]',
        '[-0]',
        '[-0.0]',
        '[0.0, -0.0e0, 0e-5]',
        '[1e2, 1E-2, 1.5e+3, 123.456e-7, 0.30000000000000004]',
        '[123456789012345678, -123456789012345678]',
        '[1234567890123456789, -9223372036854775808, 9223372036854775807]',
        '[9223372036854775808, 18446744073709551616, 1e400, -1e400, 1e-400]',
        '[2.2250738585072014e-308, 5e-324, 1.7976931348623157e308]',
        '[0.1, 0.000001, 1234567890.0987654321, 3.141592653589793238462]',
        '[1.0, 10.0e-1, 100000000000000000000000.0]',
        '["", "a", "\\"", "\\\\", "\\/", "\\b\\f\\n\\r\\t"]',
        '["\\u0000", "\\u001f", "\\u00e9", "\\u20AC", "\\uD83D\\uDE00"]',
        '["\\ud800", "\\udc00x", "\\uDBFF\\uDFFF"]',
        '["é", "€", "😀", "a😀b\\n", "߿ࠀ￿"]',
        '[{"a":1,"a":2,"b":{"a":[1,{"a":null}]}}]',
        '[{"key_that_is_longer_than_twenty_four":1},'
            '{"key_that_is_longer_than_twenty_four":2}]',
        '[{"Aa":1,"BB":2},{"BB":3,"Aa":4}]',
        '[true,false,null,[true],[false],[null],{}]',
        ' [ 1 , [ 2 , { "x" : [ ] } ] , "s" ] ',
        '[${'[' * 600}${']' * 600}]',
        '[${'[' * 300}1${']' * 300}, 2]',
        '[{"a":${'{"a":' * 520}1${'}' * 520}}]',
        // Not a list, or not JSON.
        '{}',
        '{"a":[1]}',
        '1',
        '"s"',
        'null',
        '',
        '   ',
        '[1,]',
        '[,1]',
        '[1 2]',
        '[01]',
        '[1.]',
        '[.5]',
        '[+1]',
        '[-]',
        '[1e]',
        '[1e+]',
        '[NaN]',
        '[Infinity]',
        '[tru]',
        '[nul]',
        '["abc]',
        '["a\tb"]',
        '["\\x"]',
        '["\\u12G4"]',
        '["\\u12"]',
        '[1] x',
        '[1]]',
        '[1][2]',
        '[{"a" 1}]',
        '[{"a":1,}]',
        '[{1:2}]',
        '[\'a\']',
        '[1, 2, {"ok": true}, broken]',
        <int>[0x5b, 0x22, 0xc0, 0x80, 0x22, 0x5d],
        <int>[0x5b, 0x22, 0xed, 0xa0, 0x80, 0x22, 0x5d],
        <int>[0x5b, 0x22, 0xf5, 0x80, 0x80, 0x80, 0x22, 0x5d],
        <int>[0x5b, 0x22, 0xe2, 0x82, 0x22, 0x5d],
        <int>[0x5b, 0x22, 0xff, 0x22, 0x5d],
        <int>[0xef, 0xbb, 0xbf, 0x5b, 0x31, 0x5d],
        <int>[0x5b, 0x22, 0xef, 0xbb, 0xbf, 0x22, 0x5d],
        <int>[0x5b, 0x31, 0x5d, 0x00],
      ];
      final out = [
        for (final d in docs)
          d is String ? utf8.encode(d) : Uint8List.fromList(d as List<int>),
      ];
      // Random documents, with random white space.
      final random = Random(42);
      Object? value(int depth) {
        switch (random.nextInt(depth > 4 ? 6 : 8)) {
          case 0:
            return null;
          case 1:
            return random.nextBool();
          case 2:
            return random.nextInt(1 << 32) - (1 << 31);
          case 3:
            return (random.nextDouble() - 0.5) *
                pow(10, random.nextInt(40) - 20);
          case 4:
          case 5:
            const pool = 'ab"\\/\n\t\u0001é€😀  x';
            return String.fromCharCodes(
              List.generate(
                random.nextInt(8),
                (_) => pool.runes.elementAt(random.nextInt(pool.runes.length)),
              ).expand(
                (r) => r > 0xffff
                    ? [0xd800 | ((r - 0x10000) >> 10), 0xdc00 | (r & 0x3ff)]
                    : [r],
              ),
            );
          case 6:
            return [
              for (var i = random.nextInt(4); i > 0; i--) value(depth + 1),
            ];
          default:
            return {
              for (var i = random.nextInt(4); i > 0; i--)
                'k${random.nextInt(6)}': value(depth + 1),
            };
        }
      }

      for (var n = 0; n < 150; n++) {
        final list = [for (var i = random.nextInt(6); i > 0; i--) value(0)];
        var s = jsonEncode(list);
        if (n.isOdd) {
          final b = StringBuffer();
          var inString = false;
          for (var i = 0; i < s.length; i++) {
            final c = s[i];
            if (c == '"' && (i == 0 || s[i - 1] != '\\')) inString = !inString;
            b.write(c);
            if (!inString && random.nextInt(3) == 0) {
              b.write(const [' ', '\n', '\t', '\r\n'][random.nextInt(4)]);
            }
          }
          s = b.toString();
        }
        out.add(utf8.encode(s));
      }
      return out;
    }

    test('fastJsonDecode: the SDK value, or the fallback', () {
      for (final bytes in corpus()) {
        final where = utf8.decode(bytes, allowMalformed: true);
        Object? expected;
        Object? sdkError;
        try {
          expected = sdk.convert(bytes);
        } catch (e) {
          sdkError = e;
        }
        final fast = fastJsonDecode(bytes);
        if (identical(fast, jsonFallback)) continue;
        expect(
          sdkError,
          isNull,
          reason: 'fast took what the SDK refuses: $where',
        );
        same(fast, expected, where);
      }
    });

    test('every split, every drip: the SDK value or its error', () {
      for (final bytes in corpus()) {
        final where = utf8.decode(bytes, allowMalformed: true);
        Object? expected;
        Object? sdkError;
        try {
          expected = bytes.isEmpty ? null : sdk.convert(bytes);
        } catch (e) {
          sdkError = e;
        }
        void check(Iterable<int> steps, String how) {
          Object? got;
          Object? error;
          try {
            got = viaReader(bytes, steps);
          } catch (e) {
            error = e;
          }
          if (sdkError != null) {
            expect(error, isNotNull, reason: '$how: no error for $where');
            expect(error.runtimeType, sdkError.runtimeType, reason: where);
            expect('$error', '$sdkError', reason: '$how $where');
          } else {
            expect(error, isNull, reason: '$how: $error for $where');
            same(got, expected, '$how $where');
          }
        }

        check(const [], 'whole');
        check([for (var i = 1; i <= bytes.length; i++) i], 'drip');
        for (var k = 1; k < bytes.length; k++) {
          check([k], 'split $k');
        }
      }
    });

    test('numbers and strings that end exactly where the bytes end', () {
      // A number at the end of what has arrived may go on.
      final got = <Object?>[];
      final reader = JsonElementReader(32, got.add);
      final full = utf8.encode('[12, 3.5e1, "a\\u00e9", -7]');
      for (final end in [3, 4, 9, 10, 18, 19, 21, 22, 24, 25]) {
        reader.read(Uint8List.sublistView(full, 0, end));
      }
      expect(reader.finish(full), isTrue);
      same(got, [12, 35.0, 'aé', -7], 'parts');
    });
  });
}
