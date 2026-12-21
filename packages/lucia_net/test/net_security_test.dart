// Security fixes: response size limit (H4) and the multipart boundary.
// Runs on the VM and in the browser.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

/// Answers [chunks] (JSON-array bytes when [json]), declaring [declared]
/// as the content length (the real length by default, null for unknown).
/// Records whether the body was listened to and cancelled.
final class SizedTransport implements Transport {
  SizedTransport(
    this.chunks, {
    this.declared = -1,
    this.status = 200,
    this.json = false,
  });
  final List<List<int>> chunks;
  final int? declared;
  final int status;
  final bool json;
  var listened = false;
  var cancelled = false;
  var delivered = 0;
  TransportRequest? last;

  /// A JSON array body of about [bytes] bytes, in chunks of [step].
  factory SizedTransport.jsonOf(int bytes, {int step = 1024, int? declared}) {
    final body = utf8.encode('[${List.filled(bytes ~/ 2, '0').join(',')}]');
    return SizedTransport(
      [
        for (var i = 0; i < body.length; i += step)
          body.sublist(i, i + step > body.length ? body.length : i + step),
      ],
      declared: declared ?? body.length,
      json: true,
    );
  }

  int get length => chunks.fold(0, (n, c) => n + c.length);

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    last = request;
    late final StreamController<List<int>> body;
    body = StreamController<List<int>>(
      onListen: () async {
        listened = true;
        for (final chunk in chunks) {
          if (cancelled) return;
          delivered += chunk.length;
          body.add(chunk);
          await Future<void>.delayed(Duration.zero);
        }
        await body.close();
      },
      onCancel: () => cancelled = true,
    );
    return TransportResponse(
      status: status,
      headers: {
        'content-type': json
            ? 'application/json; charset=utf-8'
            : 'application/octet-stream',
      },
      body: body.stream,
      contentLength: declared == -1 ? length : declared,
    );
  }

  @override
  void close() {}
}

List<List<int>> kib(int count) => [
  for (var i = 0; i < count; i++) Uint8List(1024),
];

Matcher tooLarge(int limit) =>
    isA<NetTooLarge>().having((e) => e.limit, 'limit', limit);

void main() {
  setUp(() => Lucia.logger = Logger(level: LogLevel.off));

  group('maxResponseBytes', () {
    test('defaults to 32 MiB', () {
      expect(Net().maxResponseBytes, 32 * 1024 * 1024);
      expect(Net.defaultMaxResponseBytes, 32 * 1024 * 1024);
    });

    test('a content-length past the limit fails before the body', () async {
      final t = SizedTransport(kib(64));
      final net = Net(transport: t, maxResponseBytes: 16 * 1024);
      await expectLater(
        net.send(NetRequest('GET', '/big')),
        throwsA(tooLarge(16 * 1024)),
      );
      await Future<void>.delayed(Duration.zero);
      // Dropped unread: at most the first chunk was produced.
      expect(t.delivered, lessThanOrEqualTo(1024));
      expect(t.cancelled, isTrue);
      net.close();
    });

    test('an unknown length fails once the bytes pass the limit', () async {
      final t = SizedTransport(kib(64), declared: null);
      final net = Net(transport: t, maxResponseBytes: 16 * 1024);
      await expectLater(
        net.send(NetRequest('GET', '/big')),
        throwsA(tooLarge(16 * 1024)),
      );
      expect(t.cancelled, isTrue);
      expect(t.delivered, lessThanOrEqualTo(17 * 1024));
      net.close();
    });

    test('a body longer than its content-length is cut at the limit', () async {
      final t = SizedTransport(kib(64), declared: 4 * 1024);
      final net = Net(transport: t, maxResponseBytes: 16 * 1024);
      await expectLater(
        net.send(NetRequest('GET', '/lies')),
        throwsA(tooLarge(16 * 1024)),
      );
      expect(t.cancelled, isTrue);
      net.close();
    });

    test('a body within the limit is read; null means no limit', () async {
      final net = Net(
        transport: SizedTransport(kib(16)),
        maxResponseBytes: 16 * 1024,
      );
      expect((await net.send(NetRequest('GET', '/ok'))).bytes.length, 16384);
      final open = Net(
        transport: SizedTransport(kib(64), declared: null),
        maxResponseBytes: null,
      );
      expect((await open.send(NetRequest('GET', '/ok'))).bytes.length, 65536);
      net.close();
      open.close();
    });

    test('the limit is not retried', () async {
      var sends = 0;
      final t = SizedTransport(kib(64), declared: null);
      final net = Net(
        transport: _Counting(t, () => sends++),
        maxResponseBytes: 1024,
      );
      await expectLater(net.get<Object?>('/big'), throwsA(isA<NetTooLarge>()));
      expect(sends, 1);
      net.close();
    });

    test('error bodies are limited too', () async {
      final t = SizedTransport(kib(64), declared: null, status: 500);
      final net = Net(
        transport: t,
        maxResponseBytes: 1024,
        retry: const RetryPolicy(times: 0),
      );
      await expectLater(net.get<Object?>('/fail'), throwsA(tooLarge(1024)));
      net.close();
    });

    test('HEAD with a large content-length is fine', () async {
      final t = SizedTransport(const [], declared: 1 << 30);
      final net = Net(transport: t, maxResponseBytes: 1024);
      final response = await net.send(NetRequest('HEAD', '/file'));
      expect(response.bytes, isEmpty);
      net.close();
    });

    group('typed (JSON decoded while read)', () {
      test('known length past the limit', () async {
        final t = SizedTransport.jsonOf(64 * 1024);
        final net = Net(transport: t, maxResponseBytes: 16 * 1024);
        await expectLater(
          net.get<Object?>('/list'),
          throwsA(tooLarge(16 * 1024)),
        );
        net.close();
      });

      test('unknown length past the limit', () async {
        final t = SizedTransport.jsonOf(64 * 1024);
        final net = Net(
          transport: SizedTransport(t.chunks, declared: null, json: true),
          maxResponseBytes: 16 * 1024,
        );
        await expectLater(
          net.get<Object?>('/list'),
          throwsA(tooLarge(16 * 1024)),
        );
        net.close();
      });

      test('a short content-length that overflows past the limit', () async {
        final full = SizedTransport.jsonOf(64 * 1024);
        final net = Net(
          transport: SizedTransport(full.chunks, declared: 2048, json: true),
          maxResponseBytes: 16 * 1024,
        );
        await expectLater(
          net.get<Object?>('/list'),
          throwsA(tooLarge(16 * 1024)),
        );
        net.close();
      });

      test('within the limit decodes', () async {
        final net = Net(
          transport: SizedTransport.jsonOf(8 * 1024),
          maxResponseBytes: 16 * 1024,
        );
        expect(await net.get<Object?>('/list'), hasLength(4096));
        net.close();
      });
    });

    test('NetRequest.maxResponseBytes overrides the client', () async {
      final net = Net(
        transport: SizedTransport(kib(64), declared: null),
        maxResponseBytes: 1024,
      );
      final big = await net.send(
        NetRequest('GET', '/big', maxResponseBytes: 1 << 20),
      );
      expect(big.bytes.length, 65536);
      final small = Net(transport: SizedTransport(kib(4)));
      await expectLater(
        small.send(NetRequest('GET', '/x', maxResponseBytes: 2048)),
        throwsA(tooLarge(2048)),
      );
      // Kept through copyWith (interceptors use it).
      expect(
        NetRequest(
          'GET',
          '/x',
          maxResponseBytes: 5,
        ).copyWith(path: '/y').maxResponseBytes,
        5,
      );
      net.close();
      small.close();
    });

    test('streams ignore the client limit, honour the per-call one', () async {
      final net = Net(
        transport: SizedTransport(kib(64), declared: null),
        maxResponseBytes: 1024,
      );
      final whole = await net.stream(NetRequest('GET', '/dl'));
      expect(await whole.body.fold<int>(0, (n, c) => n + c.length), 65536);

      final t = SizedTransport(kib(64), declared: null);
      final limited = Net(transport: t);
      final stream = await limited.stream(
        NetRequest('GET', '/dl', maxResponseBytes: 8 * 1024),
      );
      var got = 0;
      await expectLater(
        stream.body.forEach((c) => got += c.length),
        throwsA(tooLarge(8 * 1024)),
      );
      expect(got, lessThanOrEqualTo(8 * 1024));
      expect(t.cancelled, isTrue);
      net.close();
      limited.close();
    });
  });

  test('multipart boundaries differ per request', () async {
    final t = SizedTransport(const []);
    final net = Net(transport: t);
    final boundaries = <String>{};
    for (var i = 0; i < 20; i++) {
      await net.send(
        NetRequest(
          'POST',
          '/up',
          files: [
            FormFile('f', const [1, 2, 3], filename: 'a.bin'),
          ],
        ),
      );
      final type = t.last!.headers['content-type']!;
      final boundary = type.split('boundary=').last;
      expect(boundary, matches(RegExp(r'^lucia-[0-9a-z]{24}$')));
      boundaries.add(boundary);
    }
    expect(boundaries, hasLength(20));
    net.close();
  });
}

final class _Counting implements Transport {
  _Counting(this.inner, this.onSend);
  final Transport inner;
  final void Function() onSend;

  @override
  Future<TransportResponse> send(TransportRequest request) {
    onSend();
    return inner.send(request);
  }

  @override
  void close() {}
}
