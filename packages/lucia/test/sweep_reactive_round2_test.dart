// Regression tests for the round-2 reactive core sweep: a Derived whose
// compute threw, Undo.clearHistory, an Effect changing what it read,
// inline formula reload lists, a reload that now throws, an Effect that
// catches a Derived error, a listener added in the error state, and once()
// with a throwing action.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugReassembleDerived;
import 'package:lucia/src/hot/inline_reload_io.dart'
    show debugInlineReloadDeriveds;

int tenTimes(int x) {
  if (x == 0) throw StateError('not ready');
  return x * 10;
}

class Editor extends Store<String> with Undo<String> {
  Editor() : super('');
  void type(String s) => set(s);
}

class OnceStore extends Store<int> {
  OnceStore(this.gate) : super(0) {
    once(() => gate.state > 0, () {
      runs++;
      throw StateError('action failed');
    });
  }
  final Cell<int> gate;
  int runs = 0;
}

var factor = 2;

void main() {
  group('a Derived whose compute threw', () {
    test('unwatched: the next read computes and throws again', () {
      final s = Cell(1);
      final d = Derived(() {
        final v = s.state;
        if (v == 2) throw StateError('bad');
        return v * 10;
      });
      expect(d.peek, 10);
      s.set(2);
      expect(() => d.peek, throwsStateError);
      expect(() => d.peek, throwsStateError);
      expect(() => d.state, throwsStateError);
      s.set(3);
      expect(d.peek, 30);
    });

    test('watched: after a push recompute threw, reads throw, not stale', () {
      final s = Cell(1);
      final d = Derived(() {
        final v = s.state;
        if (v == 2) throw StateError('bad');
        return v * 10;
      });
      final chained = Derived(() => d.state + 1);
      final seen = <int>[];
      final e = Effect(() {
        try {
          seen.add(chained.state);
        } on StateError {
          seen.add(-1);
        }
      });
      final errors = <Object>[];
      runZonedGuarded(() => s.set(2), (error, _) => errors.add(error));
      expect(() => d.peek, throwsStateError);
      expect(() => chained.peek, throwsStateError);
      s.set(4);
      expect(d.peek, 40);
      expect(chained.peek, 41);
      expect(seen.last, 41);
      e.dispose();
    });
  });

  test('Undo.clearHistory updates readers of canUndo / canRedo', () {
    final ed = Editor();
    final seen = <String>[];
    final e = Effect(() => seen.add('${ed.canUndo}/${ed.canRedo}'));
    ed.type('a');
    ed.undo();
    expect(seen.last, 'false/true');
    final stateListener = <String>[];
    ed.addListener(() => stateListener.add(ed.state));
    ed.clearHistory();
    expect(seen.last, 'false/false');
    // No change of state: plain state listeners are not called.
    expect(stateListener, isEmpty);
    final runs = seen.length;
    ed.clearHistory(); // already empty: nothing to tell
    expect(seen.length, runs);
    e.dispose();
  });

  group('an Effect that changes what it read (FR-19)', () {
    test('runs again until what it read is stable', () {
      final a = Cell(0);
      final seen = <int>[];
      final e = Effect(() {
        final v = a.state;
        seen.add(v);
        if (v < 3) a.set(v + 1);
      });
      expect(seen, [0, 1, 2, 3]);
      expect(a.peek, 3);
      e.dispose();
    });

    test('sees a Derived whose source it changed', () {
      final a = Cell(0);
      final d = Derived(() => a.state * 2);
      final seen = <int>[];
      final e = Effect(() {
        seen.add(d.state);
        if (a.peek == 0) a.set(1);
      });
      expect(seen.last, 2);
      e.dispose();
    });

    test('a run that changes it every time stops after a cap', () {
      final a = Cell(0);
      var runs = 0;
      final e = Effect(() {
        runs++;
        a.set(a.state + 1);
      });
      expect(runs, lessThan(200));
      expect(e.isDisposed, isFalse);
      e.dispose();
    });
  });

  group('inline formula reload', () {
    Future<void> settle() async {
      for (var i = 0; i < 200; i++) {
        if (debugInlineReloadDeriveds().isEmpty) return;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
    }

    test('a reload asked for while one runs does not shift its list', () async {
      await settle();
      final c = Cell(1);
      final first = Derived(() => c.state + 1);
      final second = Derived(() => c.state + 2);
      first.peek;
      second.peek;
      debugReassembleDerived();
      final running = debugInlineReloadDeriveds();
      expect(running, containsAll(<Object>[first, second]));
      first.dispose();
      debugReassembleDerived(); // overlaps: must wait
      expect(debugInlineReloadDeriveds(), running);
      await settle();
      second.dispose();
    });

    test('keeps no Derived alive once the reload is done', () async {
      await settle();
      final c = Cell(1);
      final d = Derived(() => c.state + 1);
      d.peek;
      debugReassembleDerived();
      expect(debugInlineReloadDeriveds(), contains(d));
      await settle();
      expect(debugInlineReloadDeriveds(), isEmpty);
      d.dispose();
    });
  });

  test('a reload whose formula now throws reruns tracking readers', () {
    factor = 2;
    final c = Cell(1);
    final d = Derived(() {
      if (factor == 0) throw StateError('broken');
      return c.state * factor;
    });
    d.peek;
    var runs = 0;
    Object? lastError;
    final e = Effect(() {
      runs++;
      try {
        d.state;
      } on StateError catch (error) {
        lastError = error;
      }
    });
    expect(runs, 1);
    factor = 0;
    debugReassembleDerived();
    expect(runs, 2);
    expect(lastError, isA<StateError>());
    factor = 2;
    e.dispose();
    d.dispose();
  });

  test('an Effect that catches a throwing Derived keeps running', () {
    final a = Cell(0);
    final d = Derived(() => tenTimes(a.state));
    final log = <String>[];
    final e = Effect(() {
      try {
        log.add('${d.state}');
      } on StateError {
        log.add('caught');
      }
    });
    expect(log, ['caught']);
    expect(e.isDisposed, isFalse);
    a.set(1);
    expect(log, ['caught', '10']);
    e.dispose();
  });

  test('a listener added in the error state hears the first recovery', () {
    final a = Cell(0);
    final d = Derived(() => tenTimes(a.state));
    var heard = 0;
    // Adding the listener no longer throws the compute error.
    d.addListener(() => heard++);
    expect(() => d.peek, throwsStateError);
    a.set(1);
    expect(heard, 1);
    expect(d.peek, 10);
    a.set(2);
    expect(heard, 2);
  });

  test('a recovery read before the push still reaches the listener', () {
    final a = Cell(0);
    final d = Derived(() => tenTimes(a.state));
    var heard = 0;
    d.addListener(() => heard++);
    batch(() {
      a.set(1);
      expect(d.peek, 10); // the read recomputes before the batch pushes
    });
    expect(heard, 1);
  });

  test('a recovery after a push that threw, read in a batch, notifies', () {
    final a = Cell(1);
    final d = Derived(() => tenTimes(a.state));
    var heard = 0;
    d.addListener(() => heard++);
    runZonedGuarded(() => a.set(0), (_, _) {}); // the push throws
    heard = 0;
    batch(() {
      a.set(2);
      expect(d.peek, 20);
    });
    expect(heard, 1);
  });

  test('a listener added after an unwatched error skips the catch-up', () {
    final a = Cell(0);
    final d = Derived(() => tenTimes(a.state));
    expect(() => d.peek, throwsStateError);
    a.set(1); // unwatched: nothing pushes
    var heard = 0;
    d.addListener(() => heard++);
    expect(heard, 0);
    expect(d.peek, 10);
    a.set(2);
    expect(heard, 1);
  });

  test('a listener added with a value still skips the catch-up (F1)', () {
    final a = Cell(1);
    final d = Derived(() => a.state * 10);
    expect(d.peek, 10);
    a.set(2); // unwatched: d is stale
    var heard = 0;
    d.addListener(() => heard++);
    expect(heard, 0);
    expect(d.peek, 20);
    a.set(3);
    expect(heard, 1);
  });

  test('once() with a throwing action runs it only once', () {
    final gate = Cell(0);
    late OnceStore s;
    runZonedGuarded(() {
      s = OnceStore(gate);
      gate.set(1);
      gate.set(2);
      gate.set(3);
    }, (_, _) {});
    expect(s.runs, 1);
  });
}
