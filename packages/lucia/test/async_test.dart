import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

void main() {
  late RecordingObserver observer;
  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() => Lucia.observer = null);

  group('FR-05 async state', () {
    test('load emits loading then data', () async {
      final store = UserStore();
      final seen = <Async<String>>[];
      store.addListener(() => seen.add(store.state));
      expect(store.state, isA<AsyncLoading<String>>());
      final done = store.refresh();
      store.next!.complete('ana');
      await done;
      expect(seen, [const AsyncData('ana')]);
      expect(store.state.data, 'ana');
    });

    test('reload keeps previous data while loading', () async {
      final store = UserStore.seeded('ana');
      final done = store.refresh();
      expect(store.state, const AsyncLoading(previousData: 'ana'));
      expect(store.state.isLoading, isTrue);
      expect(store.state.data, 'ana');
      store.next!.complete('bo');
      await done;
      expect(store.state, const AsyncData('bo'));
    });

    test(
      'failure: loading -> error, previous data readable, observer told',
      () async {
        final store = UserStore.seeded('ana');
        final seen = <Async<String>>[];
        store.addListener(() => seen.add(store.state));
        final done = store.refresh();
        store.next!.completeError(StateError('offline'));
        await done; // load does not rethrow: the error is state
        expect(seen.first, const AsyncLoading(previousData: 'ana'));
        final error = seen.last as AsyncError<String>;
        expect(error.error, isStateError);
        expect(error.previousData, 'ana');
        expect(error.hasError, isTrue);
        expect(store.state.data, 'ana');
        expect(observer.errors.single.$1, 'refresh');
      },
    );

    test('a synchronous throw in fetch becomes an error state', () async {
      final store = _SyncThrowStore();
      await store.go();
      expect(store.state, isA<AsyncError<int>>());
    });

    test('overlapping loads: only the newest result is applied', () async {
      final store = UserStore();
      final first = store.refresh();
      final firstFetch = store.next!;
      final second = store.refresh();
      store.next!.complete('new');
      firstFetch.complete('old');
      await Future.wait([first, second]);
      expect(store.state, const AsyncData('new'));
    });

    test('Async equality and toString', () {
      final st = StackTrace.current;
      expect(const AsyncData(1), const AsyncData(1));
      expect(const AsyncData(1).hashCode, const AsyncData(1).hashCode);
      expect(AsyncError<int>('e', st), AsyncError<int>('e', st));
      expect(
        AsyncError<int>('e', st).hashCode,
        AsyncError<int>('e', st).hashCode,
      );
      expect(
        const AsyncLoading<int>(previousData: 1).hashCode,
        const AsyncLoading<int>(previousData: 1).hashCode,
      );
      expect(const AsyncData(1).previousData, isNull);
      expect(const AsyncData(1).toString(), 'AsyncData(1)');
      expect(const AsyncLoading<int>().toString(), contains('AsyncLoading'));
      expect(AsyncError<int>('e', st).toString(), contains('AsyncError(e'));
    });
  });

  group('FR-06 concurrency per method', () {
    test('droppable: 3 rapid calls run once', () async {
      final store = SearchStore();
      final calls = [
        store.dropSearch(),
        store.dropSearch(),
        store.dropSearch(),
      ];
      expect(store.started, 1);
      store.pending.single.complete('a');
      await Future.wait(calls);
      expect(store.state, ['a']);
      // Free again once finished.
      final later = store.dropSearch();
      expect(store.started, 2);
      store.pending.last.complete('b');
      await later;
      expect(store.state, ['a', 'b']);
    });

    test('restartable: only the last call result is kept', () async {
      final store = SearchStore();
      final calls = [
        store.latestSearch(),
        store.latestSearch(),
        store.latestSearch(),
      ];
      expect(store.started, 3);
      // Finish out of order: the newest first, then the stale ones.
      store.pending[2].complete('c');
      await flush();
      store.pending[0].complete('a');
      store.pending[1].complete('b');
      await Future.wait(calls);
      expect(store.state, ['c']);
    });

    test('restartable: errors of a cancelled call are dropped', () async {
      final store = SearchStore();
      final stale = store.latestSearch();
      final fresh = store.latestSearch();
      store.pending[0].completeError(StateError('stale'));
      store.pending[1].complete('ok');
      await stale; // completes normally
      await fresh;
      expect(store.state, ['ok']);
      expect(observer.errors, isEmpty);
    });

    test('sequential: all 3 run, one at a time, in order', () async {
      final store = SearchStore();
      final calls = [
        store.queuedSearch(),
        store.queuedSearch(),
        store.queuedSearch(),
      ];
      await flush();
      expect(store.started, 1);
      store.pending[0].complete('a');
      await flush();
      expect(store.started, 2);
      store.pending[1].complete('b');
      await flush();
      store.pending[2].complete('c');
      await Future.wait(calls);
      expect(store.state, ['a', 'b', 'c']);
    });

    test('sequential: a failure does not block the queue', () async {
      final store = SearchStore();
      final first = store.queuedSearch();
      final second = store.queuedSearch();
      await flush();
      store.pending[0].completeError(StateError('x'));
      await expectLater(first, throwsStateError);
      await flush();
      store.pending[1].complete('b');
      await second;
      expect(store.state, ['b']);
    });

    test('different methods do not share a queue', () async {
      final store = SearchStore();
      final a = store.dropSearch();
      final b = store.latestSearch();
      expect(store.started, 2);
      store.pending[0].complete('drop');
      store.pending[1].complete('latest');
      await Future.wait([a, b]);
      expect(store.state, ['latest']);
    });
  });

  group('FR-07 cancel on dispose', () {
    test('disposing mid-fetch: no later transition, no error', () async {
      final store = UserStore();
      final done = store.refresh();
      final before = observer.transitions.length;
      store.dispose();
      store.next!.complete('late');
      await done;
      expect(observer.transitions.length, before);
      expect(observer.errors, isEmpty);
    });

    test('disposing mid-fetch that then fails: nothing reported', () async {
      final store = UserStore.seeded('ana');
      final done = store.refresh();
      store.dispose();
      store.next!.completeError(StateError('late'));
      await done;
      expect(observer.errors, isEmpty);
      expect(store.state, const AsyncLoading(previousData: 'ana'));
    });

    test('running tasks are cancelled and new calls do nothing', () async {
      final store = SearchStore();
      final running = store.latestSearch();
      final queued = store.queuedSearch();
      store.dispose();
      store.pending.first.complete('late');
      await running;
      await queued;
      await store.dropSearch();
      await store.latestSearch();
      await store.queuedSearch();
      expect(store.state, isEmpty);
      expect(store.started, 1);
      expect(observer.errors, isEmpty);
      await UserStore().dispose2();
    });
  });
}

extension on UserStore {
  Future<void> dispose2() async {
    dispose();
    await refresh(); // load after dispose is a no-op
    expect(state, isA<AsyncLoading<String>>());
  }
}

class _SyncThrowStore extends AsyncStore<int> {
  Future<void> go() => load(() => throw StateError('sync'));
}
