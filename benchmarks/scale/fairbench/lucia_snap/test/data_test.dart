// Server-data tools (RIVAL_GAPS.md): CachedQuery (stale times, shared
// fetches, invalidation, polling, refetchStale, optimistic), PagedCell,
// Mutation.runOptimistic and SyncQueue.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

Future<void> wait([int ms = 0]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// A fake server: counts calls per key, answers when completed.
class Server {
  final calls = <Object?, int>{};
  final pending = <Completer<String>>[];
  bool manual = false;
  Object? failWith;

  Future<String> fetch(Object? key) {
    final n = calls[key] = (calls[key] ?? 0) + 1;
    if (failWith case final error?) return Future.error(error);
    if (!manual) return Future.value('$key#$n');
    final c = Completer<String>();
    pending.add(c);
    return c.future;
  }
}

/// Follows [store] like a widget would; returns the stop function.
void Function() follow(Readable<Object?> store) {
  void listener() {}
  store.addListener(listener);
  return () => store.removeListener(listener);
}

void main() {
  late RecordingObserver observer;
  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() => Lucia.observer = null);

  group('CachedQuery', () {
    test('first use fetches; same key shares the cell and the fetch', () async {
      final server = Server()..manual = true;
      final q = CachedQuery<int, String>(server.fetch);
      addTearDown(q.dispose);
      final a = q[1];
      final b = q[1];
      expect(identical(a, b), isTrue);
      expect(a.state, isA<AsyncLoading<String>>());
      expect(a.isFetching, isTrue);
      final f1 = q.fetch(1);
      final f2 = q.fetch(1);
      expect(server.calls[1], 1, reason: 'running fetch is shared');
      server.pending.single.complete('one');
      expect(await f1, 'one');
      expect(await f2, 'one');
      expect(a.state, const AsyncData('one'));
      expect(a.isFetching, isFalse);
    });

    test('fresh data is not fetched again; stale data is', () async {
      final server = Server();
      final q = CachedQuery<int, String>(
        server.fetch,
        staleAfter: const Duration(milliseconds: 40),
      );
      addTearDown(q.dispose);
      expect(await q.fetch(1), '1#1');
      expect(q[1].isStale, isFalse);
      expect(await q.fetch(1), '1#1');
      expect(server.calls[1], 1);
      await wait(60);
      expect(q[1].isStale, isTrue);
      expect(await q.fetch(1), '1#2');
    });

    test('staleAfter null: never stale until invalidated', () async {
      final server = Server();
      final q = CachedQuery<int, String>(server.fetch, staleAfter: null);
      addTearDown(q.dispose);
      await q.fetch(1);
      await wait(10);
      expect(q[1].isStale, isFalse);
      await q.invalidate();
      expect(q[1].isStale, isTrue);
      expect(server.calls[1], 1, reason: 'not followed: fetch later');
      expect(await q.fetch(1), '1#2');
    });

    test('a new follower refetches stale data, keeping it meanwhile', () async {
      final server = Server();
      final q = CachedQuery<int, String>(server.fetch);
      addTearDown(q.dispose);
      await q.fetch(1);
      final cell = q[1];
      final seen = <Async<String>>[];
      void listener() => seen.add(cell.peek);
      cell.addListener(listener);
      addTearDown(() => cell.removeListener(listener));
      await wait();
      await wait();
      expect(seen.first, const AsyncLoading<String>(previousData: '1#1'));
      expect(seen.last, const AsyncData('1#2'));
    });

    test('invalidate refetches followed keys at once, by predicate', () async {
      final server = Server();
      final q = CachedQuery<int, String>(server.fetch, staleAfter: null);
      addTearDown(q.dispose);
      await q.fetch(1);
      await q.fetch(2);
      final stop = follow(q[1]);
      addTearDown(stop);
      final stop2 = follow(q[2]);
      addTearDown(stop2);
      await wait();
      await q.invalidate((k) => k == 2);
      expect(server.calls, {1: 1, 2: 2});
      expect(q[2].state, const AsyncData('2#2'));
    });

    test(
      'errors become AsyncError, keep old data, reach the observer',
      () async {
        final server = Server();
        final q = CachedQuery<int, String>(server.fetch);
        addTearDown(q.dispose);
        await q.fetch(1);
        server.failWith = StateError('down');
        await q[1].refetch();
        expect(q[1].state.error, isA<StateError>());
        expect(q[1].state.data, '1#1');
        expect(observer.errors, hasLength(1));
        await expectLater(q.fetch(1), throwsStateError);
      },
    );

    test('setData and updateAll fill the cache without fetching', () async {
      final server = Server();
      final q = CachedQuery<int, String>(server.fetch, staleAfter: null);
      addTearDown(q.dispose);
      q.setData(5, 'five');
      expect(q.dataOf(5), 'five');
      expect(await q.fetch(5), 'five');
      expect(server.calls[5], isNull);
      q.updateAll((k, v) => '$v!');
      expect(q.dataOf(5), 'five!');
      expect(q.dataOf(6), isNull);
      expect(q.cached(6), isNull);
    });

    test('setData cancels a running fetch so it cannot overwrite', () async {
      final server = Server()..manual = true;
      final q = CachedQuery<int, String>(server.fetch);
      addTearDown(q.dispose);
      final cell = q[1];
      cell.setData('mine');
      server.pending.single.complete('late');
      await wait();
      expect(cell.state, const AsyncData('mine'));
    });

    test('unfollowed cells are removed after keepFor', () async {
      final server = Server();
      final q = CachedQuery<int, String>(
        server.fetch,
        keepFor: const Duration(milliseconds: 30),
      );
      addTearDown(q.dispose);
      final cell = q[1];
      final stop = follow(cell);
      await wait(50);
      expect(q.cached(1), same(cell), reason: 'followed: kept');
      stop();
      await wait(50);
      expect(q.cached(1), isNull);
      expect(cell.isDisposed, isTrue);
      expect(q.keys, isEmpty);
    });

    test('refetchEvery polls only while followed', () async {
      final server = Server();
      final q = CachedQuery<int, String>(
        server.fetch,
        staleAfter: null,
        refetchEvery: const Duration(milliseconds: 20),
      );
      addTearDown(q.dispose);
      await q.fetch(1);
      final stop = follow(q[1]);
      await wait(70);
      stop();
      final polled = server.calls[1]!;
      expect(polled, greaterThanOrEqualTo(3));
      await wait(60);
      expect(server.calls[1], polled);
    });

    test(
      'refetchStale refetches followed stale cells of every query',
      () async {
        final server = Server();
        final q1 = CachedQuery<int, String>(server.fetch);
        final q2 = CachedQuery<String, String>(server.fetch, staleAfter: null);
        addTearDown(q1.dispose);
        addTearDown(q2.dispose);
        await q1.fetch(1);
        await q2.fetch('a');
        await q1.fetch(9); // not followed
        final stop1 = follow(q1[1]);
        final stop2 = follow(q2['a']);
        addTearDown(stop1);
        addTearDown(stop2);
        await wait();
        final before = Map.of(server.calls);
        await CachedQuery.refetchStale();
        expect(server.calls[1], before[1]! + 1, reason: 'stale + followed');
        expect(server.calls['a'], before['a'], reason: 'fresh');
        expect(server.calls[9], before[9], reason: 'not followed');
      },
    );

    test('optimistic shows the change, keeps it on success', () async {
      final server = Server();
      final q = CachedQuery<int, String>(server.fetch, staleAfter: null);
      addTearDown(q.dispose);
      await q.fetch(1);
      final gate = Completer<int>();
      final result = q[1].optimistic(
        (v) => '$v+',
        () => gate.future,
        refetch: false,
      );
      expect(q.dataOf(1), '1#1+');
      gate.complete(7);
      expect(await result, 7);
      expect(q.dataOf(1), '1#1+');
      expect(server.calls[1], 1);
    });

    test('optimistic rolls back on failure and refetches', () async {
      final server = Server();
      final q = CachedQuery<int, String>(server.fetch, staleAfter: null);
      addTearDown(q.dispose);
      await q.fetch(1);
      final stop = follow(q[1]);
      addTearDown(stop);
      await wait();
      server.manual = true; // hold the refetch so the rollback is visible
      await expectLater(
        q[1].optimistic((v) => 'bad', () => throw StateError('no')),
        throwsStateError,
      );
      expect(q[1].state.data, '1#1');
      expect(q[1].isFetching, isTrue, reason: 'refetch after the commit');
      server.pending.single.complete('fresh');
      await wait();
      expect(q.dataOf(1), 'fresh');
    });

    test('optimistic without data throws', () {
      final server = Server()..manual = true;
      final q = CachedQuery<int, String>(server.fetch);
      addTearDown(q.dispose);
      expect(() => q[1].optimistic((v) => v, () {}), throwsStateError);
    });

    test('use after dispose throws; cells are disposed', () async {
      final q = CachedQuery<int, String>(Server().fetch);
      final cell = q[1];
      q.dispose();
      expect(cell.isDisposed, isTrue);
      expect(() => q[1], throwsStateError);
      q.dispose(); // twice is fine
    });
  });

  group('PagedCell', () {
    Future<PageResult<int, int>> pages(int page) async => PageResult([
      for (var i = 0; i < 3; i++) page * 10 + i,
    ], next: page < 3 ? page + 1 : null);

    test('loads the first page, appends more, stops at the end', () async {
      final feed = PagedCell<int, int>(pages, first: 1);
      addTearDown(feed.dispose);
      expect(feed.state, isA<AsyncLoading<List<int>>>());
      await wait();
      expect(feed.items, [10, 11, 12]);
      expect(feed.hasMore, isTrue);
      final more = feed.loadMore();
      expect(feed.loadingMore, isTrue);
      await feed.loadMore(); // dropped while running
      await more;
      expect(feed.items, [10, 11, 12, 20, 21, 22]);
      await feed.loadMore();
      expect(feed.pageCount, 3);
      expect(feed.hasMore, isFalse);
      await feed.loadMore();
      expect(feed.items, hasLength(9));
    });

    test('a failed page sets moreError; retry loads it', () async {
      var fail = true;
      final feed = PagedCell<int, int>((page) async {
        if (page == 2 && fail) throw StateError('page 2');
        return pages(page);
      }, first: 1);
      addTearDown(feed.dispose);
      await wait();
      await feed.loadMore();
      expect(feed.moreError, isA<StateError>());
      expect(feed.items, [10, 11, 12]);
      expect(observer.errors, hasLength(1));
      fail = false;
      await feed.retry();
      expect(feed.moreError, isNull);
      expect(feed.items, hasLength(6));
    });

    test('a failed first page is an AsyncError; retry refreshes', () async {
      var fail = true;
      final feed = PagedCell<int, int>((page) async {
        if (fail) throw StateError('down');
        return pages(page);
      }, first: 1);
      addTearDown(feed.dispose);
      await wait();
      expect(feed.state, isA<AsyncError<List<int>>>());
      await feed.loadMore(); // nothing to append to
      fail = false;
      await feed.retry();
      expect(feed.items, [10, 11, 12]);
    });

    test('refresh keeps items until the first page arrives; drops a running '
        'loadMore', () async {
      final gates = <int, Completer<void>>{};
      var round = 0;
      final feed = PagedCell<int, int>((page) async {
        final gate = gates[page];
        if (gate != null) await gate.future;
        return PageResult([page * 100 + round], next: page + 1);
      }, first: 1);
      addTearDown(feed.dispose);
      await wait();
      gates[2] = Completer();
      final more = feed.loadMore();
      round = 1;
      gates[1] = Completer();
      final again = feed.refresh();
      expect(feed.state.isRefreshing, isTrue);
      expect(feed.items, [100]);
      gates[2]!.complete();
      await more;
      expect(feed.items, [100], reason: 'stale page dropped');
      gates[1]!.complete();
      await again;
      expect(feed.items, [101]);
      expect(feed.pageCount, 1);
    });

    test('loadMoreNear loads near the end only', () async {
      final feed = PagedCell<int, int>(pages, first: 1);
      addTearDown(feed.dispose);
      await wait();
      feed.loadMoreNear(0, threshold: 1);
      await wait();
      expect(feed.pageCount, 1);
      feed.loadMoreNear(2, threshold: 1);
      await wait();
      await wait();
      expect(feed.pageCount, 2);
    });
  });

  group('Mutation.runOptimistic', () {
    test('applies first; keeps on success', () async {
      final likes = Cell(0);
      final like = Mutation<void>();
      final gate = Completer<void>();
      final run = like.runOptimistic(
        () => gate.future,
        apply: () => likes.update((n) => n + 1),
        rollback: () => likes.update((n) => n - 1),
      );
      expect(likes.state, 1);
      expect(like.isRunning, isTrue);
      gate.complete();
      await run;
      expect(likes.state, 1);
      expect(like.state, isA<AsyncData<void>>());
    });

    test(
      'rolls back and reports on failure; dropped calls do nothing',
      () async {
        final likes = Cell(0);
        final like = Mutation<void>();
        final gate = Completer<void>();
        final run = like.runOptimistic(
          () => gate.future,
          apply: () => likes.update((n) => n + 1),
          rollback: () => likes.update((n) => n - 1),
        );
        // Dropped: it gets the running call's future and applies nothing.
        final dropped = like.runOptimistic(
          () {},
          apply: () => likes.update((n) => n + 10),
          rollback: () => likes.update((n) => n - 10),
        );
        expect(likes.state, 1, reason: 'second call dropped');
        gate.completeError(StateError('offline'));
        await run;
        await dropped;
        expect(likes.state, 0);
        expect(like.state, isA<AsyncError<void>>());
        expect(observer.errors, hasLength(1));
      },
    );
  });

  group('SyncQueue', () {
    test('sends jobs in order and saves the queue', () async {
      final storage = MemoryStorage();
      final sent = <Object?>[];
      final q = SyncQueue(storage: storage, handlers: {'like': sent.add});
      addTearDown(q.dispose);
      await q.add('like', 'p1');
      await q.add('like', {'id': 'p2'});
      await q.flush();
      expect(sent, [
        'p1',
        {'id': 'p2'},
      ]);
      expect(q.state, isEmpty);
      await wait();
      expect(storage.read('lucia.syncQueue'), isEmpty);
    });

    test('waits while offline, sends when online turns true', () async {
      final online = Cell(false);
      final sent = <Object?>[];
      final q = SyncQueue(
        storage: MemoryStorage(),
        handlers: {'save': sent.add},
        online: online,
      );
      addTearDown(q.dispose);
      await q.add('save', 1);
      await q.flush();
      expect(sent, isEmpty);
      expect(q.state, hasLength(1));
      online.set(true);
      await wait();
      await q.flush();
      expect(sent, [1]);
    });

    test('jobs saved by an earlier run are sent at start', () async {
      final storage = MemoryStorage();
      final offline = Cell(false);
      final first = SyncQueue(
        storage: storage,
        handlers: {'save': (_) {}},
        online: offline,
      );
      await first.add('save', 'a');
      await first.add('save', 'b');
      first.dispose();
      expect((storage.read('lucia.syncQueue')! as List), hasLength(2));
      final sent = <Object?>[];
      final second = SyncQueue(storage: storage, handlers: {'save': sent.add});
      addTearDown(second.dispose);
      expect(second.state.map((j) => j.data), ['a', 'b']);
      await wait();
      await second.flush();
      expect(sent, ['a', 'b']);
    });

    test(
      'a failed job is retried with backoff, then moves to failed',
      () async {
        var calls = 0;
        final q = SyncQueue(
          storage: MemoryStorage(),
          handlers: {
            'x': (_) {
              calls++;
              throw StateError('500');
            },
          },
          retryDelay: const Duration(milliseconds: 5),
          maxAttempts: 3,
        );
        addTearDown(q.dispose);
        await q.add('x');
        await wait(80);
        expect(calls, 3);
        expect(q.state, isEmpty);
        expect(q.failed.state.single.attempts, 3);
        expect(q.failed.state.single.lastError, contains('500'));
        expect(observer.errors, hasLength(3));
      },
    );

    test('a failing job blocks later jobs (order kept); retryFailed and '
        'discardFailed', () async {
      var down = true;
      final sent = <Object?>[];
      final q = SyncQueue(
        storage: MemoryStorage(),
        handlers: {
          'x': (d) {
            if (down) throw StateError('down');
            sent.add(d);
          },
        },
        retryDelay: const Duration(hours: 1),
        maxAttempts: 1,
      );
      addTearDown(q.dispose);
      await q.add('x', 1);
      await q.flush();
      expect(q.failed.state, hasLength(1));
      down = false;
      await q.retryFailed();
      await q.flush();
      expect(sent, [1]);
      expect(q.failed.state, isEmpty);
      down = true;
      await q.add('x', 2);
      await q.flush();
      await q.discardFailed();
      expect(q.failed.state, isEmpty);
    });

    test('unknown job names go to failed at once', () async {
      final q = SyncQueue(storage: MemoryStorage(), handlers: const {});
      addTearDown(q.dispose);
      await q.add('nope');
      await q.flush();
      expect(q.failed.state.single.name, 'nope');
      expect(q.state, isEmpty);
    });

    test('isSyncing is true while a job runs', () async {
      final gate = Completer<void>();
      final q = SyncQueue(
        storage: MemoryStorage(),
        handlers: {'x': (_) => gate.future},
      );
      addTearDown(q.dispose);
      await q.add('x');
      await wait();
      expect(q.isSyncing.state, isTrue);
      gate.complete();
      await q.flush();
      expect(q.isSyncing.state, isFalse);
    });

    test('SyncJob JSON round trip', () {
      const job = SyncJob(
        id: '1',
        name: 'n',
        data: [1],
        attempts: 2,
        lastError: 'e',
      );
      final back = SyncJob.fromJson(job.toJson());
      expect(
        [back.id, back.name, back.data, back.attempts, back.lastError],
        [
          '1',
          'n',
          [1],
          2,
          'e',
        ],
      );
    });
  });
}
