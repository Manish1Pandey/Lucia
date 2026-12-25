// Regression tests for the round-2 async sweep: runOptimistic rollback
// after dispose, SyncQueue (background save errors, cancelled caller run,
// retry backoff on add), Linked whose compute throws, QueueCell removal
// refused, throttle window kept by cancel, QueueCell.toString.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;

Future<void> wait([int ms = 0]) =>
    Future<void>.delayed(Duration(milliseconds: ms));

/// Runs [body] and returns the errors that reached the zone uncaught.
Future<List<Object>> uncaught(Future<void> Function() body) async {
  final errors = <Object>[];
  final done = Completer<void>();
  runZonedGuarded(
    () => unawaited(body().whenComplete(done.complete)),
    (e, _) => errors.add(e),
  );
  await done.future;
  await wait(10);
  return errors;
}

class _FlakyStorage implements LuciaStorage {
  bool fail = false;
  @override
  Object? read(String key) => null;
  @override
  Future<void> write(String key, Object? value) async {
    if (fail) throw StateError('disk full');
  }

  @override
  Future<void> delete(String key) async {}
}

class _FormStore extends Store<int> {
  _FormStore(this.outbox) : super(0);
  final SyncQueue outbox;
  Future<void> submit(Object data) => restartable(submit, () async {
    await outbox.add('form', data);
    await wait(1000);
  });
}

class _Drainer extends Store<int> {
  _Drainer(this.q) : super(0);
  final QueueCell<int> q;
  Object? error;
  int spins = 0;
  Future<void> drain(Completer<void> gate) => restartable(drain, () async {
    await gate.future;
    try {
      while (q.isNotEmpty) {
        q.removeFirst();
        if (++spins > 1000) return;
      }
    } catch (e) {
      error = e;
    }
  });
}

class _Searcher extends Store<int> {
  _Searcher() : super(0);
  final runs = <int>[];
  Future<void> search(int n) => runTask(
    search,
    () => runs.add(n),
    timing: const Timing.throttle(Duration(milliseconds: 300)),
  );
  void drop() => cancelPending(search);
}

void main() {
  test(
    'runOptimistic rolls back after the Mutation is disposed mid-flight',
    () async {
      final cart = Cell<List<String>>(const []);
      final m = Mutation<void>();
      final c = Completer<void>();
      final f = m.runOptimistic(
        () => c.future,
        apply: () => cart.set([...cart.peek, 'shoe']),
        rollback: () => cart.set(cart.peek.where((e) => e != 'shoe').toList()),
      );
      expect(cart.peek, ['shoe']);
      m.dispose();
      c.completeError(StateError('server 500'));
      await f.catchError((_) {});
      await wait();
      expect(cart.peek, isEmpty);
    },
  );

  test(
    'SyncQueue: a failed save while draining is not an uncaught error',
    () async {
      final errors = await uncaught(() async {
        final storage = _FlakyStorage();
        final q = SyncQueue(storage: storage, handlers: {'send': (_) async {}});
        await q.add('send', 1);
        storage.fail = true;
        await wait(50);
        expect(q.peek, isEmpty);
        q.dispose();
      });
      expect(errors, isEmpty);
    },
  );

  test(
    'SyncQueue does not re-send forever when the caller run is cancelled',
    () async {
      var sends = 0;
      final gate = Completer<void>();
      final outbox = SyncQueue(
        storage: MemoryStorage(),
        handlers: {
          'form': (_) async {
            sends++;
            if (sends == 1) await gate.future;
            if (sends > 50) throw StateError('loop');
          },
        },
      );
      final page = _FormStore(outbox);
      unawaited(page.submit('x').catchError((_) {}));
      await wait(10);
      page.dispose();
      gate.complete();
      await wait(50);
      expect(sends, 1);
      expect(outbox.peek, isEmpty);
      expect(outbox.isSyncing.peek, isFalse);
      outbox.dispose();
    },
  );

  test('SyncQueue.add keeps the retry backoff of a failing head job', () async {
    var calls = 0;
    final outbox = SyncQueue(
      storage: MemoryStorage(),
      handlers: {
        'like': (_) {
          calls++;
          throw StateError('503');
        },
      },
      retryDelay: const Duration(seconds: 10),
    );
    for (var i = 0; i < 8; i++) {
      await outbox.add('like', i);
      await wait(5);
    }
    expect(calls, 1);
    expect(outbox.failed.peek, isEmpty);
    expect(outbox.peek, hasLength(8));
    expect(outbox.peek.first.attempts, 1);
    // An explicit flush still skips the wait.
    await outbox.flush();
    expect(calls, 2);
    outbox.dispose();
  });

  test('Linked whose compute throws leaves no live subscription', () async {
    final a = Cell(-1);
    final errors = await uncaught(() async {
      expect(
        () => Linked<int>(() {
          final v = a.state;
          if (v < 0) throw ArgumentError('neg');
          return v;
        }),
        throwsArgumentError,
      );
      expect(debugListenerCount(a), 0);
      a.set(5);
    });
    expect(errors, isEmpty);
  });

  test(
    'QueueCell.removeFirst/removeLast throw when the change is refused',
    () async {
      final q = QueueCell<int>([1, 2, 3]);
      final s = _Drainer(q);
      final g1 = Completer<void>();
      final f1 = s.drain(g1);
      unawaited(s.drain(Completer<void>())); // cancels the first run
      g1.complete();
      await f1;
      expect(s.spins, 0);
      expect(s.error, isA<StateError>());
      expect(q.length, 3);
      s.dispose();

      // Outside a run both still remove.
      expect(q.removeFirst(), 1);
      expect(q.removeLast(), 3);
      expect(q.toList(), [2]);
    },
  );

  test('TimedReaction.cancel keeps the throttle window', () async {
    final cell = Cell(0);
    final runs = <int>[];
    final r = timedReaction(
      () => cell.state,
      (_, n) => runs.add(n),
      timing: const Timing.throttle(Duration(milliseconds: 300)),
    );
    cell.set(1); // leading edge
    await wait(30);
    cell.set(2); // waits
    await wait(30);
    r.cancel(); // drops 2
    await wait(30);
    cell.set(3); // still inside the window: must wait
    await wait(20);
    expect(runs, [1]);
    await wait(300);
    expect(runs, [1, 3]);
    r.dispose();
  });

  test('Store.cancelPending keeps a runTask throttle window', () async {
    final s = _Searcher();
    unawaited(s.search(1)); // leading edge
    await wait(20);
    unawaited(s.search(2)); // waits
    await wait(20);
    s.drop();
    await wait(20);
    unawaited(s.search(3)); // still inside the window
    await wait(20);
    expect(s.runs, [1]);
    await wait(300);
    expect(s.runs, [1, 3]);
    s.dispose();
  });

  test('QueueCell.toString matches its doc: {a, b}', () {
    expect(QueueCell(['a', 'b']).toString(), '{a, b}');
  });
}
