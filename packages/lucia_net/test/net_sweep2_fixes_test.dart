// Sweep 2 fixes: NetSocket sends its offline queue before a message sent
// from an open listener, and the HttpClient path used under HttpOverrides
// keeps the engine's redirect and framing rules.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/io.dart';
import 'package:lucia_net/lucia_net.dart';

import 'tls_test_cert.dart';

class _Overrides extends HttpOverrides {}

Future<T> _withOverrides<T>(Future<T> Function() body) =>
    HttpOverrides.runWithHttpOverrides(body, _Overrides());

void main() {
  setUpAll(() {
    Lucia.logger = Logger(level: LogLevel.off);
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      utf8.encode(testCaCertificate),
    );
  });

  test('queued messages go before one sent from an open listener', () async {
    final received = <Object>[];
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((r) async {
      final ws = await WebSocketTransformer.upgrade(r);
      ws.listen((m) => received.add(m as Object));
    });
    final net = Net(baseUrl: 'http://127.0.0.1:${server.port}');
    final socket = net.socket('/ws');
    socket.send('queued-1');
    socket.send('queued-2');
    var sentHello = false;
    socket.state.addListener(() {
      if (socket.state.peek == SocketState.open && !sentHello) {
        sentHello = true;
        socket.send('hello-on-open');
      }
    });
    for (var i = 0; i < 300 && received.length < 3; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(received, ['queued-1', 'queued-2', 'hello-on-open']);
    await socket.close();
    net.close();
    await server.close(force: true);
  });

  group('HttpOverrides redirects', () {
    late HttpServer other;
    late HttpServer first;
    late HttpServer https;
    final seen = <String, String?>{};
    var otherHits = 0;

    setUpAll(() async {
      other = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      other.listen((r) async {
        otherHits++;
        seen['method'] = r.method;
        seen['auth'] = r.headers.value('authorization');
        seen['key'] = r.headers.value('x-api-key');
        seen['accept'] = r.headers.value('accept');
        r.response
          ..headers.contentType = ContentType.json
          ..write('{"ok":true}');
        await r.response.close();
      });
      first = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      first.listen((r) async {
        await r.drain<void>();
        if (r.uri.path == '/same') {
          r.response
            ..statusCode = 302
            ..headers.set('location', '/end');
        } else if (r.uri.path == '/end') {
          seen['sameKey'] = r.headers.value('x-api-key');
          r.response
            ..headers.contentType = ContentType.json
            ..write('{"end":true}');
        } else {
          r.response
            ..statusCode = r.uri.path == '/see' ? 303 : 302
            ..headers.set('location', 'http://localhost:${other.port}/x');
        }
        await r.response.close();
      });
      final context = SecurityContext()
        ..useCertificateChainBytes(utf8.encode(testCertificate))
        ..usePrivateKeyBytes(utf8.encode(testPrivateKey));
      https = await HttpServer.bindSecure(
        InternetAddress.loopbackIPv4,
        0,
        context,
      );
      https.listen((r) async {
        r.response
          ..statusCode = 302
          ..headers.set('location', 'http://127.0.0.1:${other.port}/');
        await r.response.close();
      });
    });

    tearDownAll(() async {
      await first.close(force: true);
      await other.close(force: true);
      await https.close(force: true);
    });

    setUp(() {
      seen.clear();
      otherHits = 0;
    });

    test('custom headers stay behind on a cross-origin redirect', () async {
      await _withOverrides(() async {
        final net = Net(
          baseUrl: 'http://127.0.0.1:${first.port}',
          headers: {
            'authorization': 'Bearer secret',
            'x-api-key': 'k',
            'accept': 'application/json',
          },
        );
        expect(await net.get<Map<String, dynamic>>('/a'), {'ok': true});
        net.close();
      });
      expect(seen['auth'], isNull);
      expect(seen['key'], isNull);
      expect(seen['accept'], 'application/json');
    });

    test('same-origin redirects keep custom headers', () async {
      await _withOverrides(() async {
        final net = Net(
          baseUrl: 'http://127.0.0.1:${first.port}',
          headers: {'x-api-key': 'k'},
        );
        expect(await net.get<Map<String, dynamic>>('/same'), {'end': true});
        net.close();
      });
      expect(seen['sameKey'], 'k');
    });

    test('a 303 after POST becomes a GET', () async {
      await _withOverrides(() async {
        final net = Net(baseUrl: 'http://127.0.0.1:${first.port}');
        expect(await net.post<Map<String, dynamic>>('/see', json: {'a': 1}), {
          'ok': true,
        });
        net.close();
      });
      expect(seen['method'], 'GET');
    });

    test('an https to http redirect is refused by default', () async {
      await _withOverrides(() async {
        final net = Net(
          baseUrl: 'https://127.0.0.1:${https.port}',
          retry: const RetryPolicy(times: 0),
        );
        await expectLater(
          net.get<Object?>('/moved'),
          throwsA(isA<NetOffline>()),
        );
        net.close();
      });
      expect(otherHits, 0, reason: 'nothing was sent in the clear');
    });

    test('allowHttpsToHttpRedirect: true follows it', () async {
      await _withOverrides(() async {
        final net = Net(
          baseUrl: 'https://127.0.0.1:${https.port}',
          allowHttpsToHttpRedirect: true,
        );
        expect(await net.get<Map<String, dynamic>>('/moved'), {'ok': true});
        net.close();
      });
      expect(otherHits, 1);
    });

    test("a caller's content-length header is ignored", () async {
      await _withOverrides(() async {
        final net = Net(
          baseUrl: 'http://127.0.0.1:${first.port}',
          headers: {'content-length': '999'},
        );
        expect(await net.get<Map<String, dynamic>>('/end'), {'end': true});
        net.close();
      });
    });

    test('httpTransportWith refuses https to http by default', () async {
      final net = Net(
        baseUrl: 'https://127.0.0.1:${https.port}',
        retry: const RetryPolicy(times: 0),
        transport: httpTransportWith(HttpClient()),
      );
      await expectLater(net.get<Object?>('/moved'), throwsA(isA<NetOffline>()));
      net.close();
      expect(otherHits, 0, reason: 'nothing was sent in the clear');
    });

    test(
      'httpTransportWith(allowHttpsToHttpRedirect: true) follows it',
      () async {
        final net = Net(
          baseUrl: 'https://127.0.0.1:${https.port}',
          transport: httpTransportWith(
            HttpClient(),
            allowHttpsToHttpRedirect: true,
          ),
        );
        expect(await net.get<Map<String, dynamic>>('/moved'), {'ok': true});
        net.close();
        expect(otherHits, 1);
      },
    );

    test('httpTransportWith keeps custom headers on the origin', () async {
      final net = Net(
        baseUrl: 'http://127.0.0.1:${first.port}',
        headers: {'x-api-key': 'k', 'accept': 'application/json'},
        transport: httpTransportWith(HttpClient()),
      );
      expect(await net.get<Map<String, dynamic>>('/a'), {'ok': true});
      net.close();
      expect(seen['key'], isNull);
      expect(seen['accept'], 'application/json');
    });
  });
}
