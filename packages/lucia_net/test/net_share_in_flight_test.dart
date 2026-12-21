// Net(shareInFlight:) / NetRequest.shareInFlight: identical concurrent GET
// and HEAD calls share one network call; each caller gets its own answer.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

void main() {
  late HttpServer server;
  final hits = <String>[];

  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      hits.add('${request.method} ${request.uri}');
      // Slow enough that calls started together overlap.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final res = request.response;
      if (request.uri.path == '/missing') {
        res.statusCode = 404;
        res.write('no');
      } else {
        res.headers.contentType = ContentType.json;
        res.write(
          jsonEncode({
            'path': request.uri.path,
            'q': request.uri.query,
            'items': [1, 2, 3],
          }),
        );
      }
      await res.close();
    });
  });

  tearDownAll(() => server.close(force: true));
  setUp(hits.clear);

  String base() => 'http://127.0.0.1:${server.port}';

  test('off by default: every call goes out', () async {
    final net = Net(baseUrl: base());
    await Future.wait([for (var i = 0; i < 3; i++) net.get<Object?>('/a')]);
    expect(hits, hasLength(3));
    net.close();
  });

  test('on: identical GETs share one call, each gets its own value', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    final results = await Future.wait([
      for (var i = 0; i < 3; i++) net.get<Map<String, dynamic>>('/a'),
    ]);
    expect(hits, ['GET /a']);
    for (final r in results) {
      expect(r['path'], '/a');
    }
    expect(identical(results[0], results[1]), isFalse);
    expect(identical(results[1]['items'], results[2]['items']), isFalse);
    // Changing one caller's value leaves the others alone.
    (results[0]['items'] as List).add(4);
    expect(results[1]['items'], [1, 2, 3]);
    net.close();
  });

  test('send: own NetResponse and own bytes per caller', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    final a = NetRequest('GET', '/b');
    final b = NetRequest('GET', '/b');
    final [ra, rb] = await Future.wait([net.send(a), net.send(b)]);
    expect(hits, ['GET /b']);
    expect(identical(ra, rb), isFalse);
    expect(identical(ra.bytes, rb.bytes), isFalse);
    expect(ra.bytes, rb.bytes);
    expect(identical(ra.request, a), isTrue);
    expect(identical(rb.request, b), isTrue);
    net.close();
  });

  test('another URL, query, header or method is another call', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    await Future.wait([
      net.get<Object?>('/c'),
      net.get<Object?>('/c', query: {'x': 1}),
      net.get<Object?>('/c', headers: {'x-a': '1'}),
      net.get<Object?>('/d'),
      net.send(NetRequest('HEAD', '/c')),
      net.post<Object?>('/c', json: {'a': 1}),
      net.post<Object?>('/c', json: {'a': 1}),
    ]);
    expect(hits, hasLength(7));
    net.close();
  });

  test('per call: shareInFlight on a call overrides the client', () async {
    final off = Net(baseUrl: base());
    await Future.wait([
      off.get<Object?>('/e', shareInFlight: true),
      off
          .getList('/e2', item: (j) => j, shareInFlight: true)
          .catchError((Object _) => <Map<String, dynamic>>[]),
      off.get<Object?>('/e', shareInFlight: true),
      off.send(NetRequest('GET', '/e', shareInFlight: true)),
    ]);
    expect(hits.where((h) => h == 'GET /e'), hasLength(1));
    hits.clear();
    final on = Net(baseUrl: base(), shareInFlight: true);
    await Future.wait([
      on.get<Object?>('/f'),
      on.get<Object?>('/f', shareInFlight: false),
    ]);
    expect(hits, hasLength(2));
    off.close();
    on.close();
  });

  test('a call after the shared one ended sends again', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    await net.get<Object?>('/g');
    await net.get<Object?>('/g');
    expect(hits, hasLength(2));
    net.close();
  });

  test('a waiting caller that cancels fails alone', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    final token = CancelToken();
    final first = net.get<Map<String, dynamic>>('/h');
    final second = net.get<Object?>('/h', cancel: token);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    token.cancel();
    await expectLater(second, throwsA(isA<NetCancelled>()));
    expect((await first)['path'], '/h');
    expect(hits, ['GET /h']);
    net.close();
  });

  test('if the first caller cancels, the waiting one sends again', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    final token = CancelToken();
    final first = net.get<Object?>('/i', cancel: token);
    final second = net.get<Map<String, dynamic>>('/i');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    token.cancel();
    await expectLater(first, throwsA(isA<NetCancelled>()));
    expect((await second)['path'], '/i');
    expect(hits, ['GET /i', 'GET /i']);
    net.close();
  });

  test('an HTTP error reaches every caller', () async {
    final net = Net(baseUrl: base(), shareInFlight: true);
    final calls = [for (var i = 0; i < 3; i++) net.get<Object?>('/missing')];
    for (final call in calls) {
      await expectLater(call, throwsA(isA<NetHttpError>()));
    }
    expect(hits, ['GET /missing']);
    net.close();
  });
}
