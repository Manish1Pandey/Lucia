// Regression tests for the round-3 async sweep: SyncQueue.clear drops the
// retry wait, PagedCell.refresh from a cancelled run, loads from a
// cancelled run, DerivedStore and Source recovering after a throw,
// CachedQuery keepFor shorter than a fetch.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

Future<void> wait([int ms = 0]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

class _Screen extends Store<int> {
  _Screen(this.feed) : super(0);
  final PagedCell<int, String> feed;
  Future<void> pullToRefresh() => restartable(pullToRefresh, feed.refresh);
}

class _Search extends Store<int> {
  _Search(this.results) : super(0);
  final AsyncCell<String> results;
  Future<void> search(String q, Completer<void> gate) =>
      restartable(search, () async {
        await gate.future;
        await results.load(() async => 'from $q');
      });
  Future<void> searchSlow(Completer<String> reply) =>
      restartable(searchSlow, () => results.load(() => reply.future));
  Future<void> probe(Completer<void> gate, void Function() body) =>
      restartable(probe, () async {
        await gate.future;
        body();
      });
}

void main() {
  test(
    'SyncQueue.clear drops the retry wait: a new job is sent at once',
    () async {
      final sent = <String>[];
      final q = SyncQueue(
        storage: MemoryStorage(),
        retryDelay: const Duration(seconds: 30),
        handlers: {
          'job': (data) async {
            if (data == 'A') throw StateError('server down');
            sent.add(data! as String);
          },
        },
      );
      await q.add('job', 'A');
      await wait(20);
      expect(q.state, hasLength(1));
      await q.clear();
      await q.add('job', 'B');
      await wait(50);
      expect(sent, ['B']);
      expect(q.state, isEmpty);
      q.dispose();
    },
  );

  test('PagedCell.refresh from a run cancelled later still lands', () async {
    var gate = Completer<void>();
    var version = 1;
    final feed = PagedCell<int, String>((page) async {
      await gate.future;
      return PageResult(['p${page}v$version'], next: page + 1);
    }, first: 1);
    feed.peek;
    gate.complete();
    await wait(10);
    expect(feed.items, ['p1v1']);
    gate = Completer<void>();
    version = 2;
    final screen = _Screen(feed);
    unawaited(screen.pullToRefresh());
    await wait();
    screen.dispose(); // the screen closes while the refresh runs
    gate.complete();
    await wait(10);
    expect(feed.peek, isA<AsyncData<List<String>>>());
    expect(feed.peek.isRefreshing, isFalse);
    expect(feed.items, ['p1v2']); // the refreshed page landed
    await feed.loadMore();
    expect(feed.pageCount, 2);
    expect(feed.items, ['p1v2', 'p2v2']);
    feed.dispose();
  });

  test(
    'AsyncCell.load from a cancelled run does not drop a running load',
    () async {
      final results = AsyncCell<String>.data('old');
      final s = _Search(results);
      final gate1 = Completer<void>();
      unawaited(s.search('stale', gate1));
      unawaited(s.search('new', Completer<void>())); // cancels run 1
      final slow = Completer<String>();
      final legit = results.load(() => slow.future);
      gate1.complete(); // the cancelled run goes on and calls load
      await wait();
      slow.complete('legit');
      await legit;
      await wait(10);
      expect(results.peek, isA<AsyncData<String>>());
      expect(results.peek.data, 'legit');
      s.dispose();
      results.dispose();
    },
  );

  test(
    'AsyncCell.listenTo from a cancelled run keeps the running load',
    () async {
      final results = AsyncCell<String>.data('old');
      final slow = Completer<String>();
      final legit = results.load(() => slow.future);
      final s = _Search(results);
      final gate = Completer<void>();
      final controller = StreamController<String>();
      final run = s.probe(gate, () => results.listenTo(controller.stream));
      s.dispose(); // cancels the probe's run, whose body goes on
      gate.complete();
      await run;
      slow.complete('legit');
      await legit;
      expect(results.peek.data, 'legit');
      expect(controller.hasListener, isFalse);
      results.dispose();
      unawaited(controller.close());
    },
  );

  test(
    'AsyncCell.loadDebounced from a cancelled run keeps the waiting one',
    () async {
      final results = AsyncCell<String>.data('old');
      final legit = results.loadDebounced(
        const Duration(milliseconds: 20),
        () async => 'legit',
      );
      final s = _Search(results);
      final gate = Completer<void>();
      final run = s.probe(
        gate,
        () => results.loadDebounced(
          const Duration(milliseconds: 20),
          () async => 'stale',
        ),
      );
      s.dispose(); // cancels the probe's run, whose body goes on
      gate.complete();
      await run;
      await legit;
      await wait(40);
      expect(results.peek.data, 'legit');
      results.dispose();
    },
  );

  test('AsyncCell.reload of a stream from a cancelled run keeps it', () async {
    var opened = 0;
    final controllers = <StreamController<String>>[];
    final results = AsyncCell<String>.stream(() {
      opened++;
      final c = StreamController<String>();
      controllers.add(c);
      return c.stream;
    });
    results.peek;
    await wait();
    expect(opened, 1);
    final s = _Search(results);
    final gate = Completer<void>();
    final run = s.probe(gate, () => unawaited(results.reload()));
    s.dispose(); // cancels the probe's run, whose body goes on
    gate.complete();
    await run;
    expect(opened, 1); // the stream it follows was not dropped
    expect(controllers.single.hasListener, isTrue);
    controllers.single.add('event');
    await wait();
    expect(results.peek.data, 'event');
    results.dispose();
    for (final c in controllers) {
      unawaited(c.close());
    }
  });

  test('a load whose caller run is cancelled does not stay loading', () async {
    final results = AsyncCell<String>.data('old');
    final s = _Search(results);
    final reply = Completer<String>();
    unawaited(s.searchSlow(reply));
    expect(results.peek, isA<AsyncLoading<String>>());
    s.dispose(); // the screen closes while the load runs
    await wait();
    expect(results.peek, isA<AsyncData<String>>());
    expect(results.peek.data, 'old');
    reply.complete('late');
    await wait(10);
    expect(results.peek.data, 'old');
    // The cell still loads normally afterwards.
    await results.load(() async => 'fresh');
    expect(results.peek.data, 'fresh');
    results.dispose();
  });

  test(
    'restartable load: the newer run takes over without a flicker',
    () async {
      final results = AsyncCell<String>.data('old');
      final s = _Search(results);
      final seen = <String>[];
      final e = Effect(() => seen.add(results.state.runtimeType.toString()));
      final first = Completer<String>();
      unawaited(s.searchSlow(first));
      final second = Completer<String>();
      unawaited(s.searchSlow(second));
      await wait();
      second.complete('two');
      first.complete('one');
      await wait(10);
      expect(results.peek.data, 'two');
      expect(seen.where((t) => t.startsWith('AsyncData')), hasLength(2));
      e.dispose();
      s.dispose();
      results.dispose();
    },
  );

  test(
    'DerivedStore whose create threw tells its readers when inputs change',
    () {
      final auth = Cell<String?>(null);
      final ds = DerivedStore<Cell<String>>(() {
        final a = auth.state;
        if (a == null) throw StateError('no user');
        return Cell(a);
      });
      var runs = 0;
      var seen = '';
      final e = Effect(() {
        runs++;
        try {
          seen = ds.state.state;
        } catch (_) {
          seen = 'error';
        }
      });
      expect((runs, seen), (1, 'error'));
      auth.set('ana');
      expect((runs, seen), (2, 'ana'));
      auth.set('ben');
      expect((runs, seen), (3, 'ben'));
      e.dispose();
      ds.dispose();
    },
  );

  test('Source whose read throws is still followed and subscribed', () {
    int? level;
    void Function()? notify;
    var subscribed = 0;
    final battery = Source<int>(
      read: () => level ?? (throw StateError('sensor not ready')),
      subscribe: (changed) {
        subscribed++;
        notify = changed;
        return () => notify = null;
      },
    );
    var runs = 0;
    var seen = '';
    final e = Effect(() {
      runs++;
      try {
        seen = '${battery.state}';
      } catch (_) {
        seen = 'error';
      }
    });
    expect((runs, seen, subscribed), (1, 'error', 1));
    level = 80;
    notify!();
    expect((runs, seen), (2, '80'));
    level = 81;
    notify!();
    expect((runs, seen), (3, '81'));
    e.dispose();
    expect(notify, isNull);
  });

  test(
    'CachedQuery keepFor shorter than the fetch: fetch and prefetch work',
    () async {
      final q = CachedQuery<int, String>((id) async {
        await wait(100);
        return 'user $id';
      }, keepFor: const Duration(milliseconds: 20));
      expect(await q.fetch(1), 'user 1');
      await q.prefetch(2);
      expect(q.dataOf(2), 'user 2');
      // Still removed once keepFor runs out after the fetch.
      await wait(60);
      expect(q.cached(2), isNull);
      q.dispose();
    },
  );

  test('CachedQuery keepFor zero: fetch returns its data', () async {
    final q = CachedQuery<int, String>((id) async {
      await wait(50);
      return 'user $id';
    }, keepFor: Duration.zero);
    expect(await q.fetch(1), 'user 1');
    q.dispose();
  });
}
