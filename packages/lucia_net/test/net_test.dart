// FR-51 / FR-53: the client, through FakeTransport.

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

class User {
  User(this.name);
  factory User.fromJson(Map<String, dynamic> json) =>
      User(json['name'] as String);
  final String name;
}

class Crashes extends CrashReporter {
  final records = <String>[];
  final contexts = <Map<String, Object?>>[];
  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {
    records.add(reason ?? '$error');
    contexts.add(context);
  }
}

/// A store whose search runs as a restartable task.
class Search extends AsyncStore<String> {
  Search(this.net);
  final Net net;
  Future<void> find(String q) => restartable(
    find,
    () => load(
      () => net.get<String>(
        '/search',
        query: {'q': q},
        as: (j) => j['hit'] as String,
      ),
    ),
  );
}

const quickRetry = RetryPolicy(times: 2, delay: Duration(milliseconds: 1));

void main() {
  late FakeTransport fake;
  late MemorySink log;

  Net net({
    RetryPolicy retry = quickRetry,
    List<Interceptor> interceptors = const [],
    NetCache? cache,
    Duration timeout = const Duration(seconds: 5),
  }) => Net(
    baseUrl: 'https://api.test/v1',
    transport: fake,
    retry: retry,
    interceptors: interceptors,
    cache: cache,
    timeout: timeout,
    headers: {'X-App': 'shop'},
  );

  setUp(() {
    fake = FakeTransport();
    log = MemorySink();
    Lucia.logger = Logger(level: LogLevel.debug, sinks: [log]);
    Lucia.crashes = null;
  });

  group('requests', () {
    test('typed GET, URL joining, query, default headers', () async {
      fake.on('GET', '/v1/users/7', (_) => FakeResponse.json({'name': 'Ana'}));
      final user = await net().get(
        'users/7',
        query: {
          'fields': ['name', 'age'],
          'skip': null,
          'n': 1,
        },
        as: User.fromJson,
      );
      expect(user.name, 'Ana');
      final sent = fake.requests.single;
      expect(
        sent.url.toString(),
        'https://api.test/v1/users/7?fields=name&fields=age&n=1',
      );
      expect(sent.headers['accept'], 'application/json');
      expect(sent.headers['x-app'], 'shop');
    });

    test('a full URL is used as is; untyped GET returns JSON', () async {
      fake.on('GET', '/other', (_) => FakeResponse.json([1, 2]));
      expect(await net().get<Object?>('https://cdn.test/other'), [1, 2]);
      expect(fake.requests.single.url.host, 'cdn.test');
    });

    test('getList decodes each item', () async {
      fake.on(
        'GET',
        '/v1/users',
        (_) => FakeResponse.json([
          {'name': 'Ana'},
          {'name': 'Bo'},
        ]),
      );
      final users = await net().getList('/users', item: User.fromJson);
      expect(users.map((u) => u.name), ['Ana', 'Bo']);
    });

    test('JSON, form and bytes bodies', () async {
      fake.on('*', '/v1/**', (_) => FakeResponse.json({'name': 'ok'}));
      final n = net();
      await n.post<Object?>('/a', json: {'x': 1});
      await n.put<Object?>('/b', form: {'q': 'a b&c'});
      await n.patch<Object?>('/c', bytes: [1, 2, 3]);
      await n.delete<Object?>('/d');
      final [a, b, c, d] = fake.requests;
      expect(a.json, {'x': 1});
      expect(a.headers['content-type'], 'application/json; charset=utf-8');
      expect(b.text, 'q=a+b%26c');
      expect(b.headers['content-type'], startsWith('application/x-www-form'));
      expect(c.bytes, [1, 2, 3]);
      expect(d.method, 'DELETE');
      expect(d.bytes, isEmpty);
    });

    test('one body only', () {
      expect(
        () => NetRequest('POST', '/', json: {}, bytes: [1]),
        throwsArgumentError,
      );
    });

    test('multipart upload with fields and files, with progress', () async {
      fake.on('POST', '/v1/upload', (_) => FakeResponse.json({'name': 'ok'}));
      final progress = <int>[];
      await net().post<Object?>(
        '/upload',
        form: {'title': 'cat "pic"'},
        files: [
          FormFile(
            'photo',
            [1, 2, 3, 4],
            filename: 'cat.png',
            contentType: 'image/png',
          ),
        ],
        onSend: (sent, total) => progress.add(sent),
      );
      final sent = fake.requests.single;
      final type = sent.headers['content-type']!;
      expect(type, startsWith('multipart/form-data; boundary=lucia-'));
      final boundary = type.split('boundary=').last;
      final text = String.fromCharCodes(sent.bytes);
      expect(
        text,
        contains(
          'name="title"\r\n\r\ncat "pic"\r\n'.replaceAll('"pic"', '"pic"'),
        ),
      );
      expect(
        text,
        contains(
          'name="photo"; filename="cat.png"\r\ncontent-type: image/png\r\n\r\n\x01\x02\x03\x04\r\n',
        ),
      );
      expect(text, endsWith('--$boundary--\r\n'));
      expect(progress.last, sent.bytes.length); // total matches what was sent
    });

    test('download progress', () async {
      fake.on(
        'GET',
        '/v1/big',
        (_) => FakeResponse.bytes(List.filled(1000, 7)),
      );
      final seen = <(int, int?)>[];
      await net().send(
        NetRequest('GET', '/big', onReceive: (d, t) => seen.add((d, t))),
      );
      expect(seen.last, (1000, 1000));
    });
  });

  group('errors', () {
    test('only server, decode and unexpected errors are bugs', () {
      final url = Uri.parse('http://x/y');
      expect(NetOffline('GET', url, 'down').isBug, isFalse);
      expect(NetTimeout('GET', url, const Duration(seconds: 1)).isBug, isFalse);
      expect(NetCancelled('GET', url).isBug, isFalse);
      expect(NetHttpError('GET', url, 401, '', const {}).isBug, isFalse);
      expect(NetHttpError('GET', url, 503, '', const {}).isBug, isTrue);
      expect(
        NetDecodeError('GET', url, 'shape', StackTrace.empty).isBug,
        isTrue,
      );
    });

    test('HTTP status becomes NetHttpError with body and headers', () async {
      fake.on(
        'GET',
        '/v1/missing',
        (_) => FakeResponse.text('nope', status: 404),
      );
      await expectLater(
        net().get<Object?>('/missing'),
        throwsA(
          isA<NetHttpError>()
              .having((e) => e.status, 'status', 404)
              .having((e) => e.body, 'body', 'nope')
              .having((e) => e.isClientError, 'client', isTrue),
        ),
      );
    });

    test('bad JSON shape becomes NetDecodeError and is recorded', () async {
      final crashes = Crashes();
      Lucia.crashes = crashes;
      fake.on('GET', '/v1/me', (_) => FakeResponse.json({'name': 5}));
      await expectLater(
        net().get('/me', as: User.fromJson),
        throwsA(isA<NetDecodeError>()),
      );
      expect(crashes.contexts.single, {'method': 'GET', 'path': '/v1/me'});
    });

    test(
      'offline after retries; 4xx and offline are warnings, 5xx recorded',
      () async {
        final crashes = Crashes();
        Lucia.crashes = crashes;
        fake
          ..on('GET', '/v1/down', (_) => FakeResponse.offline())
          ..on('POST', '/v1/bad', (_) => FakeResponse.text('x', status: 422))
          ..on('POST', '/v1/boom', (_) => FakeResponse.text('x', status: 500));
        final n = net();
        await expectLater(n.get<Object?>('/down'), throwsA(isA<NetOffline>()));
        expect(fake.requests, hasLength(3)); // first try + 2 retries
        await expectLater(
          n.post<Object?>('/bad'),
          throwsA(isA<NetHttpError>()),
        );
        await expectLater(
          n.post<Object?>('/boom'),
          throwsA(isA<NetHttpError>()),
        );
        expect(crashes.records, ['POST /v1/boom: HTTP 500']);
        expect(crashes.contexts.single['status'], 500);
        final warns = log.records.where((r) => r.level == LogLevel.warn);
        expect(warns.map((r) => r.message), [
          'GET /v1/down: fake offline',
          'POST /v1/bad: HTTP 422',
        ]);
      },
    );

    test('logs never contain the query or headers', () async {
      fake.on('GET', '/v1/find', (_) => FakeResponse.json({}));
      await net().get<Object?>(
        '/find',
        query: {'email': 'ana@x.dev'},
        headers: {'Authorization': 'Bearer secret'},
      );
      final all = log.dump();
      expect(all, contains('GET /v1/find 200'));
      expect(all, isNot(contains('ana@x.dev')));
      expect(all, isNot(contains('secret')));
    });
  });

  group('retry', () {
    test('retries safe methods on 503, honours Retry-After 0', () async {
      var calls = 0;
      fake.on(
        'GET',
        '/v1/flaky',
        (_) => ++calls < 3
            ? FakeResponse.text(
                'busy',
                status: 503,
                headers: {'retry-after': '0'},
              )
            : FakeResponse.json({'name': 'ok'}),
      );
      expect((await net().get('/flaky', as: User.fromJson)).name, 'ok');
      expect(calls, 3);
    });

    test('never retries POST, nor 4xx', () async {
      fake
        ..on('POST', '/v1/pay', (_) => FakeResponse.offline())
        ..on('GET', '/v1/nf', (_) => FakeResponse.text('', status: 404));
      await expectLater(
        net().post<Object?>('/pay'),
        throwsA(isA<NetOffline>()),
      );
      await expectLater(
        net().get<Object?>('/nf'),
        throwsA(isA<NetHttpError>()),
      );
      expect(fake.requests, hasLength(2));
    });

    test('RetryPolicy(times: 0) means one try', () async {
      fake.on('GET', '/v1/down', (_) => FakeResponse.offline());
      await expectLater(
        net(retry: const RetryPolicy(times: 0)).get<Object?>('/down'),
        throwsA(isA<NetOffline>()),
      );
      expect(fake.requests, hasLength(1));
    });
  });

  group('cancel and timeout', () {
    test('CancelToken', () async {
      fake.on(
        'GET',
        '/v1/slow',
        (_) => FakeResponse.json({}, delay: const Duration(seconds: 5)),
      );
      final cancel = CancelToken();
      final call = net().get<Object?>('/slow', cancel: cancel);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      cancel.cancel();
      await expectLater(call, throwsA(isA<NetCancelled>()));
      // A cancelled token stops new calls at once.
      await expectLater(
        net().get<Object?>('/slow', cancel: cancel),
        throwsA(isA<NetCancelled>()),
      );
      expect(fake.requests, hasLength(1));
    });

    test('timeout covers the whole call and is not retried forever', () async {
      fake.on(
        'GET',
        '/v1/slow',
        (_) => FakeResponse.json({}, delay: const Duration(seconds: 5)),
      );
      final clock = Stopwatch()..start();
      await expectLater(
        net(timeout: const Duration(milliseconds: 30)).get<Object?>('/slow'),
        throwsA(isA<NetTimeout>()),
      );
      expect(fake.requests, hasLength(3)); // GET is retried after a timeout
      expect(clock.elapsed, lessThan(const Duration(seconds: 2)));
    });

    test(
      'a restarted store task cancels its request; the new one wins',
      () async {
        fake.on(
          'GET',
          '/v1/search',
          (r) => FakeResponse.json(
            {'hit': 'hit ${r.url.queryParameters['q']}'},
            delay: Duration(
              milliseconds: r.url.queryParameters['q'] == 'a' ? 200 : 10,
            ),
          ),
        );
        final store = Search(net());
        final first = store.find('a');
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await store.find('ab');
        await first;
        expect(store.state, isA<AsyncData<String>>());
        expect(store.state.data, 'hit ab');
        expect(log.dump(), contains('GET /v1/search cancelled'));
        store.dispose();
      },
    );

    test('disposing the store cancels its request', () async {
      fake.on(
        'GET',
        '/v1/search',
        (_) =>
            FakeResponse.json({'hit': 'x'}, delay: const Duration(seconds: 5)),
      );
      final store = Search(net());
      final run = store.find('a');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      store.dispose();
      await run;
      expect(log.dump(), contains('GET /v1/search cancelled'));
    });
  });

  group('interceptors', () {
    test('AuthInterceptor adds the token and refreshes once on 401', () async {
      var token = 'old';
      var refreshes = 0;
      fake.on(
        'GET',
        '/v1/me',
        (r) => r.headers['authorization'] == 'Bearer new'
            ? FakeResponse.json({'name': 'Ana'})
            : FakeResponse.text('expired', status: 401),
      );
      final n = net(
        interceptors: [
          AuthInterceptor(
            token: () => token,
            refresh: () async {
              refreshes++;
              await Future<void>.delayed(const Duration(milliseconds: 5));
              token = 'new';
              return true;
            },
          ),
        ],
      );
      // Two calls failing together share one refresh.
      final users = await Future.wait([
        n.get('/me', as: User.fromJson),
        n.get('/me', as: User.fromJson),
      ]);
      expect(users.map((u) => u.name), ['Ana', 'Ana']);
      expect(refreshes, 1);
    });

    test('a failed refresh fails with the 401; no loop', () async {
      fake.on(
        'GET',
        '/v1/me',
        (_) => FakeResponse.text('expired', status: 401),
      );
      final n = net(
        interceptors: [
          AuthInterceptor(token: () => 't', refresh: () async => false),
        ],
      );
      await expectLater(
        n.get<Object?>('/me'),
        throwsA(isA<NetHttpError>().having((e) => e.status, 's', 401)),
      );
      expect(fake.requests, hasLength(1));
    });

    test('a refresh that does not help is tried once only', () async {
      fake.on(
        'GET',
        '/v1/me',
        (_) => FakeResponse.text('expired', status: 401),
      );
      var refreshes = 0;
      final n = net(
        interceptors: [
          AuthInterceptor(
            token: () => 't',
            refresh: () async => ++refreshes > 0,
          ),
        ],
      );
      await expectLater(n.get<Object?>('/me'), throwsA(isA<NetHttpError>()));
      expect(refreshes, 1);
      expect(fake.requests, hasLength(2));
    });

    test('onRequest and onResponse run in order', () async {
      fake.on(
        'GET',
        '/v1/x',
        (r) => FakeResponse.json({'name': r.headers['x-id']}),
      );
      final n = net(interceptors: [_RequestId('1'), _RequestId('2')]);
      final r = await n.send(NetRequest('GET', '/x'));
      expect(r.json, {'name': '2'});
      expect(r.headers['x-seen'], '1,2');
    });
  });

  group('cache', () {
    test('maxAge answers from the cache without a call', () async {
      fake.on('GET', '/v1/c', (_) => FakeResponse.json({'name': 'Ana'}));
      final n = net(cache: MemoryNetCache());
      await n.get('/c', as: User.fromJson);
      final again = await n.send(
        NetRequest('GET', '/c', maxAge: const Duration(minutes: 1)),
      );
      expect(again.fromCache, isTrue);
      expect(fake.requests, hasLength(1));
    });

    test('Cache-Control max-age from the server', () async {
      fake.on(
        'GET',
        '/v1/c',
        (_) => FakeResponse.json(
          {'name': 'Ana'},
          headers: {'cache-control': 'max-age=60'},
        ),
      );
      final n = net(cache: MemoryNetCache());
      await n.get<Object?>('/c');
      await n.get<Object?>('/c');
      expect(fake.requests, hasLength(1));
    });

    test('ETag revalidation: 304 reuses the body', () async {
      fake.on(
        'GET',
        '/v1/c',
        (r) => r.headers['if-none-match'] == '"v1"'
            ? FakeResponse.bytes(const [], status: 304)
            : FakeResponse.json({'name': 'Ana'}, headers: {'etag': '"v1"'}),
      );
      final n = net(cache: MemoryNetCache());
      await n.get('/c', as: User.fromJson);
      final user = await n.get('/c', as: User.fromJson);
      expect(user.name, 'Ana');
      expect(fake.requests.last.headers['if-none-match'], '"v1"');
      expect(log.dump(), contains('304'));
    });

    test('offline: an old cached answer is used, marked stale', () async {
      var online = true;
      fake.on(
        'GET',
        '/v1/c',
        (_) => online
            ? FakeResponse.json({'name': 'Ana'})
            : FakeResponse.offline(),
      );
      final n = net(cache: MemoryNetCache());
      await n.get<Object?>('/c');
      online = false;
      final r = await n.send(NetRequest('GET', '/c'));
      expect(r.stale, isTrue);
      expect(r.json, {'name': 'Ana'});
    });

    test(
      'no-store is not kept; MemoryNetCache drops the least recent',
      () async {
        fake.on(
          'GET',
          '/v1/**',
          (r) => FakeResponse.json(
            {},
            headers: r.url.path.endsWith('s')
                ? {'cache-control': 'no-store'}
                : {},
          ),
        );
        final cache = MemoryNetCache(maxEntries: 2);
        final n = net(cache: cache);
        await n.get<Object?>('/s');
        expect(cache.length, 0);
        await n.get<Object?>('/a');
        await n.get<Object?>('/b');
        await cache.read('https://api.test/v1/a'); // a is now recent
        await n.get<Object?>('/c');
        expect(await cache.read('https://api.test/v1/b'), isNull);
        expect(await cache.read('https://api.test/v1/a'), isNotNull);
      },
    );

    test('CacheEntry JSON round trip', () {
      final e = CacheEntry(
        status: 200,
        headers: {'etag': 'x'},
        body: [1, 2],
        storedAt: DateTime(2026),
      );
      final back = CacheEntry.fromJson(e.toJson());
      expect(back.body, [1, 2]);
      expect(back.etag, 'x');
      expect(back.storedAt, DateTime(2026));
    });
  });

  test('stream: body arrives in pieces; close closes the transport', () async {
    fake.on('GET', '/v1/file', (_) => FakeResponse.bytes(List.filled(10, 1)));
    final n = net();
    final s = await n.stream(NetRequest('GET', '/file'));
    expect(s.status, 200);
    expect(await s.body.fold<int>(0, (a, c) => a + c.length), 10);
    n.close();
    expect(fake.closed, isTrue);
  });
}

class _RequestId extends Interceptor {
  _RequestId(this.id);
  final String id;
  @override
  NetRequest onRequest(NetRequest request) =>
      request.copyWith(headers: {...request.headers, 'x-id': id});
  @override
  NetResponse onResponse(NetResponse response) => NetResponse(
    request: response.request,
    url: response.url,
    status: response.status,
    headers: {
      ...response.headers,
      'x-seen': [?response.headers['x-seen'], id].join(','),
    },
    bytes: response.bytes,
  );
}
