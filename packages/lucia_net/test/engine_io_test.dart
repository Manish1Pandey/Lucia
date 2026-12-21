// Lucia's own HTTP/1.1 client (the default HttpTransport on dart:io),
// against scripted raw-socket servers and dart:io servers.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'engine_client_shim.dart';

import 'tls_test_cert.dart';

/// A raw socket server: [onRequest] gets each request head (and body
/// bytes) and the socket, and answers however the test wants.
class RawServer {
  late ServerSocket _server;
  int connections = 0;
  int closed = 0;
  final List<String> heads = [];
  final List<List<int>> bodies = [];

  /// (request index on its connection, head, socket) -> answer.
  late Future<void> Function(int index, String head, Socket socket) onRequest;

  int get port => _server.port;
  String get base => 'http://127.0.0.1:$port';

  Future<void> start() async {
    _server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((socket) {
      connections++;
      var index = 0;
      final buf = <int>[];
      var busy = Future<void>.value();
      socket.listen(
        (data) {
          buf.addAll(data);
          while (true) {
            final text = latin1.decode(buf, allowInvalid: true);
            final end = text.indexOf('\r\n\r\n');
            if (end < 0) return;
            final head = text.substring(0, end);
            final match = RegExp(
              r'content-length: (\d+)',
              caseSensitive: false,
            ).firstMatch(head);
            final length = match == null ? 0 : int.parse(match[1]!);
            if (buf.length < end + 4 + length) return;
            final body = buf.sublist(end + 4, end + 4 + length);
            buf.removeRange(0, end + 4 + length);
            heads.add(head);
            bodies.add(body);
            final i = index++;
            busy = busy.then((_) => onRequest(i, head, socket));
          }
        },
        onDone: () {
          closed++;
          socket.destroy();
        },
        onError: (Object _) {
          closed++;
          socket.destroy();
        },
      );
    });
  }

  Future<void> stop() => _server.close();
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

/// Overrides that change nothing: only their presence matters.
class _PlainOverrides extends HttpOverrides {}

void main() {
  late RawServer server;
  Net net() => Net(baseUrl: server.base, retry: const RetryPolicy(times: 0));

  setUp(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = RawServer();
    await server.start();
  });

  tearDown(() => server.stop());

  test('used by default; HttpOverrides switch to HttpClient', () async {
    expect(PlatformClient().usesEngine, isTrue);
    server.onRequest = (_, _, s) async => s.write(ok('{"a":1}'));
    await HttpOverrides.runWithHttpOverrides(() async {
      final client = PlatformClient();
      expect(client.usesEngine, isFalse);
      final n = Net(
        baseUrl: server.base,
        transport: HttpTransport(),
        retry: const RetryPolicy(times: 0),
      );
      expect(await n.get<Object?>('/'), {'a': 1});
      n.close();
    }, _PlainOverrides());
  });

  test('keep-alive: sequential calls share one connection, parallel ones '
      'open a few and reuse them', () async {
    server.onRequest = (_, _, s) async => s.write(ok('{"n":1}'));
    final n = net();
    for (var i = 0; i < 20; i++) {
      expect(await n.get<Object?>('/x'), {'n': 1});
    }
    expect(server.connections, 1);
    await Future.wait([for (var i = 0; i < 8; i++) n.get<Object?>('/y')]);
    final afterBurst = server.connections;
    expect(afterBurst, lessThanOrEqualTo(8));
    await Future.wait([for (var i = 0; i < 8; i++) n.get<Object?>('/z')]);
    expect(server.connections, afterBurst);
    expect(server.heads.first, startsWith('GET /x HTTP/1.1'));
    expect(server.heads.first, contains('host: 127.0.0.1:${server.port}'));
    expect(server.heads.first, contains('accept-encoding: gzip'));
    expect(server.heads.first, contains('user-agent: Dart/'));
    expect(server.heads.first.toLowerCase(), isNot(contains('content-length')));
    n.close();
    await until(() => server.closed == server.connections, 'close all');
  });

  test('a head and a chunked body cut into small packets', () async {
    server.onRequest = (_, _, s) async {
      const answer =
          'HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n'
          'Content-Type: application/json\r\nX-Two: a\r\nx-two: b\r\n\r\n'
          '4;ext=1\r\n{"ab\r\n'
          'A\r\n":"cdefgh"\r\n'
          '1\r\n}\r\n'
          '0\r\nTrailer: x\r\n\r\n';
      final bytes = utf8.encode(answer);
      for (var i = 0; i < bytes.length; i += 3) {
        s.add(bytes.sublist(i, (i + 3).clamp(0, bytes.length)));
        await s.flush();
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
    };
    final n = net();
    final r = await n.send(NetRequest('GET', '/c'));
    expect(r.json, {'ab': 'cdefgh'});
    expect(r.headers['x-two'], 'a,b');
    // The connection is reused after a chunked body.
    expect(await n.get<Object?>('/c'), {'ab': 'cdefgh'});
    expect(server.connections, 1);
    n.close();
  });

  test('100 Continue is skipped', () async {
    server.onRequest = (_, _, s) async =>
        s.write('HTTP/1.1 100 Continue\r\n\r\n${ok('{"x":2}')}');
    final n = net();
    expect(await n.post<Object?>('/p', json: {'q': 1}), {'x': 2});
    expect(server.heads.single, contains('content-length: 7'));
    expect(utf8.decode(server.bodies.single), '{"q":1}');
    n.close();
  });

  test('HTTP/1.0 and connection: close end the connection', () async {
    server.onRequest = (i, head, s) async {
      if (head.contains('/old')) {
        s.write('HTTP/1.0 200 OK\r\n\r\n{"v":10}');
        await s.flush();
        await s.close();
      } else {
        s.write(ok('{"v":11}', 'Connection: close\r\n'));
        await s.flush();
        await s.close();
      }
    };
    final n = net();
    expect(await n.get<Object?>('/old'), {'v': 10});
    expect(await n.get<Object?>('/old'), {'v': 10});
    expect(await n.get<Object?>('/close'), {'v': 11});
    expect(await n.get<Object?>('/close'), {'v': 11});
    expect(server.connections, 4);
    n.close();
  });

  test('HEAD, 204 and 304 have no body; the connection goes on', () async {
    server.onRequest = (_, head, s) async {
      if (head.startsWith('HEAD')) {
        s.write('HTTP/1.1 200 OK\r\ncontent-length: 1000\r\n\r\n');
      } else if (head.contains('/none')) {
        s.write('HTTP/1.1 204 No Content\r\ncontent-length: 5\r\n\r\n');
      } else if (head.contains('/same')) {
        s.write('HTTP/1.1 304 Not Modified\r\ncontent-length: 9\r\n\r\n');
      } else {
        s.write(ok('{"after":true}'));
      }
    };
    final n = net();
    final h = await n.head('/h');
    expect(h.status, 200);
    expect(h.headers['content-length'], '1000');
    expect(h.bytes, isEmpty);
    expect((await n.send(NetRequest('GET', '/none'))).status, 204);
    await expectLater(
      n.send(NetRequest('GET', '/same')),
      throwsA(isA<NetHttpError>().having((e) => e.status, 'status', 304)),
    );
    expect(await n.get<Object?>('/next'), {'after': true});
    expect(server.connections, 1);
    n.close();
  });

  test('a pooled connection the server dropped: GET is sent again on a '
      'new one, POST fails', () async {
    server.onRequest = (i, head, s) async {
      if (i == 0) {
        s.write(ok('{"first":true}'));
      } else {
        // Keep-alive race: the server closes instead of answering.
        s.destroy();
      }
    };
    final n = net();
    expect(await n.get<Object?>('/a'), {'first': true});
    expect(await n.get<Object?>('/a'), {'first': true});
    expect(server.connections, 2);
    await expectLater(
      n.post<Object?>('/b', json: {'x': 1}),
      throwsA(isA<NetOffline>()),
    );
    n.close();
  });

  test('redirects: GET followed, POST after 303 becomes a GET, 307 POST '
      'is not followed, credentials stay on their host', () async {
    server.onRequest = (_, head, s) async {
      final path = head.split(' ')[1];
      switch (path) {
        case '/moved':
          s.write(
            'HTTP/1.1 302 Found\r\nlocation: /target\r\n'
            'content-length: 3\r\n\r\nabc',
          );
        case '/form':
          s.write(
            'HTTP/1.1 303 See Other\r\nlocation: /target\r\n'
            'content-length: 0\r\n\r\n',
          );
        case '/temp':
          s.write(
            'HTTP/1.1 307 Temporary\r\nlocation: /target\r\n'
            'content-length: 0\r\n\r\n',
          );
        case '/away':
          s.write(
            'HTTP/1.1 301 Moved\r\n'
            'location: http://localhost:${server.port}/target\r\n'
            'content-length: 0\r\n\r\n',
          );
        case '/loop':
          s.write(
            'HTTP/1.1 302 Found\r\nlocation: /loop\r\n'
            'content-length: 0\r\n\r\n',
          );
        default:
          s.write(ok('{"at":"$path"}'));
      }
    };
    final n = net();
    expect(await n.get<Object?>('/moved'), {'at': '/target'});
    expect(await n.post<Object?>('/form', json: {'a': 1}), {'at': '/target'});
    expect(server.heads.last, startsWith('GET /target'));
    expect(server.heads.last.toLowerCase(), isNot(contains('content-type')));
    await expectLater(
      n.post<Object?>('/temp', json: {'a': 1}),
      throwsA(isA<NetHttpError>().having((e) => e.status, 'status', 307)),
    );
    expect(
      await n.get<Object?>('/away', headers: {'Authorization': 'Bearer s'}),
      {'at': '/target'},
    );
    expect(server.heads[server.heads.length - 2], contains('Bearer s'));
    expect(server.heads.last, isNot(contains('Bearer s')));
    await expectLater(n.get<Object?>('/loop'), throwsA(isA<NetOffline>()));
    n.close();
  });

  test('gzip is decoded and its length not reported', () async {
    final packed = gzip.encode(utf8.encode('{"zipped":"${'z' * 500}"}'));
    server.onRequest = (_, _, s) async {
      s.write(
        'HTTP/1.1 200 OK\r\ncontent-encoding: gzip\r\n'
        'content-length: ${packed.length}\r\n\r\n',
      );
      s.add(packed);
    };
    final n = net();
    final transport = HttpTransport();
    final r = await transport.send(
      TransportRequest(
        method: 'GET',
        url: Uri.parse('${server.base}/z'),
        headers: const {},
        abort: Completer<void>().future,
      ),
    );
    expect(r.contentLength, isNull);
    final body = await r.body.fold<List<int>>([], (a, b) => a..addAll(b));
    expect(jsonDecode(utf8.decode(body)), {'zipped': 'z' * 500});
    expect(await n.get<Object?>('/z'), {'zipped': 'z' * 500});
    transport.close();
    n.close();
  });

  test(
    'a header with a line break is refused before anything is sent',
    () async {
      server.onRequest = (_, _, s) async => s.write(ok('{}'));
      final n = net();
      await expectLater(
        n.get<Object?>('/', headers: {'x-bad': 'a\r\nInjected: 1'}),
        throwsA(isA<NetUnexpected>()),
      );
      expect(server.heads, isEmpty);
      n.close();
    },
  );

  test('a body cut short and a broken status line are NetOffline', () async {
    server.onRequest = (_, head, s) async {
      if (head.contains('/short')) {
        s.write('HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\n{"only":');
        await s.flush();
        s.destroy();
      } else {
        s.write('SPDY/9 what\r\n\r\n');
      }
    };
    final n = net();
    await expectLater(n.get<Object?>('/short'), throwsA(isA<NetOffline>()));
    await expectLater(n.get<Object?>('/garbage'), throwsA(isA<NetOffline>()));
    n.close();
  });

  test('a body of unknown length is sent chunked', () async {
    final http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    String? encoding;
    http.listen((request) async {
      encoding = request.headers.value('transfer-encoding');
      final got = await request.fold<List<int>>([], (a, b) => a..addAll(b));
      request.response.write('${got.length}');
      await request.response.close();
    });
    final transport = HttpTransport();
    final r = await transport.send(
      TransportRequest(
        method: 'POST',
        url: Uri.parse('http://127.0.0.1:${http.port}/up'),
        headers: const {},
        body: Stream.fromIterable([
          List.filled(10, 1),
          <int>[],
          List.filled(70000, 2),
        ]),
        abort: Completer<void>().future,
      ),
    );
    final text = await utf8.decodeStream(r.body);
    expect(text, '70010');
    expect(encoding, 'chunked');
    transport.close();
    await http.close(force: true);
  });

  test('user info in the URL becomes Basic auth', () async {
    server.onRequest = (_, _, s) async => s.write(ok('{}'));
    final n = Net(retry: const RetryPolicy(times: 0));
    await n.get<Object?>('http://ana:s%20cret@127.0.0.1:${server.port}/me');
    expect(
      server.heads.single,
      contains(
        'authorization: Basic ${base64.encode(utf8.encode('ana:s cret'))}',
      ),
    );
    n.close();
  });

  test(
    'TLS with a trusted certificate; an untrusted one is NetOffline',
    () async {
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
          ..headers.contentType = ContentType.json
          ..write('{"secure":${request.connectionInfo != null}}');
        await request.response.close();
      });
      final trusted = SecurityContext(withTrustedRoots: false)
        ..setTrustedCertificatesBytes(utf8.encode(testCaCertificate));
      final good = Net(
        baseUrl: 'https://127.0.0.1:${https.port}',
        transport: engineTransport(context: trusted),
        retry: const RetryPolicy(times: 0),
      );
      expect(await good.get<Object?>('/'), {'secure': true});
      expect(await good.get<Object?>('/'), {'secure': true});
      final bad = Net(
        baseUrl: 'https://127.0.0.1:${https.port}',
        retry: const RetryPolicy(times: 0),
      );
      await expectLater(bad.get<Object?>('/'), throwsA(isA<NetOffline>()));
      good.close();
      bad.close();
      await https.close(force: true);
    },
  );

  test('close() ends idle connections; later calls are NetOffline', () async {
    server.onRequest = (_, _, s) async => s.write(ok('{}'));
    final n = net();
    await n.get<Object?>('/');
    expect(server.closed, 0);
    n.close();
    await until(() => server.closed == 1, 'server sees the close');
    await expectLater(n.get<Object?>('/'), throwsA(isA<NetOffline>()));
  });

  test(
    'a cancel after the call ended leaves the pooled connection alone',
    () async {
      final hold = Completer<void>();
      server.onRequest = (_, head, s) async {
        if (head.contains('/slow')) await hold.future;
        s.write(ok('{"p":"${head.split(' ')[1]}"}'));
      };
      final n = net();
      final token = CancelToken();
      expect(await n.get<Object?>('/fast', cancel: token), {'p': '/fast'});
      // The same connection now carries /slow.
      final slow = n.get<Object?>('/slow');
      await until(() => server.heads.length == 2, 'slow sent');
      token.cancel();
      hold.complete();
      expect(await slow, {'p': '/slow'});
      expect(server.connections, 1);
      n.close();
    },
  );

  test('cancel while connecting and while waiting for the head', () async {
    final hold = Completer<void>();
    server.onRequest = (_, _, s) async {
      await hold.future;
    };
    final n = net();
    final token = CancelToken();
    final call = n.get<Object?>('/wait', cancel: token);
    await until(() => server.heads.length == 1, 'sent');
    token.cancel();
    await expectLater(call, throwsA(isA<NetCancelled>()));
    await until(() => server.closed == 1, 'socket closed');
    final early = CancelToken()..cancel();
    await expectLater(
      n.get<Object?>('/wait', cancel: early),
      throwsA(isA<NetCancelled>()),
    );
    hold.complete();
    n.close();
  });

  test('a big body arrives whole and in order', () async {
    final big = Uint8List(3 * 1024 * 1024);
    for (var i = 0; i < big.length; i++) {
      big[i] = i * 7;
    }
    server.onRequest = (_, _, s) async {
      s.write(
        'HTTP/1.1 200 OK\r\ncontent-length: ${big.length}\r\n'
        'content-type: application/octet-stream\r\n\r\n',
      );
      s.add(big);
    };
    final n = net();
    final r = await n.send(NetRequest('GET', '/big'));
    expect(r.bytes, big);
    final s = await n.stream(NetRequest('GET', '/big'));
    final b = BytesBuilder(copy: false);
    await for (final chunk in s.body) {
      b.add(chunk);
    }
    expect(b.takeBytes(), big);
    expect(server.connections, 1);
    n.close();
  });
}
