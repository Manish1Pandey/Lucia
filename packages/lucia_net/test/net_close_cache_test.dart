// Regression tests: Net.close() while a call waits on its cache read or on
// an async onError interceptor fails it with NetCancelled; a closed Net
// never serves a stale cached answer.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

/// A MemoryNetCache whose reads wait on [gate] once it is set.
final class _GatedCache implements NetCache {
  final MemoryNetCache inner = MemoryNetCache();
  Completer<void>? gate;
  final Completer<void> reading = Completer<void>();

  @override
  Future<CacheEntry?> read(String key) async {
    final g = gate;
    if (g != null) {
      if (!reading.isCompleted) reading.complete();
      await g.future;
    }
    return inner.read(key);
  }

  @override
  Future<void> write(String key, CacheEntry entry) => inner.write(key, entry);

  @override
  Future<void> remove(String key) => inner.remove(key);

  @override
  Future<void> clear() => inner.clear();
}

/// A MemoryNetCache whose [gateRead]-th read (counting from 1) waits on
/// [gate].
final class _NthReadGatedCache implements NetCache {
  _NthReadGatedCache(this.gateRead);

  final int gateRead;
  final MemoryNetCache inner = MemoryNetCache();
  final Completer<void> gate = Completer<void>();
  final Completer<void> reading = Completer<void>();
  int reads = 0;

  @override
  Future<CacheEntry?> read(String key) async {
    reads++;
    if (reads == gateRead) {
      reading.complete();
      await gate.future;
    }
    return inner.read(key);
  }

  @override
  Future<void> write(String key, CacheEntry entry) => inner.write(key, entry);

  @override
  Future<void> remove(String key) => inner.remove(key);

  @override
  Future<void> clear() => inner.clear();
}

final class _SlowOnError extends Interceptor {
  final Completer<void> gate = Completer<void>();
  final Completer<void> entered = Completer<void>();

  @override
  Future<NetRequest?> onError(NetError error, NetRequest request) async {
    if (!entered.isCompleted) entered.complete();
    await gate.future;
    return null;
  }
}

void main() {
  test('close() during the cache read fails with NetCancelled, not stale',
      () async {
    var calls = 0;
    // After the first answer the transport is gone, as a closed one is.
    final fake = FakeTransport()
      ..on('GET', '/x', (_) {
        calls++;
        return calls == 1
            ? FakeResponse.json({'v': 1})
            : FakeResponse.offline();
      });
    final cache = _GatedCache();
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      cache: cache,
      retry: const RetryPolicy(times: 0),
    );
    await net.send(NetRequest('GET', '/x'));
    cache.gate = Completer<void>();
    final future = net.send(NetRequest('GET', '/x'));
    await cache.reading.future;
    net.close();
    cache.gate!.complete();
    await expectLater(future, throwsA(isA<NetCancelled>()));
    expect(calls, 1, reason: 'nothing is sent after close()');
  });

  test('close() during an async onError does not serve stale cache',
      () async {
    var calls = 0;
    final fake = FakeTransport()
      ..on('GET', '/x', (_) {
        calls++;
        return calls == 1
            ? FakeResponse.json({'v': 1})
            : FakeResponse.offline();
      });
    final slow = _SlowOnError();
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      cache: MemoryNetCache(),
      interceptors: [slow],
      retry: const RetryPolicy(times: 0),
    );
    await net.send(NetRequest('GET', '/x'));
    final future = net.send(NetRequest('GET', '/x'));
    await slow.entered.future;
    net.close();
    slow.gate.complete();
    await expectLater(future, throwsA(isA<NetCancelled>()));
  });

  test('close() during the stale fallback cache read fails with '
      'NetCancelled', () async {
    var calls = 0;
    final fake = FakeTransport()
      ..on('GET', '/x', (_) {
        calls++;
        return calls == 1
            ? FakeResponse.json({'v': 1})
            : FakeResponse.offline();
      });
    // Read 1: first call. Read 2: second call's cache lookup. Read 3: the
    // second call's stale fallback after the transport went offline.
    final cache = _NthReadGatedCache(3);
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      cache: cache,
      retry: const RetryPolicy(times: 0),
    );
    await net.send(NetRequest('GET', '/x'));
    final future = net.send(NetRequest('GET', '/x'));
    await cache.reading.future;
    net.close();
    cache.gate.complete();
    await expectLater(future, throwsA(isA<NetCancelled>()));
  });

  test('an open Net still serves stale cache when offline', () async {
    var calls = 0;
    final fake = FakeTransport()
      ..on('GET', '/x', (_) {
        calls++;
        return calls == 1
            ? FakeResponse.json({'v': 1})
            : FakeResponse.offline();
      });
    final net = Net(
      baseUrl: 'https://x.test',
      transport: fake,
      cache: MemoryNetCache(),
      retry: const RetryPolicy(times: 0),
    );
    await net.send(NetRequest('GET', '/x'));
    final r = await net.send(NetRequest('GET', '/x'));
    expect(r.fromCache, isTrue);
    expect(r.stale, isTrue);
  });
}
