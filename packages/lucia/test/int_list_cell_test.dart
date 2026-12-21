// IntListCell: a ListCell<int> whose hot members are compiled for ints.
// It must behave exactly like ListCell<int>. Runs on the VM, Chrome and
// --wasm.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('is a real List<int> and a ListCell<int>', () {
    final ids = IntListCell([1, 2]);
    expect(ids, isA<List<int>>());
    expect(ids, isA<ListCell<int>>());
    expect(ids, [1, 2]);
    expect(ids.length, 2);
    expect(ids[1], 2);
    expect(ids.state, [1, 2]);
    expect('$ids', '[1, 2]');
  });

  test('copies its initial contents', () {
    final source = [1, 2];
    final ids = IntListCell(source);
    source.add(3);
    expect(ids, [1, 2]);
  });

  test('add and []= notify once; the same value does not (FR-02)', () {
    final ids = IntListCell([5]);
    var calls = 0;
    ids.addListener(() => calls++);
    ids.add(6);
    expect(calls, 1);
    ids[0] = 5;
    expect(calls, 1);
    ids[0] = 7;
    expect(calls, 2);
    expect(ids, [7, 6]);
    expect(() => ids[9] = 1, throwsRangeError);
    expect(calls, 2);
  });

  test('the other List members still work and notify', () {
    final ids = IntListCell();
    var calls = 0;
    ids.addListener(() => calls++);
    ids.addAll([3, 1, 2]);
    ids.sort();
    ids.removeLast();
    ids.insert(0, 9);
    expect(ids, [9, 1, 2]);
    expect(calls, 4);
    ids.set([9, 1, 2]);
    expect(calls, 4);
    ids.set([4]);
    expect(ids, [4]);
    expect(calls, 5);
  });

  test('Derived, Watch-style tracking and batch see the changes', () {
    final ids = IntListCell([1]);
    final count = Derived(() => ids.length);
    final first = Derived(() => ids[0]);
    expect(count.state, 1);
    expect(first.state, 1);
    ids.add(2);
    expect(count.state, 2);
    ids[0] = 10;
    expect(first.state, 10);
    var calls = 0;
    ids.addListener(() => calls++);
    batch(() {
      ids.add(3);
      ids.add(4);
    });
    expect(calls, 1);
    expect(count.state, 4);
  });

  test('onChange and undo-free hooks take the slow path', () {
    final ids = IntListCell([1]);
    final changes = <ListChange<int>>[];
    ids.onChange(changes.add);
    ids.add(2);
    ids[0] = 3;
    expect(changes, hasLength(2));
    expect(ids, [3, 2]);
  });

  test('after dispose, add and []= change nothing', () {
    final ids = IntListCell([1]);
    var calls = 0;
    ids.addListener(() => calls++);
    ids.dispose();
    ids.add(2);
    ids[0] = 5;
    expect(ids.peek, [1]);
    expect(calls, 0);
  });

  test('a throwing listener is isolated and the list still changes', () {
    final ids = IntListCell();
    final errors = <Object>[];
    var other = 0;
    runZonedGuarded(() {
      ids.addListener(() => throw StateError('boom'));
      ids.addListener(() => other++);
      ids.add(1);
    }, (e, _) => errors.add(e));
    expect(errors, hasLength(1));
    expect(other, 1);
    expect(ids, [1]);
  });
}
