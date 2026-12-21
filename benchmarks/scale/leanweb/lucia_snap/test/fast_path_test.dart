// Safety of the optimized change path: errors thrown while a Derived
// recomputes after a change, the "nothing changed" read shortcut, and
// cancelled runs that leave work behind.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class LeftBehind extends Store<int> {
  LeftBehind() : super(0);

  // The body finishes at once but leaves a timer that sets the state later.
  Future<void> start(int value) => restartable(start, () {
    Timer(const Duration(milliseconds: 10), () => set(value));
  });
}

void main() {
  test(
    'a Derived that throws after a change reports the error and recovers',
    () {
      final count = Cell(0);
      final checked = Derived(() {
        if (count.state == 1) throw StateError('bad value');
        return count.state * 10;
      });
      final seen = <int>[];
      checked.addListener(() => seen.add(checked.state));

      final errors = <Object>[];
      runZonedGuarded(() => count.set(1), (error, _) => errors.add(error));
      expect(errors.single, isA<StateError>());

      // Still subscribed and computing normally.
      count.set(2);
      expect(checked.state, 20);
      expect(seen, [20]);

      // Tracking was not left switched on: a later Effect sees only what it
      // reads itself.
      final other = Cell('a');
      final log = <String>[];
      final effect = Effect(() => log.add(other.state));
      count.set(3);
      other.set('b');
      expect(log, ['a', 'b']);
      effect.dispose();
    },
  );

  test(
    'a throwing Derived among several observers does not stop the others',
    () {
      final count = Cell(0);
      final bad = Derived<int>(() {
        if (count.state == 1) throw StateError('bad');
        return count.state;
      });
      final good = Derived(() => count.state + 100);
      final badSeen = <int>[];
      final goodSeen = <int>[];
      bad.addListener(() => badSeen.add(bad.state));
      good.addListener(() => goodSeen.add(good.state));

      final errors = <Object>[];
      runZonedGuarded(() => count.set(1), (error, _) => errors.add(error));
      expect(errors, hasLength(1));
      expect(goodSeen, [101]);

      count.set(2);
      expect(badSeen, [2]);
      expect(goodSeen, [101, 102]);
    },
  );

  test(
    'a Derived that starts reading a new store after a change follows it',
    () {
      final useB = Cell(false);
      final b = Cell(1);
      final picked = Derived(() => useB.state ? b.state : 0);
      final seen = <int>[];
      picked.addListener(() => seen.add(picked.state));

      useB.set(true); // recomputes on the change path and now reads b
      b.set(5);
      expect(seen, [1, 5]);

      useB.set(false); // stops reading b
      b.set(9);
      expect(seen, [1, 5, 0]);
    },
  );

  test('a failed recompute still listens to what it read before failing', () {
    final a = Cell(0);
    final b = Cell(0);
    final value = Derived(() {
      if (a.state == 0) return 0;
      if (b.state < 10) throw StateError('b too small');
      return b.state;
    });
    final seen = <int>[];
    value.addListener(() => seen.add(value.state));

    final errors = <Object>[];
    runZonedGuarded(() {
      a.set(1); // reads b for the first time, then throws
      b.set(20); // so a change of b must recompute it
    }, (error, _) => errors.add(error));
    expect(errors, hasLength(1));
    expect(seen, [20]);
  });

  test(
    'reading a Derived after an unrelated change still checks its sources',
    () {
      final a = Cell(1);
      final b = Cell(1);
      var runs = 0;
      final doubled = Derived(() {
        runs++;
        return a.state * 2;
      });
      expect(doubled.state, 2);
      b.set(2); // unrelated change: no recompute needed
      expect(doubled.state, 2);
      expect(runs, 1);
      a.set(5);
      expect(doubled.state, 10);
      expect(runs, 2);
    },
  );

  test('a Derived read inside a batch is not computed again at its end', () {
    final a = Cell(1);
    var runs = 0;
    final doubled = Derived(() {
      runs++;
      return a.state * 2;
    });
    final seen = <int>[];
    doubled.addListener(() => seen.add(doubled.state));
    expect(runs, 1);
    batch(() {
      a.set(2);
      expect(doubled.state, 4);
    });
    expect(runs, 2);
    expect(seen, [4]);
  });

  test('a Derived reading itself still throws', () {
    late final Derived<int> self;
    self = Derived(() => self.state + 1);
    expect(() => self.state, throwsStateError);
  });

  test('work left behind by a cancelled run cannot change state', () async {
    final store = LeftBehind();
    await store.start(1); // body done, its timer still pending
    await store.start(2); // cancels the first run
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(store.state, 2);
    store.dispose();
  });
}
