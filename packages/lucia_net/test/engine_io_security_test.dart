// Security fixes in Lucia's own HTTP/1.1 client (engine_io.dart): request
// framing, response parsing limits, upload/pool handling and redirects,
// each against a scripted localhost server.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_net/src/engine_io.dart';

import 'tls_test_cert.dart';

/// A raw server that keeps every byte each connection sent and calls
/// [onData] with the socket, the text so far and the connection index.
class Raw {
  Raw(this.onData);

  final FutureOr<void> Function(Socket socket, String soFar, int conn) onData;
  late ServerSocket _server;
  final List<StringBuffer> logs = [];
  final List<bool> closed = [];

  int get port => _server.port;
  Uri url([String path = '/']) => Uri.parse('http://127.0.0.1:$port$path');
  String log(int conn) => logs[conn].toString();

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((socket) {
      final id = logs.length;
      final buf = StringBuffer();
      logs.add(buf);
      closed.add(false);
      socket.listen(
        (data) {
          buf.write(latin1.decode(data));
          onData(socket, buf.toString(), id);
        },
        onError: (Object _) => closed[id] = true,
        onDone: () {
          closed[id] = true;
          socket.destroy();
        },
      );
    });
  }

  Future<void> stop() => _server.close();
}

Future<Raw> serve(
  FutureOr<void> Function(Socket socket, String soFar, int conn) onData,
) async {
  final raw = Raw(onData);
  await raw.start();
  return raw;
}

/// Answers each complete request head (no request body expected) with
/// [answer].
Future<Raw> answering(String Function(int index) answer) async {
  final seen = <int, int>{};
  return serve((s, soFar, conn) {
    final heads = '\r\n\r\n'.allMatches(soFar).length;
    while ((seen[conn] ?? 0) < heads) {
      final i = seen[conn] = (seen[conn] ?? 0) + 1;
      s.write(answer(i - 1));
    }
  });
}

Future<EngineResponse> go(
  HttpEngine engine,
  String method,
  Uri url, [
  Map<String, String> headers = const {},
  Stream<List<int>>? body,
  int? length,
]) => engine.send(method, url, headers, body, length, (_) {}, (e) => e);

Future<String> text(EngineResponse r) async =>
    latin1.decode(await r.body.fold<List<int>>([], (a, b) => a..addAll(b)));

Future<void> settle([int ms = 100]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

const okBody = 'HTTP/1.1 200 OK\r\ncontent-length: 2\r\n\r\nok';

void main() {
  group('H1: request body checked against its content-length', () {
    test('a longer body fails and no extra bytes reach the server', () async {
      final server = await answering((_) => okBody);
      final engine = HttpEngine();
      final smuggle = utf8.encode(
        'AAAAGET /smuggled HTTP/1.1\r\nhost: x\r\n\r\n',
      );
      Object? error;
      try {
        final r = await go(
          engine,
          'POST',
          server.url('/a'),
          const {},
          Stream.value(smuggle),
          4,
        );
        await text(r);
      } catch (e) {
        error = e;
      }
      await settle();
      expect(error, isA<HttpException>());
      expect(server.log(0), isNot(contains('/smuggled')));
      expect(server.log(0), isNot(contains('AAAA')));
      expect(server.closed[0], isTrue);
      engine.close();
      await server.stop();
    });

    test('a shorter body fails and the connection is closed', () async {
      final server = await serve((_, _, _) {});
      final engine = HttpEngine();
      await expectLater(
        go(
          engine,
          'POST',
          server.url('/a'),
          const {},
          Stream.value(utf8.encode('ab')),
          10,
        ),
        throwsA(isA<HttpException>()),
      );
      await settle();
      expect(server.closed[0], isTrue);
      engine.close();
      await server.stop();
    });
  });

  group('H2: the engine writes its own framing', () {
    test('a caller content-length is not sent with a chunked body', () async {
      final server = await serve((s, soFar, _) {
        if (soFar.contains('0\r\n\r\n')) {
          s.write('HTTP/1.1 200 OK\r\ncontent-length: 0\r\n\r\n');
        }
      });
      final engine = HttpEngine();
      final r = await go(engine, 'POST', server.url('/b'), {
        'Content-Length': '3',
      }, Stream.value([65, 66, 67]));
      await text(r);
      final head = server.log(0).split('\r\n\r\n').first.toLowerCase();
      expect(head, isNot(contains('content-length')));
      expect(head, contains('transfer-encoding: chunked'));
      engine.close();
      await server.stop();
    });

    test('a caller content-length does not override the real one', () async {
      final server = await serve((s, soFar, _) {
        if (soFar.endsWith('ABC')) s.write(okBody);
      });
      final engine = HttpEngine();
      final r = await go(
        engine,
        'POST',
        server.url('/b'),
        {'content-length': '999'},
        Stream.value([65, 66, 67]),
        3,
      );
      expect(await text(r), 'ok');
      final head = server.log(0).split('\r\n\r\n').first.toLowerCase();
      expect('content-length'.allMatches(head).length, 1);
      expect(head, contains('content-length: 3'));
      engine.close();
      await server.stop();
    });

    test('no caller content-length on a request without a body', () async {
      final server = await answering((_) => okBody);
      final engine = HttpEngine();
      final r = await go(engine, 'GET', server.url('/'), {
        'content-length': '5',
      });
      expect(await text(r), 'ok');
      expect(server.log(0).toLowerCase(), isNot(contains('content-length')));
      engine.close();
      await server.stop();
    });
  });

  group('H3: chunk-size and trailer lines are bounded', () {
    test('an endless chunk extension fails early', () async {
      var sent = 0;
      final server = await serve((s, soFar, _) async {
        if (!soFar.endsWith('\r\n\r\n')) return;
        s.write('HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n1;');
        final junk = List<int>.filled(64 * 1024, 0x61);
        try {
          for (var i = 0; i < 64; i++) {
            s.add(junk);
            sent += junk.length;
            await s.flush();
          }
        } catch (_) {}
      });
      final engine = HttpEngine();
      final r = await go(engine, 'GET', server.url());
      await expectLater(text(r), throwsA(isA<HttpException>()));
      expect(sent, lessThan(4 * 1024 * 1024));
      engine.close();
      await server.stop();
    });

    test('trailers over 64 KB fail', () async {
      final server = await serve((s, soFar, _) async {
        if (!soFar.endsWith('\r\n\r\n')) return;
        s.write('HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n0\r\n');
        final line = 'x-t: ${'a' * 1000}\r\n';
        try {
          for (var i = 0; i < 200; i++) {
            s.write(line);
          }
          await s.flush();
        } catch (_) {}
      });
      final engine = HttpEngine();
      final r = await go(engine, 'GET', server.url());
      await expectLater(text(r), throwsA(isA<HttpException>()));
      engine.close();
      await server.stop();
    });
  });

  group('M1: uploads and the pool', () {
    test('an early 413 is returned at once, stops the upload and the '
        'connection is not reused', () async {
      final server = await serve((s, soFar, conn) {
        if (conn == 0 && soFar.contains('\r\n\r\n')) {
          if (!soFar.contains('413-sent')) {
            s.write('HTTP/1.1 413 Too Big\r\ncontent-length: 0\r\n\r\n');
          }
        } else if (conn > 0 && soFar.endsWith('\r\n\r\n')) {
          s.write(okBody);
        }
      });
      final engine = HttpEngine();
      var cancelled = false;
      final upload = StreamController<List<int>>(
        onCancel: () => cancelled = true,
      );
      upload.add(utf8.encode('part1'));
      final r = await go(
        engine,
        'POST',
        server.url('/up'),
        const {},
        upload.stream,
        1000000,
      ).timeout(const Duration(seconds: 2));
      expect(r.status, 413);
      await r.body.drain<void>();
      await settle(50);
      expect(cancelled, isTrue);
      final r2 = await go(
        engine,
        'GET',
        server.url('/next'),
      ).timeout(const Duration(seconds: 2));
      expect(await text(r2), 'ok');
      expect(server.logs.length, 2);
      expect(server.log(0), isNot(contains('/next')));
      await settle(50);
      expect(server.closed[0], isTrue);
      engine.close();
      await server.stop();
    });

    test('a finished upload goes back to the pool', () async {
      final server = await serve((s, soFar, conn) {
        final parts = soFar.split('\r\n\r\n');
        if (soFar.startsWith('POST') && soFar.endsWith('x' * 100000)) {
          s.write(okBody);
        } else if (parts.length > 2 && soFar.endsWith('\r\n\r\n')) {
          s.write(okBody);
        }
      });
      final engine = HttpEngine();
      final r = await go(
        engine,
        'POST',
        server.url('/up'),
        const {},
        Stream.value(utf8.encode('x' * 100000)),
        100000,
      );
      expect(await text(r), 'ok');
      await settle(20);
      final r2 = await go(engine, 'GET', server.url('/next'));
      expect(await text(r2), 'ok');
      expect(server.logs.length, 1);
      engine.close();
      await server.stop();
    });
  });

  group('M2: redirects', () {
    test('cross-origin hop keeps only safe headers', () async {
      final target = await answering(
        (_) => 'HTTP/1.1 200 OK\r\ncontent-length: 0\r\n\r\n',
      );
      final origin = await answering(
        (_) =>
            'HTTP/1.1 302 Found\r\nlocation: http://localhost:${target.port}'
            '/x\r\ncontent-length: 0\r\n\r\n',
      );
      final engine = HttpEngine();
      final r = await go(engine, 'GET', origin.url('/r'), {
        'authorization': 'Bearer T',
        'x-api-key': 'SECRET',
        'X-Auth-Token': 'TOK',
        'cookie': 'a=b',
        'host': '127.0.0.1:${origin.port}',
        'accept': 'application/json',
        'user-agent': 'me',
      });
      await text(r);
      final seen = target.log(0).toLowerCase();
      expect(seen, isNot(contains('secret')));
      expect(seen, isNot(contains('tok')));
      expect(seen, isNot(contains('bearer')));
      expect(seen, isNot(contains('cookie')));
      expect(seen, contains('host: localhost:${target.port}'));
      expect(seen, contains('accept: application/json'));
      expect(seen, contains('user-agent: me'));
      engine.close();
      await origin.stop();
      await target.stop();
    });

    test('https to http is refused unless allowed', () async {
      final plain = await answering((_) => okBody);
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(testCertificate))
        ..usePrivateKeyBytes(utf8.encode(testPrivateKey));
      final https = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      https.listen((request) async {
        request.response
          ..statusCode = 302
          ..headers.set('location', 'http://127.0.0.1:${plain.port}/');
        await request.response.close();
      });
      final trusted = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(utf8.encode(testCaCertificate));
      final url = Uri.parse('https://127.0.0.1:${https.port}/');
      final strict = HttpEngine(context: trusted);
      await expectLater(go(strict, 'GET', url), throwsA(isA<HttpException>()));
      expect(plain.logs, isEmpty);
      final lax = HttpEngine(context: trusted, allowHttpsToHttpRedirect: true);
      expect(await text(await go(lax, 'GET', url)), 'ok');
      strict.close();
      lax.close();
      await https.close(force: true);
      await plain.stop();
    });
  });

  test('M3: the idle sweep closes old connections without throwing', () async {
    final errors = <Object>[];
    await runZonedGuarded(() async {
      final server = await answering((_) => okBody);
      final engine = HttpEngine();
      expect(await text(await go(engine, 'GET', server.url())), 'ok');
      await settle(HttpEngine.idleTimeout.inMilliseconds + 6000);
      expect(server.closed[0], isTrue);
      expect(await text(await go(engine, 'GET', server.url())), 'ok');
      expect(server.logs.length, 2);
      engine.close();
      await server.stop();
    }, (e, _) => errors.add(e));
    expect(errors, isEmpty);
  }, timeout: const Timeout(Duration(seconds: 60)));

  group('M5: strict response framing', () {
    Future<Object?> outcome(String response, {bool close = false}) async {
      final server = await serve((s, soFar, _) async {
        if (!soFar.endsWith('\r\n\r\n')) return;
        s.write(response);
        await s.flush();
        if (close) await s.close();
      });
      final engine = HttpEngine();
      try {
        final r = await go(
          engine,
          'GET',
          server.url(),
        ).timeout(const Duration(seconds: 2));
        return await text(r).timeout(const Duration(seconds: 2));
      } catch (e) {
        return e;
      } finally {
        engine.close();
        await server.stop();
      }
    }

    const rejected = {
      'differing duplicate content-length':
          'HTTP/1.1 200 OK\r\ncontent-length: 2\r\ncontent-length: 7\r\n\r\n'
          'okEXTRA',
      'content-length list':
          'HTTP/1.1 200 OK\r\ncontent-length: 2, 7\r\n\r\nok',
      'hex content-length': 'HTTP/1.1 200 OK\r\ncontent-length: 0x2\r\n\r\nok',
      'signed content-length':
          'HTTP/1.1 200 OK\r\ncontent-length: +2\r\n\r\nok',
      '19-digit content-length':
          'HTTP/1.1 200 OK\r\ncontent-length: 1000000000000000000\r\n\r\nok',
      'space before colon': 'HTTP/1.1 200 OK\r\ncontent-length : 2\r\n\r\nok',
      'obs-fold':
          'HTTP/1.1 200 OK\r\nx-a: 1\r\n x-b: 2\r\ncontent-length: 2\r\n\r\nok',
      'status 2000': 'HTTP/1.1 2000 OK\r\ncontent-length: 2\r\n\r\nok',
      'HTTP/1.x': 'HTTP/1.x 200 OK\r\ncontent-length: 2\r\n\r\nok',
      'two spaces': 'HTTP/1.1  200 OK\r\ncontent-length: 2\r\n\r\nok',
      'chunk end garbage':
          'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n'
          '2\r\nokGARBAGE\r\n0\r\n\r\n',
      'chunk end bare LF':
          'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n'
          '2\r\nok\n0\r\n\r\n',
    };
    for (final MapEntry(:key, :value) in rejected.entries) {
      test('rejects $key', () async {
        expect(await outcome(value), isA<HttpException>());
      });
    }

    test('identical duplicate content-length is accepted', () async {
      expect(
        await outcome(
          'HTTP/1.1 200 OK\r\ncontent-length: 2\r\ncontent-length: 2\r\n\r\nok',
        ),
        'ok',
      );
    });

    test('transfer-encoding not ending in chunked reads until close', () async {
      expect(
        await outcome(
          'HTTP/1.1 200 OK\r\ntransfer-encoding: identity\r\n'
          'content-length: 2\r\n\r\nokREST',
          close: true,
        ),
        'okREST',
      );
    });

    test(
      'content-length with chunked: chunked wins, connection closed',
      () async {
        final server = await answering(
          (_) =>
              'HTTP/1.1 200 OK\r\ncontent-length: 100\r\n'
              'transfer-encoding: chunked\r\n\r\n2\r\nok\r\n0\r\n\r\n',
        );
        final engine = HttpEngine();
        expect(await text(await go(engine, 'GET', server.url())), 'ok');
        expect(await text(await go(engine, 'GET', server.url())), 'ok');
        expect(server.logs.length, 2);
        engine.close();
        await server.stop();
      },
    );
  });

  test('M6: a method with CR LF is refused before anything is sent', () async {
    final server = await answering((_) => okBody);
    final engine = HttpEngine();
    for (final method in [
      'GET / HTTP/1.1\r\nx-evil: 1\r\n\r\nGET',
      'GET /',
      '',
      'GéT',
    ]) {
      await expectLater(
        go(engine, method, server.url()),
        throwsA(isA<FormatException>()),
      );
    }
    await settle(50);
    expect(server.logs, isEmpty);
    expect(await text(await go(engine, 'PROPFIND', server.url())), 'ok');
    engine.close();
    await server.stop();
  });

  group('LOW', () {
    test('more than 10 1xx answers fail; 10 are fine', () async {
      for (final (count, fails) in [(10, false), (11, true)]) {
        final server = await answering(
          (_) => '${'HTTP/1.1 100 Continue\r\n\r\n' * count}$okBody',
        );
        final engine = HttpEngine();
        if (fails) {
          await expectLater(
            go(engine, 'GET', server.url()),
            throwsA(isA<HttpException>()),
          );
        } else {
          expect(await text(await go(engine, 'GET', server.url())), 'ok');
        }
        engine.close();
        await server.stop();
      }
    });

    test('a complete body with trailing bytes in the same packet is still '
        'delivered', () async {
      final server = await answering((_) => '${okBody}JUNK');
      final engine = HttpEngine();
      final r = await go(engine, 'GET', server.url());
      await settle(50); // no listener while the packet arrives
      expect(await text(r), 'ok');
      final chunked = await answering(
        (_) =>
            'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n'
            '2\r\nok\r\n0\r\n\r\nJUNK',
      );
      final r2 = await go(engine, 'GET', chunked.url());
      await settle(50);
      expect(await text(r2), 'ok');
      engine.close();
      await server.stop();
      await chunked.stop();
    });

    test('bytes pushed on an idle connection are not read as the next '
        'answer', () async {
      final server = await serve((s, soFar, conn) async {
        if (!soFar.endsWith('\r\n\r\n')) return;
        if (conn == 0) {
          s.write(okBody);
          await s.flush();
          await settle(20);
          s.write('HTTP/1.1 200 OK\r\ncontent-length: 4\r\n\r\nevil');
        } else {
          s.write('HTTP/1.1 200 OK\r\ncontent-length: 4\r\n\r\ngood');
        }
      });
      final engine = HttpEngine();
      expect(await text(await go(engine, 'GET', server.url())), 'ok');
      await settle(100);
      expect(await text(await go(engine, 'GET', server.url())), 'good');
      expect(server.logs.length, 2);
      engine.close();
      await server.stop();
    });
  });
}
