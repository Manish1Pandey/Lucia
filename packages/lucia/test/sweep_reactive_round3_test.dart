// Regression tests for the round-3 reactive core sweep: once() that fires
// on its first run, an Effect that records a caught Derived error, a
// follower added while a deeper Derived throws, a reload that fixes a
// followed Derived in its error state, and Undo steps used up without a
// state change.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart'
    show debugListenerCount, debugReassembleDerived;

class _OnceStore extends Store<int> {
  _OnceStore() : super(0);
  final ready = Cell(false);
  final counter = Cell(0);
  int runs = 0;

  void watchReady() => once(() => ready.state, () {
    runs++;
    counter.set(counter.state + 1);
  });

  void watchSelf() => once(() => state >= 0, () {
    runs++;
    set(state + 1);
  });
}

class _Editor extends Store<String> with Undo<String> {
  _Editor() : super('A');
  @override
  bool keepInHistory(String s) => s != 'L';
  void type(String s) => set(s);
}

var _broken = false;
int _formula(int v) => _broken ? throw StateError('bad') : v * 10;

/// Runs [body] and returns the warnings Lucia logged meanwhile.
List<String> _warnings(void Function() body) {
  final warnings = <String>[];
  runZoned(body, zoneSpecification: ZoneSpecification(
    print: (self, parent, zone, line) => warnings.add(line),
  ));
  return [for (final w in warnings) if (w.contains('runs in a row')) w];
}

void main() {
  group('once() true at creation', () {
    test('an action that changes a store it reads runs once', () {
      final s = _OnceStore();
      s.ready.set(true);
      final warnings = _warnings(s.watchReady);
      expect(s.runs, 1);
      expect(s.counter.peek, 1);
      expect(warnings, isEmpty);
      s.counter.set(5);
      s.ready.set(false);
      s.ready.set(true);
      expect(s.runs, 1);
    });

    test('an action that sets the store itself runs once', () {
      final s = _OnceStore();
      final warnings = _warnings(s.watchSelf);
      expect(s.runs, 1);
      expect(s.peek, 1);
      expect(warnings, isEmpty);
      s.set(7);
      expect(s.runs, 1);
    });

    test('firing on a later change still runs once', () {
      final s = _OnceStore()..watchReady();
      expect(s.runs, 0);
      s.ready.set(true);
      expect(s.runs, 1);
      expect(s.counter.peek, 1);
    });
  });

  group('an Effect that records a caught Derived error', () {
    test('runs once at creation, not 101 times', () {
      final s = Cell(2);
      final d = Derived(() => s.state == 2 ? throw StateError('bad') : s.state);
      final errors = Cell<List<String>>([]);
      var runs = 0;
      final warnings = _warnings(() {
        Effect(() {
          runs++;
          try {
            d.state;
          } catch (_) {
            errors.set([...errors.peek, 'err']);
          }
        });
      });
      expect(runs, 1);
      expect(errors.peek, ['err']);
      expect(warnings, isEmpty);
      // Still hears the recovery.
      s.set(3);
      expect(runs, 2);
    });

    test('a run that makes a Derived throw runs again to meet the error', () {
      final s = Cell(1);
      final d = Derived(() => s.state == 2 ? throw StateError('bad') : s.state);
      final seen = <Object>[];
      Effect(() {
        try {
          seen.add(d.state);
        } catch (_) {
          seen.add('err');
        }
        if (s.peek == 1) s.set(2);
      });
      expect(seen, [1, 'err']);
    });
  });

  group('a follower added while a deeper Derived throws', () {
    test('the middle Derived subscribes and the recovery is heard', () {
      final a = Cell(1);
      final inner = Derived(
        () => a.state == 2 ? throw StateError('bad') : a.state,
      );
      final outer = Derived(() => inner.state * 10);
      expect(outer.peek, 10);
      a.set(2);
      final seen = <Object>[];
      Effect(() {
        try {
          seen.add(outer.state);
        } catch (_) {
          seen.add('err');
        }
      });
      expect(debugListenerCount(outer), 1);
      expect(debugListenerCount(inner), 1);
      expect(debugListenerCount(a), 1);
      a.set(3);
      expect(seen, ['err', 30]);
      a.set(4);
      expect(seen, ['err', 30, 40]);
    });
  });

  group('hot reload of a followed Derived in its error state', () {
    tearDown(() => _broken = false);

    test('a reload that fixes the formula re-runs the Effect', () {
      runZonedGuarded(() {
        final s = Cell(1);
        final d = Derived(() => _formula(s.state));
        final seen = <Object>[];
        Effect(() {
          try {
            seen.add(d.state);
          } catch (_) {
            seen.add('err');
          }
        });
        _broken = true;
        debugReassembleDerived();
        expect(seen, [10, 'err']);
        _broken = false;
        debugReassembleDerived();
        expect(seen, [10, 'err', 10]);
      }, (e, _) => fail('unexpected zone error: $e'));
    });
  });

  group('Undo step used up without a state change', () {
    test('canUndo followers hear the change', () {
      final e = _Editor();
      final seen = <bool>[];
      Effect(() => seen.add(e.canUndo));
      e.type('L');
      e.type('A');
      expect(e.canUndo, isTrue);
      e.undo();
      expect(e.peek, 'A');
      expect(e.canUndo, isFalse);
      expect(seen.last, isFalse);
    });
  });
}
