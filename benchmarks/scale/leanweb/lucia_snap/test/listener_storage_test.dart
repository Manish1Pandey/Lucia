// The compact listener storage of a source: one listener and one observer
// in fields, both lists in one holder allocated from the second of a kind,
// and the change count sharing a field with the flags.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;

void main() {
  test('listeners and observers move to lists and back, in any order', () {
    final cell = Cell(0);
    final log = <String>[];
    void a() => log.add('a');
    void b() => log.add('b');
    void c() => log.add('c');

    cell.addListener(a);
    final d1 = Derived(() => cell.state * 2)..addListener(() => log.add('d1'));
    expect(debugListenerCount(cell), 2);
    cell.addListener(b); // listeners -> list, observer stays in its field
    final d2 = Derived(() => cell.state * 3)..addListener(() => log.add('d2'));
    expect(debugListenerCount(cell), 4); // both kinds in lists
    cell.addListener(c);
    expect(debugListenerCount(cell), 5);

    cell.set(1);
    expect(log, ['d1', 'd2', 'a', 'b', 'c']); // observers first, in order
    log.clear();

    cell.removeListener(b);
    cell.removeListener(a); // listeners back to one field
    expect(debugListenerCount(cell), 3);
    cell.set(2);
    expect(log, ['d1', 'd2', 'c']);
    log.clear();

    d1.dispose(); // observers back to one field: no lists left
    expect(debugListenerCount(cell), 2);
    cell.set(3);
    expect(log, ['d2', 'c']);
    log.clear();

    // Lists again after going back to fields.
    cell.addListener(a);
    cell.addListener(b);
    cell.set(4);
    expect(log, ['d2', 'c', 'a', 'b']);
    log.clear();

    cell.removeListener(c);
    cell.removeListener(a);
    cell.removeListener(b);
    d2.dispose();
    expect(debugListenerCount(cell), 0);
    cell.set(5);
    expect(log, isEmpty);
  });

  test('removing an unknown listener changes nothing', () {
    final cell = Cell(0);
    var calls = 0;
    void a() => calls++;
    void b() => calls++;
    cell.removeListener(a);
    cell.addListener(a);
    cell.removeListener(b);
    cell.addListener(b);
    cell.removeListener(() {});
    expect(debugListenerCount(cell), 2);
    cell.set(1);
    expect(calls, 2);
  });

  test('a listener added by an observer during a change, one of each', () {
    final cell = Cell(0);
    final log = <String>[];
    var added = false;
    cell.addListener(() => log.add('first'));
    Derived(() => cell.state).addListener(() {
      log.add('derived');
      if (!added) {
        added = true;
        cell.addListener(() => log.add('late'));
      }
    });
    cell.set(1);
    // Listeners are snapshotted after the observers ran.
    expect(log, ['derived', 'first', 'late']);
  });

  test('versions keep counting across many changes and after dispose', () {
    final cell = Cell(0);
    final doubled = Derived(() => cell.state * 2);
    for (var i = 1; i <= 10000; i++) {
      cell.set(i);
      if (i % 997 == 0) expect(doubled.state, i * 2);
    }
    expect(doubled.state, 20000);
    final list = ListCell<int>();
    final length = Derived(() => list.length);
    for (var i = 0; i < 1000; i++) {
      list.add(i);
    }
    expect(length.state, 1000);
    cell.dispose();
    expect(cell.isDisposed, isTrue);
    cell.set(-1);
    expect(cell.peek, 10000);
    expect(doubled.state, 20000);
  });

  test('Undo and Persist flags survive changes (flags share the field)', () {
    final store = _Editor();
    for (var i = 1; i <= 20; i++) {
      store.put('v$i');
    }
    store.undo();
    expect(store.state, 'v19');
    store.dispose();
    expect(store.isDisposed, isTrue);
  });
}

class _Editor extends Store<String> with Undo<String> {
  _Editor() : super('');
  void put(String value) => set(value);
}
