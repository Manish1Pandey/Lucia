// Regression tests for core bugs found in review on 2026-12-19: state
// streams of collection cells, streams and `until` across dispose,
// effects and reactions whose first run throws, effects disposed mid-run,
// and queued sequential actions after dispose.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class _Effects extends Store<int> {
  _Effects() : super(0);
  int runs = 0;
  int heard = 0;

  void boomEffect(Cell<int> c) => effect(() {
    if (c.state == 0) throw StateError('first run');
    runs++;
  });

  void boomListen(Cell<int> c) => listen(() {
    if (c.state == 0) throw StateError('first read');
    return c.state;
  }, (_, _) => heard++);
}

class _Saver extends Store<int> {
  _Saver() : super(0);
  int bodies = 0;
  final gate = Completer<void>();

  Future<void> save() => action('save', () async {
    bodies++;
    await gate.future;
  }, concurrency: Concurrency.sequential);

  Future<int> count() => action('count', () async {
    bodies++;
    await gate.future;
    return bodies;
  }, concurrency: Concurrency.sequential);
}

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  group('stream of a collection cell', () {
    test('each ListCell event carries the state of its own change', () async {
      final list = ListCell<int>();
      final got = <List<int>>[];
      final sub = list.stream.listen(got.add);
      list.add(1);
      list.add(2);
      await _settle();
      await sub.cancel();
      expect(got, [
        [1],
        [1, 2],
      ]);
    });

    test('SetCell, MapCell and QueueCell events are snapshots', () async {
      final set = SetCell<int>();
      final map = MapCell<String, int>();
      final queue = QueueCell<int>();
      final sets = <Set<int>>[];
      final maps = <Map<String, int>>[];
      final queues = <List<int>>[];
      final subs = [
        set.stream.listen(sets.add),
        map.stream.listen(maps.add),
        queue.stream.listen((q) => queues.add(q.toList())),
      ];
      set
        ..add(1)
        ..add(2);
      map
        ..['a'] = 1
        ..['b'] = 2;
      queue
        ..addLast(1)
        ..addLast(2);
      await _settle();
      for (final sub in subs) {
        await sub.cancel();
      }
      expect(sets, [
        {1},
        {1, 2},
      ]);
      expect(maps, [
        {'a': 1},
        {'a': 1, 'b': 2},
      ]);
      expect(queues, [
        [1],
        [1, 2],
      ]);
    });
  });

  group('stream closes on dispose', () {
    test('Source', () async {
      final source = Source<int>(read: () => 1, subscribe: (_) => () {});
      var done = false;
      source.stream.listen((_) {}, onDone: () => done = true);
      source.dispose();
      await _settle();
      expect(done, isTrue);
    });

    test('DerivedStore', () async {
      final seed = Cell(1);
      final store = DerivedStore(() => Cell(seed.state));
      var done = false;
      store.stream.listen((_) {}, onDone: () => done = true);
      store.dispose();
      await _settle();
      expect(done, isTrue);
      seed.dispose();
    });
  });

  group('effect or reaction whose first run throws', () {
    test('a store effect is not left running', () {
      final c = Cell(0);
      final store = _Effects();
      expect(() => store.boomEffect(c), throwsStateError);
      store.dispose();
      c.set(1);
      expect(store.runs, 0);
    });

    test('an Effect is disposed and its cleanups run', () {
      final c = Cell(0);
      var cleaned = 0;
      var runs = 0;
      expect(
        () => Effect(() {
          runs++;
          onCleanup(() => cleaned++);
          if (c.state == 0) throw StateError('first run');
        }),
        throwsStateError,
      );
      expect(cleaned, 1);
      c.set(1);
      expect(runs, 1);
    });

    test('a store listen is not left running', () {
      final c = Cell(0);
      final store = _Effects();
      expect(() => store.boomListen(c), throwsStateError);
      store.dispose();
      c
        ..set(1)
        ..set(2);
      expect(store.heard, 0);
    });

    test('a reaction whose first then throws stops following', () {
      final c = Cell(0);
      var calls = 0;
      expect(
        () => reaction(() => c.state, (_, _) {
          calls++;
          throw StateError('then');
        }, now: true),
        throwsStateError,
      );
      c.set(1);
      expect(calls, 1);
    });
  });

  group('effect disposed during its own run', () {
    test('cleanups registered after the dispose still run', () {
      final c = Cell(0);
      var cleaned = 0;
      late Effect e;
      e = Effect(() {
        if (c.state == 1) e.dispose();
        onCleanup(() => cleaned++);
      });
      c.set(1); // run 0's cleanup, then dispose, then a new cleanup
      expect(cleaned, 2);
      expect(e.isDisposed, isTrue);
    });

    test('on its first run', () {
      var cleaned = false;
      Effect? e;
      e = Effect(() {
        e?.dispose();
        onCleanup(() => cleaned = true);
      });
      e.dispose();
      expect(cleaned, isTrue);
    });
  });

  group('queued sequential action after dispose', () {
    test('its body does not run', () async {
      final store = _Saver();
      final first = store.save();
      final queued = store.save();
      store.dispose();
      store.gate.complete();
      await first;
      await queued; // completes without running
      expect(store.bodies, 1);
    });

    test('a non-nullable result fails with a StateError', () async {
      final store = _Saver();
      final first = store.count();
      final queued = store.count();
      store.dispose();
      store.gate.complete();
      expect(await first, 1);
      await expectLater(queued, throwsStateError);
      expect(store.bodies, 1);
    });
  });

  group('AsyncCell.set', () {
    test(
      'refused in a cancelled run, it does not drop a running load',
      () async {
        final cell = AsyncCell<int>.data(0);
        final store = _Late(cell);
        final first = store.go(); // waits, then is cancelled
        await store.go();
        expect(cell.peek, const AsyncData(-1));
        final result = Completer<int>();
        final load = cell.load(() => result.future);
        store.gate.complete();
        await first; // the cancelled run's set is refused
        result.complete(7);
        await load;
        expect(cell.peek, const AsyncData(7));
      },
    );

    test('drops a loadDebounced call still waiting', () async {
      final cell = AsyncCell<int>.data(0);
      var fetched = false;
      final waiting = cell.loadDebounced(const Duration(milliseconds: 10), () {
        fetched = true;
        return 5;
      });
      cell.set(const AsyncData(1));
      await waiting;
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(fetched, isFalse);
      expect(cell.peek, const AsyncData(1));
    });
  });

  group('until when a store is disposed first', () {
    test('store.until fails with a StateError', () async {
      final c = Cell(0);
      final future = c.until((v) => v == 5);
      c.dispose();
      await expectLater(future, throwsStateError);
    });

    test('on an already disposed store', () async {
      final c = Cell(0)..dispose();
      await expectLater(c.until((v) => v == 5), throwsStateError);
    });

    test('Lucia.until fails when any store it reads is disposed', () async {
      final a = Cell(0);
      final b = Cell(0);
      final future = Lucia.until(() => a.state + b.state > 10);
      b.dispose();
      await expectLater(future, throwsStateError);
      a.set(20); // nothing is watched any more
    });

    test('Derived and Source read by until', () async {
      final c = Cell(0);
      final d = Derived(() => c.state * 2);
      final f1 = d.until((v) => v > 10);
      d.dispose();
      await expectLater(f1, throwsStateError);
      final s = Source<int>(read: () => 0, subscribe: (_) => () {});
      final f2 = s.until((v) => v > 0);
      s.dispose();
      await expectLater(f2, throwsStateError);
    });

    test('a store owning another, both read, disposes cleanly', () async {
      final store = _Owner();
      final future = Lucia.until(() => store.state + store.inner.state > 5);
      store.dispose();
      await expectLater(future, throwsStateError);
    });

    test('still completes normally and stops watching', () async {
      final c = Cell(0);
      final future = c.until((v) => v == 2);
      c
        ..set(1)
        ..set(2);
      expect(await future, 2);
      c.dispose(); // no late error
      await _settle();
    });
  });
}

class _Late extends Store<int> {
  _Late(this.cell) : super(0);
  final AsyncCell<int> cell;
  final gate = Completer<void>();
  var calls = 0;

  Future<void> go() => restartable(go, () async {
    if (++calls == 1) await gate.future;
    cell.set(const AsyncData(-1));
  });
}

class _Owner extends Store<int> {
  _Owner() : super(0);
  late final inner = own(Cell(0));
}
