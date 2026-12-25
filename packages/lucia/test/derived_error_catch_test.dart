import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

void main() {
  group('a Derived that catches its source error', () {
    test('peek returns the fallback also with a cached value', () {
      final b = Cell<int>(1);
      final e = Derived<int>(
        () => b.state < 0 ? throw StateError('neg') : b.state,
      );
      final f = Derived<int>(() {
        try {
          return e.state;
        } catch (_) {
          return -100;
        }
      });
      expect(f.peek, 1);
      b.value = -2;
      expect(f.peek, -100);
      b.value = 1;
      expect(f.peek, 1);
      b.value = -3;
      expect(f.peek, -100);
    });

    test('followers see the fallback when the source push fails', () {
      final errors = <Object>[];
      final seen = <int>[];
      runZonedGuarded(() {
        final b = Cell<int>(-1);
        final e = Derived<int>(
          () => b.state < 0 ? throw StateError('neg') : b.state,
        );
        final f = Derived<int>(() {
          try {
            return e.state;
          } catch (_) {
            return -100;
          }
        });
        Effect(() => seen.add(f.state));
        b.value = 5;
        expect(seen, [-100, 5]);
        b.value = -2;
        expect(seen, [-100, 5, -100]);
        expect(f.peek, -100);
        b.value = 5;
        expect(seen, [-100, 5, -100, 5]);
      }, (error, _) => errors.add(error));
      expect(seen, [-100, 5, -100, 5]);
    });
  });

  test('Source recovery read before changed still reaches its follower', () {
    var ok = false;
    void Function()? changed;
    final s = Source<int>(
      read: () => ok ? 42 : throw StateError('not ready'),
      subscribe: (c) {
        changed = c;
        return () => changed = null;
      },
    );
    final seen = <Object>[];
    final effect = Effect(() {
      try {
        seen.add(s.state);
      } catch (_) {
        seen.add('error');
      }
    });
    expect(seen, ['error']);
    expect(changed, isNotNull);
    ok = true;
    expect(s.peek, 42);
    expect(seen, ['error', 42]);
    changed?.call();
    expect(seen, ['error', 42]);
    effect.dispose();
  });

  test('Source recovery read inside a run notifies after the run', () {
    var ok = false;
    final s = Source<int>(
      read: () => ok ? 7 : throw StateError('not ready'),
      subscribe: (_) => () {},
    );
    final other = Cell<int>(0);
    final first = <Object>[];
    final second = <Object>[];
    Effect(() {
      try {
        first.add(s.state);
      } catch (_) {
        first.add('error');
      }
    });
    Effect(() {
      other.state;
      try {
        second.add(s.state);
      } catch (_) {
        second.add('error');
      }
    });
    ok = true;
    other.value = 1; // the second effect reads the recovered value first
    expect(second, ['error', 7]);
    expect(first, ['error', 7]);
  });
}
