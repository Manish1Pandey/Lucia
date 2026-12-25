// Regression tests: a select() reader runs again when its source or its
// selector starts throwing (good value to error), for stores and for a
// Derived reader, so the reader meets the error itself instead of keeping
// its old value while the error goes to the writer's zone.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class _Items extends Store<List<int>> {
  _Items() : super(const [1]);
  void put(List<int> v) => set(v);
}

List<Object> _zoneErrors(void Function() body) {
  final errors = <Object>[];
  runZonedGuarded(body, (e, _) => errors.add(e));
  return errors;
}

void main() {
  test('Store.select reader meets a selector that starts throwing', () {
    final seen = <Object?>[];
    final errors = _zoneErrors(() {
      final store = _Items();
      final e = Effect(() {
        try {
          seen.add(store.select((l) => l.first));
        } catch (_) {
          seen.add('E');
        }
      });
      store.put(const []);
      store.put(const [7]);
      e.dispose();
      store.dispose();
    });
    expect(errors, isEmpty);
    expect(seen, [1, 'E', 7]);
  });

  test('Derived reading Cell.select follows the selector into an error', () {
    final seen = <Object?>[];
    final errors = _zoneErrors(() {
      final list = Cell<List<int>>([1]);
      final first = Derived(() {
        try {
          return list.select((l) => l.first);
        } catch (_) {
          return -1;
        }
      });
      final e = Effect(() => seen.add(first.state));
      list.value = [];
      list.value = [5];
      e.dispose();
    });
    expect(errors, isEmpty);
    expect(seen, [1, -1, 5]);
  });

  test('Effect reading Cell.select meets a selector that starts throwing', () {
    final seen = <Object?>[];
    final errors = _zoneErrors(() {
      final list = Cell<List<int>>([1]);
      final e = Effect(() {
        try {
          seen.add(list.select((l) => l.first));
        } catch (_) {
          seen.add('E');
        }
      });
      list.value = [];
      list.value = [3];
      e.dispose();
    });
    expect(errors, isEmpty);
    expect(seen, [1, 'E', 3]);
  });

  test('Effect reading Derived.select meets a source that starts throwing',
      () {
    final seen = <Object?>[];
    final errors = _zoneErrors(() {
      final s = Cell<int>(0);
      final d = Derived(() {
        if (s.state == 1) throw StateError('x');
        return s.state;
      });
      final e = Effect(() {
        try {
          seen.add(d.select((v) => v + 100));
        } catch (_) {
          seen.add('E');
        }
      });
      s.value = 1;
      s.value = 2;
      e.dispose();
    });
    // The failing Derived reports its own push-recompute error once, exactly
    // as it does for a reader of `.state`; the reader still meets the error.
    expect(errors, hasLength(1));
    expect(seen, [100, 'E', 102]);
  });

  test('Effect reading LeanIntCell.select meets a selector that throws', () {
    final seen = <Object?>[];
    final errors = _zoneErrors(() {
      final n = LeanIntCell(1);
      final e = Effect(() {
        try {
          seen.add(n.select((v) => v == 0 ? throw StateError('zero') : 10 ~/ v));
        } catch (_) {
          seen.add('E');
        }
      });
      n.value = 0;
      n.value = 5;
      e.dispose();
    });
    expect(errors, isEmpty);
    expect(seen, [10, 'E', 2]);
  });
}
