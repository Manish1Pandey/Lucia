// Safety of the single-listener / single-observer notify path and the
// other change-path shortcuts: listeners that come and go during a
// notification, dispose during a notification, batches, `int` equality,
// and `Persist` restoring on first read.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class Saved extends Store<int> with Persist<int> {
  Saved() : super(0);

  @override
  String get persistKey => 'notify_path.saved';

  @override
  Object? toJson(int state) => state;

  @override
  int fromJson(Object? json) => json! as int;

  void put(int value) => set(value);
}

void main() {
  group('one listener', () {
    test('a listener removing itself is called once and never again', () {
      final cell = Cell(0);
      var calls = 0;
      late void Function() listener;
      listener = () {
        calls++;
        cell.removeListener(listener);
      };
      cell.addListener(listener);
      cell.set(1);
      cell.set(2);
      expect(calls, 1);
    });

    test('a listener adding a second one: the new one runs from the next '
        'change', () {
      final cell = Cell(0);
      final seen = <String>[];
      void second() => seen.add('second ${cell.peek}');
      var added = false;
      cell.addListener(() {
        seen.add('first ${cell.peek}');
        if (!added) {
          added = true;
          cell.addListener(second);
        }
      });
      cell.set(1);
      cell.set(2);
      expect(seen, ['first 1', 'first 2', 'second 2']);
    });

    test('back to one listener after two: still notified', () {
      final cell = Cell(0);
      var a = 0, b = 0;
      void listenerA() => a++;
      void listenerB() => b++;
      cell
        ..addListener(listenerA)
        ..addListener(listenerB);
      cell.set(1);
      cell.removeListener(listenerA);
      cell.set(2);
      cell.removeListener(listenerB);
      cell.set(3);
      cell.addListener(listenerA);
      cell.set(4);
      expect((a, b), (2, 2));
    });

    test('removing a listener that was never added changes nothing', () {
      final cell = Cell(0);
      var calls = 0;
      cell.addListener(() => calls++);
      cell.removeListener(() {});
      cell.set(1);
      expect(calls, 1);
    });

    test('the same listener added twice runs twice; removed once, once', () {
      final cell = Cell(0);
      var calls = 0;
      void listener() => calls++;
      cell
        ..addListener(listener)
        ..addListener(listener);
      cell.set(1);
      expect(calls, 2);
      cell.removeListener(listener);
      cell.set(2);
      expect(calls, 3);
    });

    test('dispose inside the only listener stops later changes', () {
      final cell = Cell(0);
      var calls = 0;
      cell.addListener(() {
        calls++;
        cell.dispose();
      });
      cell.set(1);
      cell.set(2);
      expect(calls, 1);
      expect(cell.isDisposed, isTrue);
      expect(cell.peek, 1);
    });

    test('dispose inside one of two listeners: the other still runs for '
        'that change', () {
      final cell = Cell(0);
      final seen = <String>[];
      cell
        ..addListener(() {
          seen.add('a');
          cell.dispose();
        })
        ..addListener(() => seen.add('b'));
      cell.set(1);
      cell.set(2);
      expect(seen, ['a', 'b']);
    });

    test('a listener removing the other one during a change: both run for '
        'that change, only the first after it', () {
      final cell = Cell(0);
      final seen = <String>[];
      void second() => seen.add('b${cell.peek}');
      cell
        ..addListener(() {
          seen.add('a${cell.peek}');
          cell.removeListener(second);
        })
        ..addListener(second);
      cell.set(1);
      cell.set(2);
      expect(seen, ['a1', 'b1', 'a2']);
    });

    test('an error in the only listener is reported and set returns', () {
      final cell = Cell(0);
      final errors = <Object>[];
      runZonedGuarded(() {
        cell.addListener(() => throw StateError('boom'));
        cell.set(1);
        expect(cell.peek, 1);
      }, (error, _) => errors.add(error));
      expect(errors, [isA<StateError>()]);
    });

    test('a list cell with one listener that removes itself', () {
      final items = ListCell<int>();
      var calls = 0;
      late void Function() listener;
      listener = () {
        calls++;
        items.removeListener(listener);
      };
      items.addListener(listener);
      items.add(1);
      items.add(2);
      items[0] = 5;
      expect(calls, 1);
      expect(items.peek, [5, 2]);
    });
  });

  group('one observer', () {
    test('a Derived as the only reader follows every change', () {
      final count = Cell(0);
      final doubled = Derived(() => count.state * 2);
      final seen = <int>[];
      doubled.addListener(() => seen.add(doubled.state));
      for (var i = 1; i <= 3; i++) {
        count.set(i);
      }
      expect(seen, [2, 4, 6]);
    });

    test('a listener joining a source that has one observer: both run', () {
      final count = Cell(0);
      final doubled = Derived(() => count.state * 2);
      final derivedSeen = <int>[];
      final plainSeen = <int>[];
      doubled.addListener(() => derivedSeen.add(doubled.state));
      count.set(1);
      count.addListener(() => plainSeen.add(count.peek));
      count.set(2);
      expect(derivedSeen, [2, 4]);
      expect(plainSeen, [2]);
    });

    test('a Derived that stops listening is no longer notified', () {
      final count = Cell(0);
      var computed = 0;
      final doubled = Derived(() {
        computed++;
        return count.state * 2;
      });
      void listener() {}
      doubled.addListener(listener);
      count.set(1);
      final before = computed;
      doubled.removeListener(listener);
      count.set(2);
      count.set(3);
      expect(computed, before);
      expect(doubled.state, 6);
    });
  });

  group('batch', () {
    test('changes inside a batch notify once at its end, also on the fast '
        'path stores', () {
      final cell = Cell(0);
      final items = ListCell<int>();
      var cellCalls = 0, itemCalls = 0;
      cell.addListener(() => cellCalls++);
      items.addListener(() => itemCalls++);
      batch(() {
        cell.set(1);
        cell.set(2);
        items.add(1);
        items.add(2);
        items[0] = 9;
        expect(cellCalls + itemCalls, 0);
      });
      expect((cellCalls, itemCalls), (1, 1));
      cell.set(3);
      items.add(3);
      expect((cellCalls, itemCalls), (2, 2));
    });

    test('a batch that throws still ends: later changes notify at once', () {
      final cell = Cell(0);
      var calls = 0;
      cell.addListener(() => calls++);
      expect(
        () => batch(() {
          cell.set(1);
          throw StateError('stop');
        }),
        throwsStateError,
      );
      expect(calls, 1);
      cell.set(2);
      expect(calls, 2);
    });

    test('a change made by a listener while a batch flushes notifies', () {
      final a = Cell(0);
      final b = Cell(0);
      final seen = <int>[];
      a.addListener(() => b.set(a.peek * 10));
      b.addListener(() => seen.add(b.peek));
      batch(() => a.set(1));
      expect(seen, [10]);
    });
  });

  group('equality', () {
    test('setting the same int notifies nothing; a different one does', () {
      final cell = Cell(1);
      var calls = 0;
      cell.addListener(() => calls++);
      cell.set(1);
      cell.set(2);
      cell.set(2);
      expect(calls, 1);
    });

    test('large ints compare by value', () {
      const big = 1 << 62;
      final cell = Cell(big);
      var calls = 0;
      cell.addListener(() => calls++);
      cell.set(int.parse('$big'));
      expect(calls, 0);
      cell.set(big + 1);
      expect(calls, 1);
    });

    test('a nullable int cell moving to and from null notifies', () {
      final cell = Cell<int?>(null);
      var calls = 0;
      cell.addListener(() => calls++);
      cell.set(null);
      cell.set(1);
      cell.set(null);
      expect(calls, 2);
    });

    test('num cells: 1 and 1.0 are equal, as with ==', () {
      final cell = Cell<num>(1);
      var calls = 0;
      cell.addListener(() => calls++);
      cell.set(1.0);
      expect(calls, 0);
    });

    test('NaN is never equal to itself, as with ==', () {
      final cell = Cell(double.nan);
      var calls = 0;
      cell.addListener(() => calls++);
      cell.set(double.nan);
      expect(calls, 1);
    });

    test('custom == is still used for other types', () {
      final cell = Cell('a');
      var calls = 0;
      cell.addListener(() => calls++);
      cell.set(String.fromCharCodes('a'.codeUnits));
      expect(calls, 0);
    });
  });

  group('Persist', () {
    test('state and peek restore the saved value on first read', () {
      Lucia.storage = MemoryStorage()..write('notify_path.saved', 7);
      addTearDown(() => Lucia.storage = null);
      expect(Saved().state, 7);
      expect(Saved().peek, 7);
    });

    test('a restored store changes and notifies as usual', () async {
      final storage = MemoryStorage();
      await storage.write('notify_path.saved', 3);
      Lucia.storage = storage;
      addTearDown(() => Lucia.storage = null);
      final store = Saved();
      var calls = 0;
      store.addListener(() => calls++);
      store.put(3);
      expect(calls, 0);
      store.put(4);
      expect(calls, 1);
      await Future<void>.delayed(Duration.zero);
      expect(Lucia.storage!.read('notify_path.saved'), 4);
    });
  });
}
