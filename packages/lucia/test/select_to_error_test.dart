// Regression tests: a select() reader runs again when its source or its
// selector starts throwing (good value to error), so the reader meets the
// error itself instead of keeping its old value while the error goes to
// the writer's zone.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

/// Runs [body] and returns the errors that reached the zone.
List<Object> _zoneErrors(void Function() body) {
  final errors = <Object>[];
  runZonedGuarded(body, (e, _) => errors.add(e));
  return errors;
}

void main() {
  group('select() follows a source into an error', () {
    test('Cell with a selector that starts throwing', () {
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
        list.value = [2];
        e.dispose();
      });
      expect(errors, isEmpty);
      expect(seen, [1, 'E', 2]);
    });

    test('Derived that starts throwing', () {
      final seen = <Object?>[];
      final errors = _zoneErrors(() {
        final s = Cell<int>(0);
        final d = Derived(() {
          if (s.state == 1) throw 'x';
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
      // The observed Derived reports its own failing recompute once, exactly
      // as it does for a reader of `.state`; the reader must still meet it.
      expect(errors, ['x']);
      expect(seen, [100, 'E', 102]);
    });

    test('LeanIntCell with a selector that starts throwing', () {
      final seen = <Object?>[];
      final errors = _zoneErrors(() {
        final n = LeanIntCell(1);
        final e = Effect(() {
          try {
            seen.add(n.select((x) => x == 0 ? throw StateError('zero') : x));
          } catch (_) {
            seen.add('E');
          }
        });
        n.set(0);
        n.set(4);
        e.dispose();
      });
      expect(errors, isEmpty);
      expect(seen, [1, 'E', 4]);
    });

    test('unrelated changes still do not re-run the reader', () {
      final cell = Cell<List<int>>([1, 2]);
      var runs = 0;
      final e = Effect(() {
        runs++;
        cell.select((l) => l.first);
      });
      cell.value = [1, 3];
      expect(runs, 1);
      e.dispose();
    });
  });
}
