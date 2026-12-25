// Edge cases for the lean cells and ItemsCell: listener changes during
// notification, batches, alwaysNotify, doubles, streams, time travel.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show Tracker, debugListenerCount;
import 'package:flutter_test/flutter_test.dart';

Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('lean', () {
    test('lazy (unsubscribed) Derived over a lean cell stays current', () {
      final a = LeanIntCell(1);
      final d = Derived(() => a.value * 10);
      expect(d.state, 10);
      a.value = 2;
      expect(d.state, 20);
      a.value = 3;
      a.value = 4;
      expect(d.state, 40);
    });

    test('lazy Derived over a lean cell that already had a fast listener', () {
      final a = LeanIntCell(1);
      var heard = 0;
      a.addListener(() => heard++);
      a.value = 2;
      final d = Derived(() => a.value * 10);
      expect(d.state, 20);
      a.value = 3;
      expect(d.state, 30);
      expect(heard, 2);
    });

    test('Derived subscribed + fast listener + batch + back to same value', () {
      final a = LeanIntCell(0);
      final heard = <int>[];
      a.addListener(() => heard.add(a.peek));
      final d = Derived(() => a.value + 100);
      final dHeard = <int>[];
      d.addListener(() => dHeard.add(d.peek));
      batch(() {
        a.value = 1;
        a.value = 2;
      });
      expect(heard, [2]);
      expect(dHeard, [102]);
      a.value = 3;
      expect(heard, [2, 3]);
      expect(dHeard, [102, 103]);
    });

    test('set then dispose inside a batch notifies nobody', () {
      final a = LeanIntCell(0);
      var heard = 0;
      a.addListener(() => heard++);
      batch(() {
        a.value = 1;
        a.dispose();
      });
      expect(heard, 0);
      expect(a.isDisposed, isTrue);
      a.value = 5;
      expect(a.peek, 1);
    });

    test('Effect reads and is re-run; effect writing another lean cell', () {
      final a = LeanIntCell(0);
      final b = LeanIntCell(0);
      final e = Effect(() => b.value = a.value * 2);
      expect(b.peek, 0);
      a.value = 3;
      expect(b.peek, 6);
      e.dispose();
      a.value = 4;
      expect(b.peek, 6);
    });

    test('listener removing itself and adding another in fast path', () {
      final a = LeanIntCell(0);
      final log = <String>[];
      late void Function() first;
      void second() => log.add('second ${a.peek}');
      first = () {
        log.add('first ${a.peek}');
        a.removeListener(first);
        a.addListener(second);
      };
      a.addListener(first);
      a.value = 1;
      a.value = 2;
      expect(log, ['first 1', 'second 2']);
      expect(debugListenerCount(a), 1);
    });

    test('listener disposes the cell during a link notification', () {
      final a = LeanIntCell(0);
      final log = <String>[];
      a.addListener(() {
        log.add('a');
        a.dispose();
      });
      a.addListener(() => log.add('b'));
      a.value = 1;
      // b is still called (snapshot), like a Cell.
      final c = Cell(0);
      final clog = <String>[];
      c.addListener(() {
        clog.add('a');
        c.dispose();
      });
      c.addListener(() => clog.add('b'));
      c.set(1);
      expect(log, clog);
    });

    test('re-entrant set inside a listener (2 listeners) matches Cell', () {
      List<String> run(void Function(int) set, int Function() peek,
          void Function(void Function()) add) {
        final log = <String>[];
        add(() {
          log.add('1:${peek()}');
          if (peek() == 1) set(2);
        });
        add(() => log.add('2:${peek()}'));
        set(1);
        return log;
      }

      final a = LeanIntCell(0);
      final c = Cell(0);
      expect(run((v) => a.value = v, () => a.peek, a.addListener),
          run(c.set, () => c.peek, c.addListener));
    });

    test('re-entrant set inside the one fast listener matches Cell', () {
      List<String> run(void Function(int) set, int Function() peek,
          void Function(void Function()) add) {
        final log = <String>[];
        add(() {
          log.add('1:${peek()}');
          if (peek() < 3) set(peek() + 1);
        });
        set(1);
        return log;
      }

      final a = LeanIntCell(0);
      final c = Cell(0);
      expect(run((v) => a.value = v, () => a.peek, a.addListener),
          run(c.set, () => c.peek, c.addListener));
    });

    test('tracker reads during the fast notification (link made mid-call)',
        () {
      final a = LeanIntCell(0);
      var stale = 0;
      final tracker = Tracker(() => stale++);
      final heard = <int>[];
      a.addListener(() {
        heard.add(a.peek);
        tracker.track(() => a.value);
      });
      a.value = 1;
      a.value = 2;
      expect(heard, [1, 2]);
      expect(stale, 1);
      tracker.unsubscribe();
    });

    test('stream: events carry their own value, closes on dispose', () async {
      final a = LeanIntCell(0);
      final events = <int>[];
      var done = false;
      a.stream.listen(events.add, onDone: () => done = true);
      a.value = 1;
      a.value = 2;
      a.value = 2;
      await flush();
      expect(events, [1, 2]);
      a.dispose();
      await flush();
      expect(done, isTrue);
    });

    test('stream on a linked cell; cancel then listen again', () async {
      final a = LeanIntCell(0);
      final t = Tracker(() {});
      t.track(() => a.value);
      final events = <int>[];
      var sub = a.stream.listen(events.add);
      a.value = 1;
      await flush();
      await sub.cancel();
      a.value = 2;
      sub = a.stream.listen(events.add);
      a.value = 3;
      await flush();
      expect(events, [1, 3]);
      await sub.cancel();
      t.unsubscribe();
      expect(debugListenerCount(a), 0);
    });

    test('stream of a cell already disposed closes at once', () async {
      final a = LeanIntCell(0)..dispose();
      var done = false;
      a.stream.listen((_) {}, onDone: () => done = true);
      await flush();
      expect(done, isTrue);
    });

    test('until() on a lean cell', () async {
      final a = LeanIntCell(0);
      final f = a.until((v) => v > 2);
      a.value = 1;
      a.value = 3;
      expect(await f, 3);
      expect(debugListenerCount(a), 0);
    });

    test('alwaysNotify: Derived recomputes but does not notify on same', () {
      final a = LeanIntCell(1, alwaysNotify: true);
      var runs = 0;
      final d = Derived(() {
        runs++;
        return a.value;
      });
      var dHeard = 0;
      d.addListener(() => dHeard++);
      final r0 = runs;
      a.value = 1;
      expect(runs, r0 + 1);
      expect(dHeard, 0);
      a.value = 2;
      expect(dHeard, 1);
    });

    test('alwaysNotify fast listener, then linked, same value', () {
      final a = LeanBoolCell(true, alwaysNotify: true);
      var heard = 0;
      a.addListener(() => heard++);
      a.value = true;
      expect(heard, 1);
      final t = Tracker(() {});
      t.track(() => a.value);
      a.value = true;
      expect(heard, 2);
      batch(() {
        a.value = true;
        a.value = true;
      });
      expect(heard, 3);
      t.unsubscribe();
    });

    test('double: NaN, -0.0 behave like Cell<double>', () {
      final lean = LeanDoubleCell(0.0);
      final cell = Cell<double>(0.0);
      var l = 0, c = 0;
      lean.addListener(() => l++);
      cell.addListener(() => c++);
      for (final v in [-0.0, 0.0, double.nan, double.nan, 1.0, 1]) {
        lean.value = v.toDouble();
        cell.set(v.toDouble());
      }
      expect(l, c);
    });

    test('LeanCell<T>: alwaysNotify & equality like Cell', () {
      final lean = LeanCell<List<int>>(const [1]);
      var heard = 0;
      lean.addListener(() => heard++);
      lean.value = const [1];
      expect(heard, 0);
      lean.value = [1];
      expect(heard, 1);
    });

    test('debugListenerCount for fast, linked and disposed', () {
      final a = LeanIntCell(0);
      void l() {}
      expect(debugListenerCount(a), 0);
      a.addListener(l);
      expect(debugListenerCount(a), 1);
      final t = Tracker(() {});
      t.track(() => a.value);
      expect(debugListenerCount(a), 2);
      t.unsubscribe();
      a.removeListener(l);
      expect(debugListenerCount(a), 0);
      a.dispose();
      expect(debugListenerCount(a), 0);
    });

    test('error in a fast listener inside a Tracker run keeps tracking', () {
      final a = LeanIntCell(0);
      final b = LeanIntCell(0);
      final errors = <Object>[];
      runZonedGuarded(() {
        a.addListener(() => throw StateError('x'));
        var stale = 0;
        final t = Tracker(() => stale++);
        t.track(() {
          a.value = 1; // throws inside listener, isolated
          return b.value;
        });
        b.value = 1;
        expect(stale, 1);
        t.unsubscribe();
      }, (e, s) => errors.add(e));
      expect(errors, hasLength(1));
    });

    test('Scope-like: dispose twice, removeListener after dispose', () {
      final a = LeanIntCell(0);
      void l() {}
      a.addListener(l);
      a.dispose();
      a.dispose();
      a.removeListener(l);
      a.addListener(l);
      expect(debugListenerCount(a), 0);
      a.notify();
    });

    test('select with a tracker then unsubscribe, peek ok', () {
      final a = LeanStringCell('ab');
      var stale = 0;
      final t = Tracker(() => stale++);
      t.track(() => a.select((s) => s.length));
      a.value = 'cd';
      expect(stale, 0);
      a.value = 'cde';
      expect(stale, 1);
      t.unsubscribe();
    });

    test('Derived of Derived of lean with batch is glitch-free', () {
      final a = LeanIntCell(1);
      final b = LeanIntCell(2);
      final sum = Derived(() => a.value + b.value);
      final twice = Derived(() => sum.state * 2);
      final seen = <int>[];
      twice.addListener(() => seen.add(twice.peek));
      batch(() {
        a.value = 10;
        b.value = 20;
      });
      expect(seen, [60]);
      a.value = 11;
      expect(seen, [60, 62]);
    });
  });

  group('items', () {
    test('stream events are copies of each change', () async {
      final items = ItemsCell<int>();
      final events = <List<int>>[];
      items.stream.listen(events.add);
      items.add(1);
      items.add(2);
      items[0] = 5;
      await flush();
      expect(events, [
        [1],
        [1, 2],
        [5, 2],
      ]);
    });

    test('Derived returning state: notified on each change', () {
      final items = ItemsCell<int>([1]);
      final d = Derived(() => items.state);
      final seen = <List<int>>[];
      d.addListener(() => seen.add(d.peek));
      items.add(2);
      items.set([1, 2]); // no-op
      items.removeLast();
      expect(seen, [
        [1, 2],
        [1],
      ]);
    });

    test('state before and after in-place ops is never stale', () {
      final items = ItemsCell<int>([3, 1, 2]);
      final s0 = items.state;
      items[0] = 9;
      expect(items.state, [9, 1, 2]);
      expect(s0, [3, 1, 2]);
      items.insert(1, 7);
      expect(items.state, [9, 7, 1, 2]);
      items.removeWhere((e) => e == 1);
      expect(items.state, [9, 7, 2]);
      items.remove(7);
      expect(items.state, [9, 2]);
      items.removeAt(0);
      expect(items.state, [2]);
      items.addAll([4, 5]);
      expect(items.peek, [2, 4, 5]);
      items.update((l) => [...l.reversed]);
      expect(items.state, [5, 4, 2]);
      items.clear();
      expect(items.state, isEmpty);
    });

    test('in a batch: reads current, one notification', () {
      final items = ItemsCell<int>();
      var heard = 0;
      items.addListener(() => heard++);
      batch(() {
        items.add(1);
        expect(items.state, [1]);
        items.add(2);
        expect(items.state, [1, 2]);
        items[0] = 3;
        expect(items.peek, [3, 2]);
      });
      expect(heard, 1);
      expect(items.state, [3, 2]);
    });

    test('select on state is notified only when the slice changes', () {
      final items = ItemsCell<int>([1, 2]);
      var stale = 0;
      final t = Tracker(() => stale++);
      t.track(() => items.select((l) => l.length));
      items[0] = 5;
      expect(stale, 0);
      items.add(3);
      expect(stale, 1);
      t.unsubscribe();
    });

    test('observer transitions with fast-path ops', () {
      final obs = _Obs();
      Lucia.observer = obs;
      try {
        final items = ItemsCell<int>([1]);
        items[0] = 2;
        items.add(3);
        items.removeLast();
        expect(obs.t.map((t) => [t.previous, t.next]).toList(), [
          [
            [1],
            [2],
          ],
          [
            [2],
            [2, 3],
          ],
          [
            [2, 3],
            [2],
          ],
        ]);
      } finally {
        Lucia.observer = null;
      }
    });

    test('observer turned on after a state read (cached copy)', () {
      final items = ItemsCell<int>([1]);
      final s = items.state; // cache copy at version 0
      expect(s, [1]);
      final obs = _Obs();
      Lucia.observer = obs;
      try {
        items.add(2);
        expect(obs.t.single.previous, [1]);
        expect(obs.t.single.next, [1, 2]);
      } finally {
        Lucia.observer = null;
      }
    });

    test('time travel back and forth after cached reads', () {
      final log = Lucia.log = TransitionLog();
      try {
        final items = ItemsCell<String>()..add('a');
        expect(items.state, ['a']);
        items.add('b');
        expect(items.state, ['a', 'b']);
        log.jumpTo(0);
        expect(items.state, ['a']);
        log.resume();
        expect(items.state, ['a', 'b']);
        items.add('c');
        expect(items.state, ['a', 'b', 'c']);
      } finally {
        Lucia.log = null;
      }
    });

    test('dispose: reads still work, changes ignored, no notify', () {
      final items = ItemsCell<int>([1, 2]);
      var heard = 0;
      items.addListener(() => heard++);
      items.dispose();
      items.add(3);
      items[0] = 9;
      items.set([5]);
      items.clear();
      // A removal that returns the element throws: nothing came out.
      expect(items.removeLast, throwsStateError);
      expect(items.state, [1, 2]);
      expect(heard, 0);
    });

  });
}

class _Obs extends LuciaObserver {
  final t = <Transition<Object?>>[];
  @override
  void onTransition(Transition<Object?> transition) => t.add(transition);
}
