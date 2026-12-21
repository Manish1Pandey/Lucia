// Lean cells: opt-in, non-store holders for one value. They must notify,
// track, batch, isolate listener errors and dispose like a Cell does.
// Runs on the VM, Chrome and --wasm.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show Tracker, debugListenerCount;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('LeanIntCell', () {
    test('reads, sets, updates and is a Readable<int>', () {
      final count = LeanIntCell(1);
      expect(count, isA<Readable<int>>());
      expect(count, isNot(isA<Store<int>>()));
      expect(count.value, 1);
      expect(count.state, 1);
      expect(count.peek, 1);
      count.value = 2;
      expect(count.value, 2);
      count.set(3);
      expect(count.peek, 3);
      count.update((v) => v * 10);
      expect(count.value, 30);
      count.value++;
      expect(count.value, 31);
      expect('$count', '31');
    });

    test('notifies on change; the same value does not notify (FR-02)', () {
      final count = LeanIntCell(0);
      final seen = <int>[];
      count.addListener(() => seen.add(count.value));
      count.value = 1;
      count.value = 1;
      count.set(2);
      count.set(2);
      expect(seen, [1, 2]);
    });

    test('alwaysNotify: every set notifies, also the same value', () {
      final count = LeanIntCell(0, alwaysNotify: true);
      var calls = 0;
      count.addListener(() => calls++);
      count.value = 0;
      count.value = 0;
      count.value = 1;
      expect(calls, 3);
      expect(count.value, 1);
    });

    test('alwaysNotify is kept with many listeners, tracking and dispose', () {
      final count = LeanIntCell(0, alwaysNotify: true);
      var a = 0;
      var b = 0;
      count.addListener(() => a++);
      count.value = 0;
      count.addListener(() => b++); // now through the link
      count.value = 0;
      expect((a, b), (2, 1));
      var stale = 0;
      final tracker = Tracker(() => stale++);
      tracker.track(() => count.value);
      count.value = 0;
      expect((a, b, stale), (3, 2, 1));
      count.dispose();
      count.value = 0;
      expect((a, b, stale), (3, 2, 1));
      expect(count.isDisposed, isTrue);
    });

    test('alwaysNotify inside a batch notifies once', () {
      final count = LeanIntCell(1, alwaysNotify: true);
      var calls = 0;
      count.addListener(() => calls++);
      batch(() {
        count.value = 1;
        count.value = 1;
      });
      expect(calls, 1);
    });

    test('a plain cell made disposed first, then read by a tracker', () {
      final count = LeanIntCell(0, alwaysNotify: true)..dispose();
      final tracker = Tracker(() {});
      expect(tracker.track(() => count.value), 0);
      expect(count.isDisposed, isTrue);
      count.value = 1;
      expect(count.peek, 0);
    });

    test('notify() notifies without a change', () {
      final count = LeanIntCell(5);
      var calls = 0;
      count.addListener(() => calls++);
      count.notify();
      expect(calls, 1);
      expect(count.value, 5);
    });

    test('many listeners: called in order, each once; removal works', () {
      final count = LeanIntCell(0);
      final log = <String>[];
      void a() => log.add('a');
      void b() => log.add('b');
      void c() => log.add('c');
      count
        ..addListener(a)
        ..addListener(b)
        ..addListener(c);
      count.value = 1;
      expect(log, ['a', 'b', 'c']);
      log.clear();
      count.removeListener(b);
      count.value = 2;
      expect(log, ['a', 'c']);
      log.clear();
      count
        ..removeListener(a)
        ..removeListener(c);
      count.value = 3;
      expect(log, isEmpty);
      expect(debugListenerCount(count), 0);
    });

    test('one listener added and removed again', () {
      final count = LeanIntCell(0);
      var calls = 0;
      void listener() => calls++;
      count.addListener(listener);
      expect(debugListenerCount(count), 1);
      count.removeListener(listener);
      expect(debugListenerCount(count), 0);
      count.removeListener(listener); // unknown: ignored
      count.value = 1;
      expect(calls, 0);
    });

    test('a listener added during a notification runs from the next one', () {
      final count = LeanIntCell(0);
      final log = <String>[];
      count.addListener(() {
        log.add('first ${count.value}');
        if (count.value == 1) {
          count.addListener(() => log.add('second ${count.value}'));
        }
      });
      count.value = 1;
      expect(log, ['first 1']);
      count.value = 2;
      expect(log, ['first 1', 'first 2', 'second 2']);
    });

    test('a throwing listener is reported; the others still run', () {
      final count = LeanIntCell(0);
      final errors = <Object>[];
      var after = 0;
      runZonedGuarded(() {
        count.addListener(() => throw StateError('boom'));
        count.value = 1; // single listener: fast path
        count.addListener(() => after++);
        count.value = 2; // two listeners: through the link
      }, (error, _) => errors.add(error));
      expect(errors, hasLength(2));
      expect(errors.every((e) => e is StateError), isTrue);
      expect(after, 1);
      expect(count.value, 2);
    });

    test('a throwing listener inside a tracked run leaves tracking intact', () {
      final count = LeanIntCell(0);
      final other = LeanIntCell(0);
      final errors = <Object>[];
      final derived = Derived(() => other.value * 2);
      runZonedGuarded(() {
        count.addListener(() => throw StateError('boom'));
        count.value = 1;
      }, (error, _) => errors.add(error));
      expect(errors, hasLength(1));
      expect(derived.state, 0);
      other.value = 4;
      expect(derived.state, 8);
    });

    test('dispose: later changes are ignored, reads keep the last value', () {
      final count = LeanIntCell(1);
      var calls = 0;
      count.addListener(() => calls++);
      expect(count.isDisposed, isFalse);
      count.dispose();
      expect(count.isDisposed, isTrue);
      count.value = 2;
      count.notify();
      expect(calls, 0);
      expect(count.value, 1);
      count.addListener(() => calls++);
      count.value = 3;
      expect(calls, 0);
      count.dispose(); // twice: no error
      expect(count.isDisposed, isTrue);
    });

    test('dispose after a link was made (two listeners)', () {
      final count = LeanIntCell(1);
      var calls = 0;
      count
        ..addListener(() => calls++)
        ..addListener(() => calls++);
      count.value = 2;
      expect(calls, 2);
      count.dispose();
      expect(count.isDisposed, isTrue);
      count.value = 3;
      expect(calls, 2);
      expect(count.peek, 2);
      expect(debugListenerCount(count), 0);
    });

    test('a disposed cell read in a tracker does not subscribe it', () {
      final count = LeanIntCell(1)..dispose();
      var stale = 0;
      final tracker = Tracker(() => stale++);
      expect(tracker.track(() => count.value), 1);
      count.value = 2;
      expect(stale, 0);
      expect(debugListenerCount(count), 0);
    });
  });

  group('tracking', () {
    test('Derived recomputes when a lean cell changes', () {
      final a = LeanIntCell(1);
      final b = LeanDoubleCell(0.5);
      var runs = 0;
      final sum = Derived(() {
        runs++;
        return a.value + b.value;
      });
      expect(sum.state, 1.5);
      a.value = 2;
      expect(sum.state, 2.5);
      b.value = 1.5;
      expect(sum.state, 3.5);
      a.value = 2; // same value: nothing to do
      expect(sum.state, 3.5);
      expect(runs, 3);
    });

    test('a followed Derived is notified, and its listener keeps working', () {
      final a = LeanIntCell(1);
      final doubled = Derived(() => a.value * 2);
      final seen = <int>[];
      doubled.addListener(() => seen.add(doubled.state));
      a.value = 2;
      a.value = 3;
      expect(seen, [4, 6]);
    });

    test('a plain listener and a tracker together', () {
      final a = LeanIntCell(0);
      var plain = 0;
      a.addListener(() => plain++);
      final seen = <int>[];
      final effect = Effect(() => seen.add(a.value));
      a.value = 1;
      a.value = 2;
      expect(plain, 2);
      expect(seen, [0, 1, 2]);
      effect.dispose();
      a.value = 3;
      expect(seen, [0, 1, 2]);
      expect(plain, 3);
    });

    test('Tracker (what Watch uses) goes stale on change, not on peek', () {
      final a = LeanStringCell('x');
      var stale = 0;
      final tracker = Tracker(() => stale++);
      expect(tracker.track(() => a.value), 'x');
      a.value = 'y';
      expect(stale, 1);
      tracker.track(() => a.peek); // reads nothing tracked
      a.value = 'z';
      expect(stale, 1);
      tracker.unsubscribe();
    });

    test('select: notified only when the slice changes (FR-10)', () {
      final a = LeanIntCell(1);
      var stale = 0;
      final tracker = Tracker(() => stale++);
      expect(tracker.track(() => a.select((v) => v.isEven)), isFalse);
      a.value = 3; // still odd
      expect(stale, 0);
      a.value = 4;
      expect(stale, 1);
      expect(a.select((v) => v * 2), 8);
      tracker.unsubscribe();
    });

    test('a generic LeanCell tracks too', () {
      final names = LeanCell<List<String>>(['a']);
      final count = Derived(() => names.value.length);
      expect(count.state, 1);
      names.value = ['a', 'b'];
      expect(count.state, 2);
      names.peek.add('c');
      names.notify();
      expect(count.state, 3);
    });
  });

  group('batch', () {
    test('one notification per cell at the end, with the final value', () {
      final a = LeanIntCell(0);
      final b = LeanBoolCell(false);
      final seenA = <int>[];
      var callsB = 0;
      a.addListener(() => seenA.add(a.value));
      b.addListener(() => callsB++);
      batch(() {
        a.value = 1;
        a.value = 2;
        b.toggle();
        expect(a.value, 2); // reads are current inside the batch
        expect(seenA, isEmpty);
      });
      expect(seenA, [2]);
      expect(callsB, 1);
      a.value = 3; // after the batch: notifies at once again
      expect(seenA, [2, 3]);
    });

    test('a Derived over two lean cells computes once per batch', () {
      final a = LeanIntCell(1);
      final b = LeanIntCell(2);
      var runs = 0;
      final sum = Derived(() {
        runs++;
        return a.value + b.value;
      });
      final seen = <int>[];
      sum.addListener(() => seen.add(sum.state));
      expect(runs, 1);
      batch(() {
        a.value = 10;
        b.value = 20;
      });
      expect(seen, [30]);
      expect(runs, 2);
    });
  });

  group('other kinds', () {
    test('LeanDoubleCell', () {
      final ratio = LeanDoubleCell(1.5);
      var calls = 0;
      ratio.addListener(() => calls++);
      ratio.value = 1.5;
      ratio.value = 2.5;
      ratio.update((v) => v * 2);
      expect(ratio.value, 5.0);
      expect(calls, 2);
      expect(ratio, isA<Readable<double>>());
    });

    test('LeanBoolCell', () {
      final on = LeanBoolCell(false);
      var calls = 0;
      on.addListener(() => calls++);
      on.toggle();
      on.value = true;
      on.set(false);
      expect(on.value, isFalse);
      expect(calls, 2);
      expect('$on', 'false');
    });

    test('LeanStringCell', () {
      final name = LeanStringCell('a', alwaysNotify: true);
      var calls = 0;
      name.addListener(() => calls++);
      name.value = 'a';
      name.update((v) => '${v}b');
      expect(name.value, 'ab');
      expect('$name', 'ab');
      expect(calls, 2);
    });

    test('LeanCell<T> compares with ==', () {
      final user = LeanCell<(String, int)>(('ann', 1));
      var calls = 0;
      user.addListener(() => calls++);
      user.value = ('ann', 1);
      user.value = ('bob', 2);
      expect(calls, 1);
      expect(user.state, ('bob', 2));
      final nullable = LeanCell<int?>(null);
      nullable.value = null;
      nullable.value = 1;
      expect(nullable.value, 1);
    });
  });

  group('streams', () {
    test('stream emits each change and closes on dispose', () async {
      final count = LeanIntCell(0);
      final events = <int>[];
      final done = Completer<void>();
      count.stream.listen(events.add, onDone: done.complete);
      count.value = 1;
      count.value = 1;
      count.value = 2;
      await Future<void>.delayed(Duration.zero);
      count.dispose();
      await done.future;
      expect(events, [1, 2]);
    });
  });
}
