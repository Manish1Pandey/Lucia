// The shared timeout timer, the cached charset lookup and the header copy
// made by AuthInterceptor: the fast paths keep the behaviour.
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

/// Runs [body] in a zone that records every timer longer than zero.
Future<T> withTimers<T>(List<Timer> timers, Future<T> Function() body) =>
    runZoned(
      body,
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration > Duration.zero) timers.add(timer);
          return timer;
        },
      ),
    );

/// Lets the microtask queue run dry.
Future<void> settle() => Future<void>.delayed(Duration.zero);

/// Remembers the request each call reached the transport with.
final class Seen extends Interceptor {
  final List<NetRequest> requests = [];

  @override
  NetRequest onRequest(NetRequest request) {
    requests.add(request);
    return request;
  }
}

void main() {
  late FakeTransport fake;

  setUp(() {
    fake = FakeTransport();
    Lucia.logger = Logger(level: LogLevel.off);
  });

  Net net({Duration timeout = const Duration(seconds: 5)}) => Net(
    baseUrl: 'https://api.test',
    transport: fake,
    timeout: timeout,
    retry: const RetryPolicy(times: 0),
  );

  group('shared timeout timer', () {
    test('back-to-back calls share one timer, stopped once idle', () async {
      fake.on('GET', '/a', (_) => FakeResponse.json({'ok': true}));
      final n = net();
      final timers = <Timer>[];
      await withTimers(timers, () async {
        for (var i = 0; i < 5; i++) {
          expect(await n.get<Object?>('/a'), {'ok': true});
        }
      });
      expect(timers, hasLength(1));
      await settle();
      expect(timers.single.isActive, isFalse);
    });

    test('a single call leaves no timer once the microtasks ran', () async {
      fake.on('GET', '/a', (_) => FakeResponse.json(1));
      final n = net();
      final timers = <Timer>[];
      await withTimers(timers, () => n.get<Object?>('/a'));
      await settle();
      expect(timers, isNotEmpty);
      expect(timers.where((t) => t.isActive), isEmpty);
    });

    test('a failed call stops the timer too', () async {
      fake.on('GET', '/a', (_) => FakeResponse.json({}, status: 404));
      final n = net();
      final timers = <Timer>[];
      await withTimers(timers, () async {
        await expectLater(n.get<Object?>('/a'), throwsA(isA<NetHttpError>()));
      });
      await settle();
      expect(timers.where((t) => t.isActive), isEmpty);
    });

    test('a call after a reused timer times out at its own deadline', () async {
      fake
        ..on(
          'GET',
          '/first',
          (_) => FakeResponse.json(1, delay: const Duration(milliseconds: 60)),
        )
        ..on(
          'GET',
          '/hang',
          (_) => FakeResponse.json(2, delay: const Duration(seconds: 10)),
        );
      final n = net(timeout: const Duration(milliseconds: 150));
      expect(await n.get<Object?>('/first'), 1);
      final clock = Stopwatch()..start();
      await expectLater(n.get<Object?>('/hang'), throwsA(isA<NetTimeout>()));
      // The timer set for /first would fire 90 ms in; /hang has 150 ms.
      expect(clock.elapsedMilliseconds, greaterThanOrEqualTo(140));
      expect(clock.elapsedMilliseconds, lessThan(2000));
    });

    test('close during the idle hops stops the timer', () async {
      fake.on('GET', '/a', (_) => FakeResponse.json(1));
      final n = net();
      final timers = <Timer>[];
      await withTimers(timers, () => n.get<Object?>('/a'));
      n.close();
      expect(timers.where((t) => t.isActive), isEmpty);
    });
  });

  test('text follows each response charset (cached lookup)', () async {
    fake
      ..on(
        'GET',
        '/latin',
        (_) => FakeResponse.bytes(
          [0xE9],
          headers: {'content-type': 'text/plain; charset=iso-8859-1'},
        ),
      )
      ..on(
        'GET',
        '/utf',
        (_) => FakeResponse.bytes(
          utf8.encode('é'),
          headers: {'content-type': 'text/plain; charset=UTF-8'},
        ),
      );
    final n = net();
    for (var i = 0; i < 3; i++) {
      expect((await n.send(NetRequest('GET', '/latin'))).text, 'é');
      expect((await n.send(NetRequest('GET', '/utf'))).text, 'é');
    }
  });

  test('AuthInterceptor keeps the rest of the request', () async {
    fake.on('POST', '/items', (r) => FakeResponse.json(r.json));
    final seen = Seen();
    final n = Net(
      baseUrl: 'https://api.test',
      transport: fake,
      interceptors: [
        AuthInterceptor(token: () => 'abc', header: 'X-Token', scheme: ''),
        seen,
      ],
    );
    final cancel = CancelToken();
    final echoed = await n.send(
      NetRequest(
        'POST',
        '/items',
        query: {'q': 1},
        headers: {'X-Trace': 'on'},
        json: {'name': 'pen'},
        timeout: const Duration(seconds: 3),
        cancel: cancel,
        extra: {'k': 'v'},
      ),
    );
    expect(echoed.json, {'name': 'pen'});
    final sent = fake.requests.single;
    expect(sent.headers['x-token'], 'abc');
    expect(sent.headers['x-trace'], 'on');
    expect(sent.url.queryParameters, {'q': '1'});
    final copy = seen.requests.single;
    expect(copy.headers, {'x-trace': 'on', 'x-token': 'abc'});
    expect(copy.json, {'name': 'pen'});
    expect(copy.timeout, const Duration(seconds: 3));
    expect(copy.cancel, same(cancel));
    expect(copy.extra, {'k': 'v'});
    expect(copy.resent, isFalse);
    // The copy's headers are its own, as with copyWith.
    copy.headers['x-more'] = '1';
    expect(copy.headers['x-more'], '1');
  });

  group('retry wait', () {
    test('waits at least its delay, not much longer', () async {
      var hits = 0;
      fake.on(
        'GET',
        '/flaky',
        (_) => ++hits <= 2
            ? FakeResponse.text('busy', status: 503)
            : FakeResponse.json('ok'),
      );
      final n = Net(
        baseUrl: 'https://api.test',
        transport: fake,
        retry: const RetryPolicy(times: 2, delay: Duration(milliseconds: 20)),
      );
      final clock = Stopwatch()..start();
      expect(await n.get<Object?>('/flaky'), 'ok');
      // 20 + 40 ms of waits, never less; the bound above is loose (CI).
      expect(clock.elapsedMicroseconds, greaterThanOrEqualTo(60000));
      expect(clock.elapsedMilliseconds, lessThan(1000));
      expect(hits, 3);
    });

    testWidgets('on fake time it waits exactly its delay', (tester) async {
      var hits = 0;
      fake.on(
        'GET',
        '/flaky',
        (_) => ++hits <= 1
            ? FakeResponse.text('busy', status: 503)
            : FakeResponse.json('ok'),
      );
      final n = Net(
        baseUrl: 'https://api.test',
        transport: fake,
        retry: const RetryPolicy(times: 1, delay: Duration(milliseconds: 100)),
      );
      Object? result;
      unawaited(n.get<Object?>('/flaky').then((v) => result = v));
      await tester.pump();
      expect(hits, 1);
      await tester.pump(const Duration(milliseconds: 99));
      expect(hits, 1);
      await tester.pump(const Duration(milliseconds: 1));
      await tester.pump();
      expect(hits, 2);
      expect(result, 'ok');
      n.close();
    });
  });
}
