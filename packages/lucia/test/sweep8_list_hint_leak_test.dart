// A ListCell's position hint (removeAt, insert, ...) must not leak into a
// change made to another ListCell from inside its listener or observer.
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class _OnTransition extends LuciaObserver {
  _OnTransition(this.run);
  final void Function(Transition<Object?> t) run;
  @override
  void onTransition(Transition<Object?> transition) => run(transition);
}

void main() {
  tearDown(() => Lucia.observer = null);

  test('removeLast inside another cell removeAt listener reports its index',
      () {
    final a = ListCell<String>(['x', 'x']);
    final b = ListCell<String>(['p', 'p']);
    final got = <ListChange<String>>[];
    b.onChange(got.add);
    a.onChange((_) => b.removeLast());
    a.removeAt(0);
    expect(got.single.index, 1);
    expect(got.single.removed, ['p']);
  });

  test('add inside another cell insert listener is an insert at old length',
      () {
    final a = ListCell<String>(['x']);
    final b = ListCell<String>(['p', 'p']);
    final got = <ListChange<String>>[];
    b.onChange(got.add);
    a.onChange((_) => b.add('p'));
    a.insert(0, 'x');
    expect(got.single.index, 2);
    expect(got.single.added, ['p']);
  });

  test('the outer cell keeps its hint when its observer changes another cell',
      () {
    final a = ListCell<String>(['x', 'x']);
    final b = ListCell<String>(['p', 'p']);
    final gotA = <ListChange<String>>[];
    final gotB = <ListChange<String>>[];
    a.onChange(gotA.add);
    b.onChange(gotB.add);
    Lucia.observer = _OnTransition((t) {
      if (identical(t.store, a)) b.removeLast();
    });
    a.removeAt(0);
    expect(gotB.single.index, 1);
    expect(gotA.single.index, 0);
  });

  test('a second listener of the same cell still gets the hint', () {
    final a = ListCell<String>(['x', 'x']);
    final b = ListCell<String>(['p', 'p']);
    final got = <ListChange<String>>[];
    a.onChange((_) => b.removeLast());
    a.onChange(got.add);
    a.removeAt(0);
    expect(got.single.index, 0);
  });

  test('the outer cell keeps its hint when its observer hints another cell',
      () {
    final a = ListCell<String>(['x', 'x']);
    final b = ListCell<String>(['p', 'p']);
    final gotA = <ListChange<String>>[];
    final gotB = <ListChange<String>>[];
    a.onChange(gotA.add);
    b.onChange(gotB.add);
    Lucia.observer = _OnTransition((t) {
      if (identical(t.store, a)) b.removeAt(0);
    });
    a.removeAt(0);
    expect(gotB.single.index, 0);
    expect(gotA.single.index, 0);
    // Nothing is left over for a later change made without a position.
    Lucia.observer = null;
    a.add('x');
    expect(gotA.last.index, 1);
    expect(gotA.last.added, ['x']);
  });

  test('no hint is left when the observer disposes the last change listener',
      () {
    final a = ListCell<String>(['x', 'x', 'x']);
    late Disposable first;
    first = a.onChange((_) {});
    Lucia.observer = _OnTransition((t) {
      if (identical(t.store, a)) first.dispose();
    });
    // The observer runs before the emit and drops the only listener: the
    // emit is skipped, and the hint of this removeAt(0) must not stay.
    a.removeAt(0);
    Lucia.observer = null;
    final got = <ListChange<String>>[];
    a.onChange(got.add);
    a.removeLast(); // no position of its own: [x, x] -> [x] is at 1
    expect(got.single.index, 1);
    expect(got.single.removed, ['x']);
  });
}
