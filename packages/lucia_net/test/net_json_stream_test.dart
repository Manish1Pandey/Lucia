// Typed calls decode JSON while the body arrives (no cache, no response
// interceptors), and fall back to reading the whole body otherwise.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

class Row {
  Row(this.id, this.name);
  factory Row.fromJson(Map<String, dynamic> json) =>
      Row(json['id'] as int, json['name'] as String);
  final int id;
  final String name;
}

/// Records what reached onResponse / onError.
class Spy extends Interceptor {
  final responses = <int>[];
  final errors = <NetError>[];
  @override
  NetResponse onResponse(NetResponse response) {
    responses.add(response.bytes.length);
    return response;
  }

  @override
  NetRequest? onError(NetError error, NetRequest request) {
    errors.add(error);
    return null;
  }
}

/// Answers every request with [body] cut into [size]-byte chunks.
class ChunkedTransport implements Transport {
  ChunkedTransport(
    this.body,
    this.size, {
    this.knownLength = true,
    this.gap = Duration.zero,
  });
  final List<int> body;
  final int size;
  final bool knownLength;

  /// The wait between chunks: a slow link.
  final Duration gap;

  Stream<List<int>> _chunks() async* {
    for (var i = 0; i < body.length; i += size) {
      if (gap > Duration.zero) await Future<void>.delayed(gap);
      yield body.sublist(i, (i + size).clamp(0, body.length));
    }
  }

  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      TransportResponse(
        status: 200,
        headers: const {'content-type': 'application/json; charset=utf-8'},
        body: _chunks(),
        contentLength: knownLength ? body.length : null,
      );

  @override
  void close() {}
}

void main() {
  late HttpServer server;
  late String base;
  final rows = [
    for (var i = 0; i < 3000; i++) {'id': i, 'name': 'name ü $i'},
  ];
  final rowsBytes = utf8.encode(jsonEncode(rows));

  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    base = 'http://127.0.0.1:${server.port}';
    server.listen((request) async {
      final res = request.response;
      switch (request.uri.path) {
        case '/rows':
          // Many small chunks: values and multi-byte characters are split
          // across chunk boundaries.
          res.headers.contentType = ContentType.json;
          res.contentLength = rowsBytes.length;
          for (var i = 0; i < rowsBytes.length; i += 997) {
            res.add(rowsBytes.sublist(i, (i + 997).clamp(0, rowsBytes.length)));
            await res.flush();
          }
        case '/chunked':
          // No content-length: chunked transfer encoding.
          res.headers.set('content-type', 'application/json');
          res.add(utf8.encode('{"id": 7, "na'));
          await res.flush();
          res.add(utf8.encode('me": "seven"}'));
        case '/bad':
          res.headers.contentType = ContentType.json;
          res.write('{"id": 1, oops');
        case '/empty':
          res.statusCode = 200;
        case '/latin1':
          res.headers.set('content-type', 'application/json; charset=latin1');
          res.add(latin1.encode('{"id": 1, "name": "café"}'));
        case '/missing':
          res.statusCode = 404;
          res.write('{"error": "no such row"}');
        case '/one':
          res.headers.contentType = ContentType.json;
          res.write('{"id": 1, "name": "one"}');
        default:
          res.statusCode = 500;
      }
      await res.close();
    });
  });

  tearDownAll(() => server.close(force: true));

  test('a big list split into small chunks decodes to models', () async {
    final net = Net(baseUrl: base);
    final progress = <int>[];
    final list = await net.getList('/rows', item: Row.fromJson);
    expect(list.length, 3000);
    expect(list.last.name, 'name ü 2999');
    final map = await net.get<Object?>(
      '/rows',
      onReceive: (done, total) => progress.add(done),
    );
    expect((map! as List).length, 3000);
    expect(progress.last, rowsBytes.length);
    net.close();
  });

  test('a chunked body without content-length', () async {
    final net = Net(baseUrl: base);
    final row = await net.get('/chunked', as: Row.fromJson);
    expect(row.name, 'seven');
    net.close();
  });

  test('bad JSON is a NetDecodeError, not retried, not an onError, and the '
      'client keeps working', () async {
    final net = Net(
      baseUrl: base,
      interceptors: [AuthInterceptor(token: () => 't')],
    );
    await expectLater(
      net.get<Object?>('/bad'),
      throwsA(
        isA<NetDecodeError>()
            .having((e) => e.cause, 'cause', isA<FormatException>())
            .having((e) => e.url.path, 'path', '/bad'),
      ),
    );
    expect((await net.get('/one', as: Row.fromJson)).name, 'one');
    net.close();
  });

  test('a converter that throws is a NetDecodeError', () async {
    final net = Net(baseUrl: base);
    await expectLater(
      net.get('/one', as: (j) => j['nope']! as String),
      throwsA(isA<NetDecodeError>()),
    );
    net.close();
  });

  test('an empty body is null', () async {
    final net = Net(baseUrl: base);
    expect(await net.get<Object?>('/empty'), isNull);
    net.close();
  });

  test('another charset is decoded with it', () async {
    final net = Net(baseUrl: base);
    expect((await net.get('/latin1', as: Row.fromJson)).name, 'café');
    net.close();
  });

  test('an error status is a NetHttpError with its body', () async {
    final net = Net(baseUrl: base);
    await expectLater(
      net.get<Object?>('/missing'),
      throwsA(
        isA<NetHttpError>()
            .having((e) => e.status, 'status', 404)
            .having((e) => e.body, 'body', contains('no such row')),
      ),
    );
    net.close();
  });

  test('a response interceptor still gets the bytes', () async {
    final spy = Spy();
    final net = Net(baseUrl: base, interceptors: [spy]);
    final list = await net.getList('/rows', item: Row.fromJson);
    expect(list.length, 3000);
    expect(spy.responses, [rowsBytes.length]);
    await expectLater(net.get<Object?>('/bad'), throwsA(isA<NetDecodeError>()));
    expect(spy.errors, isEmpty);
    net.close();
  });

  test('with a cache the body is kept and stored', () async {
    final cache = MemoryNetCache();
    final net = Net(baseUrl: base, cache: cache);
    expect((await net.get('/one', as: Row.fromJson)).id, 1);
    final entry = await cache.read('$base/one');
    expect(utf8.decode(entry!.body), '{"id": 1, "name": "one"}');
    net.close();
  });

  test('charset=utf-8 JSON from a fake transport', () async {
    final fake = FakeTransport()
      ..on('GET', '/u', (_) => FakeResponse.json({'id': 3, 'name': 'ü'}));
    final net = Net(baseUrl: 'https://x.test', transport: fake);
    expect((await net.get('/u', as: Row.fromJson)).name, 'ü');
    net.close();
  });

  test('every chunk boundary: values and UTF-8 characters split', () async {
    final body = utf8.encode(
      jsonEncode([
        for (var i = 0; i < 50; i++)
          {'id': i * 123456789, 'name': 'ü€😀 $i', 'x': 1.5e-7, 'ok': true},
      ]),
    );
    for (final size in [1, 2, 3, 5, 7]) {
      final net = Net(transport: ChunkedTransport(body, size));
      final progress = <int>[];
      final list = await net.get<Object?>(
        'http://x.test/rows',
        onReceive: (done, total) => progress.add(done),
      );
      expect(list, jsonDecode(utf8.decode(body)), reason: 'chunk size $size');
      expect(progress.length, (body.length / size).ceil());
      net.close();
    }
  });

  test(
    'big bodies decoded in steps: splits anywhere, known length or not',
    () async {
      final body = utf8.encode(
        jsonEncode([
          for (var i = 0; i < 12000; i++)
            {'id': i * 7919, 'name': 'ü€😀 name $i', 'x': i / 3, 'ok': i.isOdd},
        ]),
      );
      expect(body.length, greaterThan(3 * 256 * 1024));
      final expected = jsonDecode(utf8.decode(body));
      for (final known in [true, false]) {
        for (final size in [1000, 4093, 65537]) {
          final net = Net(
            transport: ChunkedTransport(body, size, knownLength: known),
          );
          var last = 0;
          final list = await net.get<Object?>(
            'http://x.test/rows',
            onReceive: (done, total) {
              expect(total, known ? body.length : null);
              last = done;
            },
          );
          expect(list, expected, reason: 'size $size, known $known');
          expect(last, body.length);
          net.close();
        }
      }
    },
  );

  test('bad JSON in a big body is found and reported once', () async {
    final good = utf8.encode(jsonEncode(List.filled(40000, 'abcdefghij')));
    final bad = [...good.sublist(0, good.length - 1), ...utf8.encode(',}')];
    for (final known in [true, false]) {
      final net = Net(
        transport: ChunkedTransport(bad, 3000, knownLength: known),
      );
      await expectLater(
        net.get<Object?>('http://x.test/bad'),
        throwsA(isA<NetDecodeError>()),
      );
      net.close();
    }
  });

  test('a 4.6 MB list of objects, as a real API sends it', () async {
    final users = [
      for (var i = 0; i < 20000; i++)
        {
          'id': i,
          'name': 'User Number $i',
          'email': 'user$i@example.com',
          'active': i.isEven,
          'score': i * 1.25,
          'tags': ['t${i % 7}', 't${i % 11}', 'member'],
          'address': {'city': 'City ${i % 100}', 'zip': '${10000 + i}'},
        },
    ];
    final body = utf8.encode(jsonEncode(users));
    for (final (size, gap) in [(16384, 0), (65536, 1), (200000, 3)]) {
      final net = Net(
        transport: ChunkedTransport(
          body,
          size,
          gap: Duration(milliseconds: gap),
        ),
      );
      final list = await net.getList(
        'http://x.test/users',
        item: (j) => j['address'] as Map,
      );
      expect(list.length, 20000);
      expect(list.last['zip'], '29999');
      net.close();
    }
  });

  group('getList turns elements into models as they are decoded', () {
    final users = [
      for (var i = 0; i < 4000; i++)
        {
          'id': i * 7919,
          'name': 'ü€😀 "name" $i',
          'x': i / 3,
          'ok': i.isOdd,
          'tags': ['t${i % 7}', 'member'],
        },
    ];
    final body = utf8.encode(jsonEncode(users));
    List<Object?> model(Map<String, dynamic> j) => [
      j['id'],
      j['name'],
      j['x'],
      j['ok'],
      j['tags'],
    ];
    final expected = [for (final u in users) model(u)];

    test('any split, slow or fast, known length or not', () async {
      expect(body.length, greaterThan(4 * 64 * 1024));
      for (final known in [true, false]) {
        for (final (size, gap) in [(1000, 0), (20011, 1), (65537, 1)]) {
          final net = Net(
            transport: ChunkedTransport(
              body,
              size,
              knownLength: known,
              gap: Duration(milliseconds: gap),
            ),
          );
          var calls = 0;
          final list = await net.getList(
            'http://x.test/u',
            item: (j) {
              calls++;
              return model(j);
            },
          );
          expect(list, isA<List<List<Object?>>>());
          expect(list, expected, reason: 'size $size gap $gap known $known');
          expect(calls, users.length);
          net.close();
        }
      }
    });

    test('a value the fast path hands back midway: every model once, with '
        "the SDK's value", () async {
      final text = utf8
          .decode(body)
          .replaceFirst('"id":${2000 * 7919}', '"id":12345678901234567890');
      final bytes = utf8.encode(text);
      final want = [
        for (final u in jsonDecode(text) as List)
          model(u as Map<String, dynamic>),
      ];
      for (final gap in [0, 1]) {
        final net = Net(
          transport: ChunkedTransport(
            bytes,
            20011,
            gap: Duration(milliseconds: gap),
          ),
        );
        var calls = 0;
        final list = await net.getList(
          'http://x.test/u',
          item: (j) {
            calls++;
            return model(j);
          },
        );
        expect(list, want);
        expect(calls, users.length);
        net.close();
      }
    });

    test('item throwing is a NetDecodeError with its error', () async {
      final net = Net(transport: ChunkedTransport(body, 20011));
      await expectLater(
        net.getList(
          'http://x.test/u',
          item: (j) => (j['id']! as int) > 10 ? throw StateError('no') : j,
        ),
        throwsA(
          isA<NetDecodeError>().having((e) => e.cause, 'cause', isStateError),
        ),
      );
      net.close();
    });

    test('broken JSON further on wins over an item error', () async {
      final bad = [...body.sublist(0, body.length - 1), ...utf8.encode(',}')];
      for (final gap in [0, 1]) {
        final net = Net(
          transport: ChunkedTransport(
            bad,
            20011,
            gap: Duration(milliseconds: gap),
          ),
        );
        await expectLater(
          net.getList('http://x.test/u', item: (j) => throw StateError('item')),
          throwsA(
            isA<NetDecodeError>().having(
              (e) => e.cause,
              'cause',
              isA<FormatException>(),
            ),
          ),
        );
        net.close();
      }
    });

    test('not a list, an empty list, trailing bytes', () async {
      Future<Object> run(String text) async {
        final net = Net(transport: ChunkedTransport(utf8.encode(text), 3));
        try {
          return await net.getList('http://x.test/u', item: (j) => j['id']);
        } on NetDecodeError catch (e) {
          return e.cause;
        } finally {
          net.close();
        }
      }

      expect(await run('{"id":1}'), isA<TypeError>());
      expect(await run(' [ ] '), isEmpty);
      expect(await run('[{"id":1}] x'), isA<FormatException>());
      expect(await run('[{"id":1},2]'), isA<TypeError>());
      expect(await run('[{"id":1},{"id":2}]'), [1, 2]);
    });
  });
}
