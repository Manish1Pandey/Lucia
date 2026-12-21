// ItemsCell: a list held in a store, not itself a List. Same change rules as
// ListCell (one change per mutating call, no-ops notify nothing), with
// `state` a read-only copy made once per change. Runs on the VM, Chrome and
// --wasm.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class Todos extends Store<int> {
  Todos() : super(0);
  final items = ItemsCell<String>();

  void addItem(String s) => items.add(s);
}

void main() {
  late RecordingObserver observer;
  var notified = 0;
  void count() => notified++;

  setUp(() {
    observer = RecordingObserver();
    Lucia.observer = observer;
    Lucia.captureMethodNames = true;
    notified = 0;
  });

  tearDown(() {
    Lucia.observer = null;
    Lucia.log = null;
    Lucia.actionRule = ActionRule.optional;
  });

  test('is a store, not a List; reads see the items', () {
    final items = ItemsCell<int>([1, 2, 3]);
    expect(items, isNot(isA<List<int>>()));
    expect(items, isA<Store<List<int>>>());
    expect(items.length, 3);
    expect(items.isEmpty, isFalse);
    expect(items.isNotEmpty, isTrue);
    expect(items[1], 2);
    expect(items.first, 1);
    expect(items.last, 3);
    expect(items.contains(2), isTrue);
    expect(items.contains('x'), isFalse);
    expect(items.indexOf(3), 2);
    expect(items.indexOf(1, 1), -1);
    expect(items.toList(), [1, 2, 3]);
    final seen = <int>[];
    items.forEach(seen.add);
    expect(seen, [1, 2, 3]);
    expect('$items', '[1, 2, 3]');
    expect(items.state, [1, 2, 3]);
    expect(items.peek, [1, 2, 3]);
  });

  test('empty reads throw like List', () {
    final items = ItemsCell<int>();
    expect(items.isEmpty, isTrue);
    expect(() => items.first, throwsStateError);
    expect(() => items.last, throwsStateError);
    expect(() => items[0], throwsRangeError);
    expect(items.removeLast, throwsStateError);
    expect(() => items.removeAt(0), throwsRangeError);
    expect(() => items.insert(1, 0), throwsRangeError);
    expect(() => items[0] = 1, throwsRangeError);
  });

  test('copies its initial contents; toList is a copy', () {
    final source = [1, 2];
    final items = ItemsCell<int>(source);
    source.add(3);
    expect(items.state, [1, 2]);
    final copy = items.toList()..add(9);
    expect(copy, [1, 2, 9]);
    expect(items.state, [1, 2]);
  });

  test('state is read-only, the same list until a change, then a new one', () {
    final items = ItemsCell<int>([1]);
    final first = items.state;
    expect(() => first.add(2), throwsUnsupportedError);
    expect(() => (first as dynamic)[0] = 5, throwsUnsupportedError);
    expect(identical(items.state, first), isTrue);
    expect(identical(items.peek, first), isTrue);
    items.add(2);
    final second = items.state;
    expect(identical(second, first), isFalse);
    expect(first, [1], reason: 'an old state does not change');
    expect(second, [1, 2]);
    items[0] = 1; // same value: no change, same list
    expect(identical(items.state, second), isTrue);
  });

  test('every mutating call is one change; no-ops notify nothing (FR-02)', () {
    final items = ItemsCell<int>([3, 1])..addListener(count);
    items.add(2);
    expect(notified, 1);
    items.addAll([5, 4]);
    expect(notified, 2);
    items.addAll(const []);
    expect(notified, 2);
    items.insert(0, 9);
    expect(items.state, [9, 3, 1, 2, 5, 4]);
    expect(notified, 3);
    expect(items.remove(77), isFalse);
    expect(notified, 3);
    expect(items.remove(9), isTrue);
    expect(notified, 4);
    expect(items.removeAt(0), 3);
    expect(notified, 5);
    expect(items.removeLast(), 4);
    expect(notified, 6);
    items.removeWhere((e) => e > 100);
    expect(notified, 6);
    items.removeWhere((e) => e > 2);
    expect(items.state, [1, 2]);
    expect(notified, 7);
    items[1] = 2;
    expect(notified, 7);
    items[1] = 20;
    expect(notified, 8);
    items.set([1, 20]);
    expect(notified, 8);
    items.set(items.state);
    expect(notified, 8);
    items.set([4]);
    expect(items.state, [4]);
    expect(notified, 9);
    items.update((s) => [...s, 5]);
    expect(items.state, [4, 5]);
    expect(notified, 10);
    items.update((s) => s);
    expect(notified, 10);
    items.clear();
    expect(items.isEmpty, isTrue);
    expect(notified, 11);
    items.clear();
    expect(notified, 11);
  });

  test('update gets the read-only list; a throw changes nothing', () {
    final items = ItemsCell<int>([1])..addListener(count);
    expect(
      () => items.update((s) {
        s.add(2);
        return s;
      }),
      throwsUnsupportedError,
    );
    expect(items.state, [1]);
    expect(notified, 0);
    expect(observer.errors, hasLength(1));
  });

  test('addAll of its own state and of a non-List iterable', () {
    final items = ItemsCell<int>([1, 2]);
    items.addAll(items.state);
    expect(items.state, [1, 2, 1, 2]);
    items.addAll({7, 8});
    expect(items.state, [1, 2, 1, 2, 7, 8]);
    items.addAll(Iterable.generate(2, (i) => i));
    expect(items.state, [1, 2, 1, 2, 7, 8, 0, 1]);
  });

  test('removeWhere calls test once per item; a throw changes nothing', () {
    final items = ItemsCell<int>([1, 2, 3])..addListener(count);
    var calls = 0;
    expect(
      () => items.removeWhere((e) {
        calls++;
        if (e == 3) throw StateError('no');
        return true;
      }),
      throwsStateError,
    );
    expect(calls, 3);
    expect(items.state, [1, 2, 3]);
    expect(notified, 0);
  });

  test('Derived and batch see the changes', () {
    final items = ItemsCell<int>([1]);
    final length = Derived(() => items.length);
    final first = Derived(() => items[0]);
    final sum = Derived(() => items.state.fold<int>(0, (a, b) => a + b));
    expect(length.state, 1);
    expect(first.state, 1);
    expect(sum.state, 1);
    items.add(2);
    expect(length.state, 2);
    expect(sum.state, 3);
    items[0] = 10;
    expect(first.state, 10);
    expect(sum.state, 12);
    items.addListener(count);
    batch(() {
      items.add(3);
      items.add(4);
      items[0] = 0;
    });
    expect(notified, 1);
    expect(length.state, 4);
    expect(sum.state, 9);
  });

  test('a listener removed and added again keeps working', () {
    final items = ItemsCell<int>();
    var calls = 0;
    void listener() => calls++;
    items.addListener(listener);
    items.add(1);
    items.removeListener(listener);
    items.add(2);
    items.addListener(listener);
    items.add(3);
    expect(calls, 2);
  });

  test('each change is one transition with the contents before and after', () {
    final todos = Todos();
    todos.addItem('a');
    todos.items.addAll(['b', 'c']);
    todos.items.removeAt(0);
    final mine = observer.transitions
        .where((t) => identical(t.store, todos.items))
        .toList();
    expect(mine, hasLength(3));
    expect(mine[0].previous, isEmpty);
    expect(mine[0].next, ['a']);
    expect(mine[0].method, 'addItem');
    expect(mine[1].previous, ['a']);
    expect(mine[1].next, ['a', 'b', 'c']);
    expect(mine[2].previous, ['a', 'b', 'c']);
    expect(mine[2].next, ['b', 'c']);
    expect(() => (mine[2].next as List<String>).add('x'), throwsUnsupportedError);
  });

  test('time travel shows past contents and blocks changes', () {
    final log = Lucia.log = TransitionLog();
    final items = ItemsCell<String>()
      ..add('a')
      ..add('b')
      ..add('c');
    log.jumpTo(0);
    expect(items.state, ['a']);
    items.add('ignored');
    items[0] = 'ignored';
    expect(items.state, ['a']);
    log.resume();
    expect(items.state, ['a', 'b', 'c']);
  });

  test('interceptors can block or rewrite set', () {
    final items = ItemsCell<int>([1])..addListener(count);
    final stop = Lucia.addInterceptor(
      (store, previous, next) => identical(store, items) &&
              next is List<int> &&
              next.contains(0)
          ? previous
          : next is List<int> && next.length > 2
          ? next.sublist(0, 2)
          : next,
    );
    items.set([0, 1]);
    expect(items.state, [1]);
    expect(notified, 0);
    items.set([5, 6, 7]);
    expect(items.state, [5, 6]);
    expect(notified, 1);
    stop.dispose();
    items.set([0]);
    expect(items.state, [0]);
  });

  test('after dispose, changes do nothing and notify nothing', () {
    final items = ItemsCell<int>([1])..addListener(count);
    items.dispose();
    items.add(2);
    items[0] = 5;
    items.addAll([3]);
    items.insert(0, 4);
    items.set([9]);
    items.clear();
    expect(items.remove(1), isFalse);
    expect(items.peek, [1]);
    expect(notified, 0);
  });

  test('a throwing listener is isolated and the items still change', () {
    final items = ItemsCell<int>();
    final errors = <Object>[];
    var other = 0;
    runZonedGuarded(() {
      items.addListener(() => throw StateError('boom'));
      items.addListener(() => other++);
      items.add(1);
    }, (e, _) => errors.add(e));
    expect(errors, hasLength(1));
    expect(other, 1);
    expect(items.state, [1]);
  });

  test('in release-like mode (nothing reporting) add makes no copies', () {
    Lucia.observer = null;
    final items = ItemsCell<int>()..addListener(count);
    for (var i = 0; i < 1000; i++) {
      items.add(i);
    }
    expect(notified, 1000);
    expect(items.length, 1000);
    expect(items[999], 999);
  });
}
