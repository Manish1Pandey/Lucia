// ListCell's walks (fold, reduce, every, any, firstWhere, lastWhere,
// singleWhere, indexWhere) subscribe once and give the same results and
// errors as `List`; and a Derived stays correct when the shared change
// clock moves only for stores some tracker has read (dart2js, dart2wasm).
// Runs on the VM, `--platform chrome` and `--platform chrome --wasm`.
import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('walks give the same results as List', () {
    final cell = ListCell<int>([3, 1, 4, 1, 5]);
    final plain = [3, 1, 4, 1, 5];
    expect(
      cell.fold<int>(0, (s, e) => s + e),
      plain.fold<int>(0, (s, e) => s + e),
    );
    expect(cell.reduce((a, b) => a > b ? a : b), 5);
    expect(cell.every((e) => e > 0), isTrue);
    expect(cell.every((e) => e > 1), isFalse);
    expect(cell.any((e) => e == 4), isTrue);
    expect(cell.any((e) => e == 9), isFalse);
    expect(cell.firstWhere((e) => e == 1), 1);
    expect(cell.firstWhere((e) => e > 9, orElse: () => -1), -1);
    expect(cell.lastWhere((e) => e < 4), 1);
    expect(cell.lastWhere((e) => e > 9, orElse: () => -2), -2);
    expect(cell.singleWhere((e) => e == 4), 4);
    expect(cell.singleWhere((e) => e > 9, orElse: () => -3), -3);
    expect(cell.indexWhere((e) => e == 1), 1);
    expect(cell.indexWhere((e) => e == 1, 2), 3);
    expect(cell.indexWhere((e) => e == 9), -1);
  });

  test('walks throw what List throws', () {
    final empty = ListCell<int>();
    expect(() => empty.reduce((a, b) => a + b), throwsStateError);
    expect(() => empty.firstWhere((e) => true), throwsStateError);
    expect(() => empty.lastWhere((e) => true), throwsStateError);
    final two = ListCell<int>([1, 1]);
    expect(() => two.singleWhere((e) => e == 1), throwsStateError);
    // A change made during the walk is seen, as on a plain list.
    final cell = ListCell<int>([1, 2, 3]);
    expect(
      () => cell.fold<int>(0, (s, e) {
        if (e == 1) cell.add(9);
        return s + e;
      }),
      throwsA(isA<ConcurrentModificationError>()),
    );
    expect(
      () => cell.any((e) {
        cell.add(9);
        return false;
      }),
      throwsA(isA<ConcurrentModificationError>()),
    );
  });

  test('a Derived over a walk follows every change', () {
    final cell = ListCell<int>([1, 2, 3]);
    final total = Derived(() => cell.fold<int>(0, (s, e) => s + e));
    final all = Derived(() => cell.every((e) => e > 0));
    final firstBig = Derived(
      () => cell.firstWhere((e) => e > 2, orElse: () => -1),
    );
    var calls = 0;
    total.addListener(() => calls++);
    expect(total.state, 6);
    expect(all.state, isTrue);
    expect(firstBig.state, 3);
    cell.add(4);
    expect(total.state, 10);
    expect(calls, 1);
    cell[0] = -1;
    expect(total.state, 8);
    expect(all.state, isFalse);
    cell.removeWhere((e) => e > 2);
    expect(firstBig.state, -1);
    expect(total.state, 1);
  });

  test('an unlistened Derived sees changes to its sources', () {
    final a = Cell(1);
    final unread = Cell(0);
    final d = Derived(() => a.state * 10);
    // Read without a listener: the Derived verifies against the shared
    // clock on the next read.
    expect(d.peek, 10);
    unread.set(5); // a store no tracker ever read
    expect(d.peek, 10);
    a.set(2); // read by the Derived: must make it stale
    expect(d.peek, 20);
    a.set(2); // same value: nothing changes (FR-02)
    expect(d.peek, 20);
    a.value = 3;
    expect(d.peek, 30);
    // A store first read by a tracker after it changed.
    final late = Cell(7);
    final both = Derived(() => a.state + late.state);
    late.set(8);
    expect(both.peek, 11);
    late.set(9);
    expect(both.peek, 12);
  });

  test('a chain of unlistened Deriveds stays current', () {
    final base = Cell(1);
    final doubled = Derived(() => base.state * 2);
    final plusOne = Derived(() => doubled.state + 1);
    expect(plusOne.peek, 3);
    base.set(5);
    expect(plusOne.peek, 11);
    batch(() {
      base.set(6);
      base.set(7);
    });
    expect(plusOne.peek, 15);
  });
}
