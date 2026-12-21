// FR-51 regression tests for findings B1-B6 of the lucia_net comparison
// (whole-body reads, cancellable retry waits, retry predicate, stale-token
// 401s, onError after a re-send, stream() with interceptors and retry) and
// the overall call deadline. Runs on the VM and in the browser.
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

/// Answers [chunks] chunks of [size] bytes, each byte its chunk number,
/// with [declared] as the content length (the real length by default).
final class ChunkedTransport implements Transport {
  ChunkedTransport(this.chunks, this.size, {this.declared = -1});
  final int chunks;
  final int size;
  final int? declared;

  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      TransportResponse(
        status: 200,
        headers: const {'content-type': 'application/octet-stream'},
        body: Stream.fromIterable([
          for (var i = 0; i < chunks; i++)
            Uint8List(size)..fillRange(0, size, i),
        ]),
        contentLength: declared == -1 ? chunks * size : declared,
      );

  @override
  void close() {}
}

/// A store whose load runs as a restartable task.
class Loader extends AsyncStore<Object?> {
  Loader(this.net);
  final Net net;
  Future<void> fetch(String path) =>
      restartable(fetch, () => load(() => net.get<Object?>(path)));
}

class Spy extends Interceptor {
  Spy(this.seen);
  final List<String> seen;

  @override
  NetRequest onRequest(NetRequest request) {
    seen.add('req');
    return request;
  }

  @override
  NetRequest? onError(NetError error, NetRequest request) {
    seen.add(request.resent ? 'err(resent)' : 'err');
    return null;
  }
}

void main() {
  late FakeTransport fake;

  setUp(() {
    fake = FakeTransport();
    Lucia.logger = Logger(level: LogLevel.off);
  });

  Net net({
    RetryPolicy retry = const RetryPolicy(
      times: 2,
      delay: Duration(milliseconds: 1),
    ),
    List<Interceptor> interceptors = const [],
    Duration timeout = const Duration(seconds: 5),
    Duration deadline = const Duration(seconds: 60),
    Transport? transport,
  }) => Net(
    baseUrl: 'https://api.test',
    transport: transport ?? fake,
    retry: retry,
    interceptors: interceptors,
    timeout: timeout,
    deadline: deadline,
  );

  group('B1 whole-body reads', () {
    test('chunks are joined once into a Uint8List', () async {
      final progress = <(int, int?)>[];
      final r = await net(transport: ChunkedTransport(80, 65536)).send(
        NetRequest('GET', '/big', onReceive: (d, t) => progress.add((d, t))),
      );
      expect(r.bytes, isA<Uint8List>());
      expect(r.bytes, hasLength(80 * 65536));
      for (var i = 0; i < 80; i++) {
        expect(r.bytes[i * 65536], i);
        expect(r.bytes[i * 65536 + 65535], i);
      }
      expect(progress, hasLength(80));
      expect(progress.last, (80 * 65536, 80 * 65536));
    });

    test('a body longer or shorter than its content-length', () async {
      for (final declared in [100, 5000, null]) {
        final r = await net(
          transport: ChunkedTransport(3, 1000, declared: declared),
        ).send(NetRequest('GET', '/odd'));
        expect(r.bytes, isA<Uint8List>());
        expect(r.bytes, [
          for (var i = 0; i < 3; i++) ...List.filled(1000, i),
        ], reason: 'declared $declared');
      }
    });

    test('one chunk of unknown length is returned without a copy', () async {
      final r = await net(
        transport: ChunkedTransport(1, 1000, declared: null),
      ).send(NetRequest('GET', '/one'));
      expect(r.bytes, isA<Uint8List>());
      expect(r.bytes, hasLength(1000));
    });
  });

  group('B2 cancellable retry wait', () {
    test('a CancelToken ends the wait at once', () async {
      fake.on('GET', '/busy', (_) => FakeResponse.text('busy', status: 503));
      final n = net(
        retry: const RetryPolicy(times: 2, delay: Duration(seconds: 2)),
      );
      final cancel = CancelToken();
      final clock = Stopwatch()..start();
      final call = n.get<Object?>('/busy', cancel: cancel);
      await Future<void>.delayed(const Duration(milliseconds: 50));
      cancel.cancel();
      await expectLater(call, throwsA(isA<NetCancelled>()));
      expect(clock.elapsedMilliseconds, lessThan(1000));
      expect(fake.requests, hasLength(1));
    });

    test('a task restart ends the wait at once', () async {
      fake
        ..on('GET', '/busy', (_) => FakeResponse.text('busy', status: 503))
        ..on('GET', '/ok', (_) => FakeResponse.json('ok'));
      final store = Loader(
        net(retry: const RetryPolicy(times: 2, delay: Duration(seconds: 2))),
      );
      final clock = Stopwatch()..start();
      final first = store.fetch('/busy');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await store.fetch('/ok');
      await first;
      expect(clock.elapsedMilliseconds, lessThan(1000));
      expect(store.state, const AsyncData<Object?>('ok'));
      expect(fake.requests.where((r) => r.url.path == '/busy'), hasLength(1));
      store.dispose();
    });
  });

  group('B3 retry predicate', () {
    test('500 is not retried by default', () async {
      fake.on('GET', '/boom', (_) => FakeResponse.text('x', status: 500));
      await expectLater(
        net().get<Object?>('/boom'),
        throwsA(isA<NetHttpError>().having((e) => e.status, 'status', 500)),
      );
      expect(fake.requests, hasLength(1));
    });

    test('retry.when can add 500 for GET', () async {
      var hits = 0;
      fake.on(
        'GET',
        '/flaky',
        (_) => ++hits < 3
            ? FakeResponse.text('x', status: 500)
            : FakeResponse.json({'ok': true}),
      );
      final n = net(
        retry: RetryPolicy(
          times: 2,
          delay: const Duration(milliseconds: 1),
          when: (error) =>
              Net.defaultRetryWhen(error) ||
              (error is NetHttpError &&
                  error.status == 500 &&
                  error.method == 'GET'),
        ),
      );
      expect(await n.get<Object?>('/flaky'), {'ok': true});
      expect(hits, 3);
    });

    test('POST is not retried unless retry.when opts in', () async {
      fake.on('POST', '/pay', (_) => FakeResponse.text('x', status: 503));
      await expectLater(
        net().post<Object?>('/pay', json: {'a': 1}),
        throwsA(isA<NetHttpError>()),
      );
      expect(fake.requests, hasLength(1));
      fake.requests.clear();
      await expectLater(
        net(
          retry: RetryPolicy(
            times: 2,
            delay: const Duration(milliseconds: 1),
            when: (e) => e is NetHttpError && e.status == 503,
          ),
        ).post<Object?>('/pay', json: {'a': 1}),
        throwsA(isA<NetHttpError>()),
      );
      expect(fake.requests, hasLength(3));
      expect(fake.requests.every((r) => r.text == '{"a":1}'), isTrue);
    });

    test('the default predicate', () {
      final url = Uri.parse('https://api.test/');
      NetHttpError http(int status, [String method = 'GET']) =>
          NetHttpError(method, url, status, '', const {});
      for (final status in [429, 502, 503, 504]) {
        for (final method in ['GET', 'HEAD', 'PUT', 'DELETE', 'OPTIONS']) {
          expect(Net.defaultRetryWhen(http(status, method)), isTrue);
        }
        expect(Net.defaultRetryWhen(http(status, 'POST')), isFalse);
        expect(Net.defaultRetryWhen(http(status, 'PATCH')), isFalse);
      }
      for (final status in [400, 401, 404, 500, 501]) {
        expect(Net.defaultRetryWhen(http(status)), isFalse);
      }
      expect(Net.defaultRetryWhen(NetOffline('GET', url, 'x')), isTrue);
      expect(Net.defaultRetryWhen(NetOffline('POST', url, 'x')), isFalse);
      expect(
        Net.defaultRetryWhen(
          NetTimeout('GET', url, const Duration(seconds: 1)),
        ),
        isTrue,
      );
      expect(Net.defaultRetryWhen(NetCancelled('GET', url)), isFalse);
      expect(Net.defaultRetryWhen(StateError('not a NetError')), isFalse);
    });

    test('a RetryPolicy without when keeps the default rule', () async {
      fake.on('GET', '/busy', (_) => FakeResponse.text('x', status: 503));
      fake.on('POST', '/busy', (_) => FakeResponse.text('x', status: 503));
      final n = net(
        retry: const RetryPolicy(times: 2, delay: Duration(milliseconds: 1)),
      );
      await expectLater(n.get<Object?>('/busy'), throwsA(isA<NetHttpError>()));
      expect(fake.requests, hasLength(3));
      fake.requests.clear();
      await expectLater(
        n.post<Object?>('/busy', json: {'a': 1}),
        throwsA(isA<NetHttpError>()),
      );
      expect(fake.requests, hasLength(1));
    });

    test(
      'retry.when sees the NetError and may refuse a default retry',
      () async {
        fake.on('GET', '/busy', (_) => FakeResponse.text('x', status: 503));
        final seen = <Object>[];
        await expectLater(
          net(
            retry: RetryPolicy(
              times: 2,
              delay: const Duration(milliseconds: 1),
              when: (error) {
                seen.add(error);
                return false;
              },
            ),
          ).get<Object?>('/busy'),
          throwsA(isA<NetHttpError>()),
        );
        expect(fake.requests, hasLength(1));
        expect(
          seen.single,
          isA<NetHttpError>().having((e) => e.status, 'status', 503),
        );
      },
    );

    test('a retry.when that throws: the call fails with its NetError, not '
        'retried', () async {
      fake.on('GET', '/busy', (_) => FakeResponse.text('x', status: 503));
      await expectLater(
        net(
          retry: RetryPolicy(
            times: 2,
            delay: const Duration(milliseconds: 1),
            when: (_) => throw StateError('bug in when'),
          ),
        ).get<Object?>('/busy'),
        throwsA(isA<NetHttpError>()),
      );
      expect(fake.requests, hasLength(1));
    });
  });

  group('deadline', () {
    test('retries stop at the deadline; the last attempt is cut', () async {
      fake.on(
        'GET',
        '/dead',
        (_) => FakeResponse.json('late', delay: const Duration(seconds: 10)),
      );
      final n = net(
        timeout: const Duration(milliseconds: 100),
        deadline: const Duration(milliseconds: 250),
        retry: const RetryPolicy(times: 5, delay: Duration(milliseconds: 10)),
      );
      final clock = Stopwatch()..start();
      await expectLater(n.get<Object?>('/dead'), throwsA(isA<NetTimeout>()));
      // 100 ms, wait 10, 100 ms, wait 20, the 20 ms left; a wait of 40
      // would pass the deadline.
      expect(fake.requests, hasLength(3));
      expect(clock.elapsedMilliseconds, lessThan(600));
    });

    test('the deadline is never shorter than the call timeout', () async {
      fake.on(
        'GET',
        '/slowish',
        (_) =>
            FakeResponse.json('done', delay: const Duration(milliseconds: 150)),
      );
      final n = net(deadline: const Duration(milliseconds: 50));
      expect(await n.get<Object?>('/slowish'), 'done');
    });

    test('the defaults: 30 s timeout, 60 s deadline', () {
      final n = Net(transport: fake);
      expect(n.timeout, const Duration(seconds: 30));
      expect(n.deadline, const Duration(seconds: 60));
    });
  });

  group('B4 AuthInterceptor and stale tokens', () {
    test(
      'a 401 for a token replaced meanwhile re-sends without a refresh',
      () async {
        var token = 'old';
        var refreshes = 0;
        FakeResponse answer(FakeRequest r) {
          if (r.headers['authorization'] == 'Bearer new') {
            return FakeResponse.json({'ok': r.url.path});
          }
          return FakeResponse.text(
            'expired',
            status: 401,
            delay: r.url.path == '/slow'
                ? const Duration(milliseconds: 200)
                : Duration.zero,
          );
        }

        fake
          ..on('GET', '/fast', answer)
          ..on('GET', '/slow', answer);
        final n = net(
          interceptors: [
            AuthInterceptor(
              token: () => token,
              refresh: () async {
                refreshes++;
                await Future<void>.delayed(const Duration(milliseconds: 30));
                token = 'new';
                return true;
              },
            ),
          ],
        );
        final results = await Future.wait([
          n.get<Object?>('/fast'),
          n.get<Object?>('/slow'),
        ]);
        expect(results, [
          {'ok': '/fast'},
          {'ok': '/slow'},
        ]);
        expect(refreshes, 1);
        expect(fake.requests, hasLength(4));
      },
    );

    test('ten parallel 401s share one refresh', () async {
      var token = 'old';
      var refreshes = 0;
      fake.on(
        'GET',
        '/me',
        (r) => r.headers['authorization'] == 'Bearer new'
            ? FakeResponse.json('me')
            : FakeResponse.text('expired', status: 401),
      );
      final n = net(
        interceptors: [
          AuthInterceptor(
            token: () => token,
            refresh: () async {
              refreshes++;
              await Future<void>.delayed(const Duration(milliseconds: 20));
              token = 'new';
              return true;
            },
          ),
        ],
      );
      final all = await Future.wait([
        for (var i = 0; i < 10; i++) n.get<Object?>('/me'),
      ]);
      expect(all, everyElement('me'));
      expect(refreshes, 1);
    });
  });

  group('B5 onError after a re-send', () {
    test('every interceptor hears the final failure; no third send', () async {
      fake.on('GET', '/secure', (_) => FakeResponse.text('no', status: 401));
      final seen = <String>[];
      var refreshes = 0;
      final n = net(
        interceptors: [
          Spy(seen),
          AuthInterceptor(
            token: () => 'bad',
            refresh: () async {
              refreshes++;
              return true;
            },
          ),
          Spy(seen),
        ],
      );
      await expectLater(
        n.get<Object?>('/secure'),
        throwsA(isA<NetHttpError>().having((e) => e.status, 'status', 401)),
      );
      // First failure: the first spy, then the auth interceptor recovers.
      // Second failure: both spies (and auth, which does not refresh again).
      expect(seen, [
        'req',
        'req',
        'err',
        'req',
        'req',
        'err(resent)',
        'err(resent)',
      ]);
      expect(refreshes, 1);
      expect(fake.requests, hasLength(2));
    });
  });

  group('B6 stream() with interceptors and retry', () {
    test('a 401 refreshes the token before any body byte', () async {
      var token = 'old';
      fake.on(
        'GET',
        '/file',
        (r) => r.headers['authorization'] == 'Bearer new'
            ? FakeResponse.bytes(const [1, 2, 3])
            : FakeResponse.text('expired', status: 401),
      );
      var refreshes = 0;
      final n = net(
        interceptors: [
          AuthInterceptor(
            token: () => token,
            refresh: () async {
              refreshes++;
              token = 'new';
              return true;
            },
          ),
        ],
      );
      final response = await n.stream(NetRequest('GET', '/file'));
      expect(response.status, 200);
      expect(await response.body.expand((c) => c).toList(), [1, 2, 3]);
      expect(refreshes, 1);
      expect(fake.requests, hasLength(2));
    });

    test('retry rules apply until the headers arrive', () async {
      var hits = 0;
      fake.on(
        'GET',
        '/file',
        (_) => ++hits == 1
            ? FakeResponse.text('busy', status: 503)
            : FakeResponse.bytes(const [9]),
      );
      final response = await net().stream(NetRequest('GET', '/file'));
      expect(await response.body.expand((c) => c).toList(), [9]);
      expect(hits, 2);
    });

    test('a final error still fails stream()', () async {
      fake.on('GET', '/gone', (_) => FakeResponse.text('gone', status: 404));
      await expectLater(
        net().stream(NetRequest('GET', '/gone')),
        throwsA(isA<NetHttpError>().having((e) => e.body, 'body', 'gone')),
      );
      expect(fake.requests, hasLength(1));
    });
  });
}
