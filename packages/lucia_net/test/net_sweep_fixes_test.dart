// Regression tests for the lucia_net sweep: huge max-age, 206 in the
// cache, stale fallback after a URL-changing interceptor, the deadline
// counted from the start of the call, and multipart re-sends.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

final class AddKey extends Interceptor {
  @override
  NetRequest onRequest(NetRequest request) =>
      request.copyWith(query: {...request.query, 'key': 'k1'});
}

void main() {
  late FakeTransport fake;
  setUp(() => fake = FakeTransport());

  Net net({
    NetCache? cache,
    bool staleWhenOffline = false,
    List<Interceptor> interceptors = const [],
    Duration timeout = const Duration(seconds: 30),
    Duration deadline = const Duration(seconds: 60),
    RetryPolicy retry = const RetryPolicy(),
  }) => Net(
    baseUrl: 'https://api.test',
    transport: fake,
    cache: cache,
    staleWhenOffline: staleWhenOffline,
    interceptors: interceptors,
    timeout: timeout,
    deadline: deadline,
    retry: retry,
  );

  test('a huge cache-control max-age is served from the cache', () async {
    fake.on(
      'GET',
      '/x',
      (_) => FakeResponse.json(
        {'a': 1},
        headers: {'cache-control': 'max-age=99999999999999999999'},
      ),
    );
    final n = net(cache: MemoryNetCache());
    expect(await n.get<Object?>('/x'), {'a': 1});
    final again = await n.send(NetRequest('GET', '/x'));
    expect(again.fromCache, isTrue);
    expect(fake.requests, hasLength(1));
  });

  test('a 206 partial answer is not served for a plain GET', () async {
    fake.on('GET', '/f', (r) {
      if (r.headers['if-none-match'] == '"v1"') {
        return FakeResponse.bytes(const [], status: 304);
      }
      if (r.headers['range'] != null) {
        return FakeResponse.text('01', status: 206, headers: {'etag': '"v1"'});
      }
      return FakeResponse.text('0123456789', headers: {'etag': '"v1"'});
    });
    final n = net(cache: MemoryNetCache());
    final part = await n.send(
      NetRequest('GET', '/f', headers: {'range': 'bytes=0-1'}),
    );
    expect(part.status, 206);
    final full = await n.send(NetRequest('GET', '/f'));
    expect(full.status, 200);
    expect(full.text, '0123456789');
    expect(full.fromCache, isFalse);
  });

  test('the stale fallback finds entries after a URL-changing '
      'interceptor', () async {
    var offline = false;
    fake.on(
      'GET',
      '/x',
      (_) => offline ? FakeResponse.offline() : FakeResponse.json({'a': 1}),
    );
    final n = net(
      cache: MemoryNetCache(),
      staleWhenOffline: true,
      interceptors: [AddKey()],
      retry: const RetryPolicy(times: 0, delay: Duration.zero),
    );
    expect(await n.get<Object?>('/x'), {'a': 1});
    offline = true;
    final stale = await n.send(NetRequest('GET', '/x'));
    expect(stale.stale, isTrue);
    expect(stale.json, {'a': 1});
  });

  test('the deadline counts the first attempt', () async {
    fake.on(
      'GET',
      '/dead',
      (_) => FakeResponse.json('late', delay: const Duration(seconds: 10)),
    );
    final n = net(
      timeout: const Duration(milliseconds: 1000),
      deadline: const Duration(milliseconds: 2000),
      retry: const RetryPolicy(times: 5, delay: Duration(milliseconds: 10)),
    );
    final clock = Stopwatch()..start();
    await expectLater(
      n.send(NetRequest('GET', '/dead')),
      throwsA(isA<NetTimeout>()),
    );
    // Before the fix: about 3000 ms (the budget began after attempt 0).
    // Wide margins so a busy machine does not fail it.
    expect(clock.elapsedMilliseconds, lessThan(2600));
  });

  group('multipart re-sends', () {
    test('a retried PUT sends the file again', () async {
      var calls = 0;
      fake.on(
        'PUT',
        '/avatar',
        (_) => ++calls == 1
            ? FakeResponse.json({}, status: 503)
            : FakeResponse.json({'ok': true}),
      );
      final n = net(
        retry: const RetryPolicy(times: 2, delay: Duration(milliseconds: 1)),
      );
      final r = await n.send(
        NetRequest(
          'PUT',
          '/avatar',
          files: [
            FormFile('f', const [1, 2, 3], filename: 'a.bin'),
          ],
        ),
      );
      expect(r.status, 200);
      expect(fake.requests, hasLength(2));
      expect(fake.requests.last.bytes, containsAllInOrder(const [1, 2, 3]));
    });

    test(
      'an AuthInterceptor re-send after 401 works with FormFile.open',
      () async {
        var token = 'old';
        fake.on(
          'POST',
          '/upload',
          (r) => r.headers['authorization'] == 'Bearer old'
              ? FakeResponse.json({}, status: 401)
              : FakeResponse.json({'ok': true}),
        );
        final n = net(
          interceptors: [
            AuthInterceptor(
              token: () => token,
              refresh: () async {
                token = 'new';
                return true;
              },
            ),
          ],
        );
        var opened = 0;
        final r = await n.send(
          NetRequest(
            'POST',
            '/upload',
            files: [
              FormFile('a', const [1, 2, 3], filename: 'a.bin'),
              FormFile.open(
                'b',
                () {
                  opened++;
                  return Stream.value(const [4, 5]);
                },
                2,
                filename: 'b.bin',
              ),
            ],
          ),
        );
        expect(r.status, 200);
        expect(fake.requests, hasLength(2));
        expect(opened, 2);
      },
    );
  });
}
