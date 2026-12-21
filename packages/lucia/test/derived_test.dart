// Tests change some stores directly to check the store itself.
// ignore_for_file: invalid_use_of_protected_member

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

void main() {
  group('FR-12 derived values', () {
    test('recomputes only when a dependency changes', () {
      final a = CounterStore(1);
      final b = CounterStore(10);
      var computes = 0;
      final doubled = Derived(() {
        computes++;
        return a.state * 2;
      });
      var notified = 0;
      doubled.addListener(() => notified++);
      expect(doubled.state, 2);
      expect(computes, 1);

      b.increment(); // unrelated
      expect(computes, 1);
      expect(notified, 0);

      a.increment();
      expect(computes, 2);
      expect(notified, 1);
      expect(doubled.state, 4);
    });

    test('equal result does not notify', () {
      final a = CounterStore(1);
      final isPositive = Derived(() => a.state > 0);
      var notified = 0;
      isPositive.addListener(() => notified++);
      a.increment();
      expect(notified, 0);
      a.set(-5);
      expect(notified, 1);
    });

    test('unobserved: cached until a dependency changes', () {
      final a = CounterStore(1);
      var computes = 0;
      final d = Derived(() {
        computes++;
        return a.state + 1;
      });
      expect(d.peek, 2);
      expect(d.peek, 2);
      expect(computes, 1);
      a.increment();
      expect(d.peek, 3);
      expect(computes, 2);
    });

    test('a select dependency ignores changes to other slices', () {
      final profile = ProfileStore();
      var computes = 0;
      final greeting = Derived(() {
        computes++;
        return 'Hi ${profile.select((p) => p.name)}';
      });
      var notified = 0;
      greeting.addListener(() => notified++);
      profile.birthday();
      expect(computes, 1);
      expect(notified, 0);
      profile.rename('Bo');
      expect(greeting.state, 'Hi Bo');
      expect(notified, 1);
    });

    test('diamond: no glitch, one notification per change', () {
      final a = CounterStore(1);
      final times2 = Derived(() => a.state * 2);
      final times3 = Derived(() => a.state * 3);
      final seen = <int>[];
      final sum = Derived(() {
        final v = times2.state + times3.state;
        seen.add(v);
        return v;
      });
      var notified = 0;
      sum.addListener(() => notified++);
      a.increment();
      a.increment();
      expect(seen, [5, 10, 15]); // never a half-updated 7 or 8
      expect(notified, 2);
    });

    test('chained derived values work unobserved', () {
      final a = CounterStore(2);
      final sq = Derived(() => a.state * a.state);
      final plus = Derived(() => sq.state + 1);
      expect(plus.peek, 5);
      a.increment();
      expect(plus.peek, 10);
    });

    test('drops its subscriptions when the last listener leaves', () {
      final a = CounterStore(1);
      var computes = 0;
      final d = Derived(() {
        computes++;
        return a.state;
      });
      void listener() {}
      d.addListener(listener);
      d.removeListener(listener);
      a.increment(); // no subscription: nothing recomputes eagerly
      expect(computes, 1);
      expect(d.peek, 2); // pulled on read
      d.addListener(listener); // resubscribes without recomputing
      expect(computes, 2);
      a.increment();
      expect(computes, 3);
    });

    test(
      'reading itself is an error; disposed derived keeps its last value',
      () {
        late Derived<int> self;
        self = Derived(() => self.peek);
        expect(() => self.peek, throwsStateError);

        final a = CounterStore(1);
        final d = Derived(() => a.state);
        expect(d.peek, 1);
        d.dispose();
        d.addListener(() {});
        expect(d.peek, 1);
        expect(
          () => Derived(() => 0)
            ..dispose()
            ..peek,
          throwsStateError,
        );
      },
    );
  });
}
