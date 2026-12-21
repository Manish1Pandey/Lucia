// Cell behaviour that the dart2wasm cell (one class with an unboxed int
// slot) must keep exactly. Runs on the VM and with `--platform chrome
// --wasm`; the same expectations hold on both.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('int cell: set, same value, read after set', () {
    final c = Cell(1);
    var calls = 0;
    c.addListener(() => calls++);
    c.set(2);
    c.set(2); // FR-02
    expect(calls, 1);
    expect(c.state, 2);
    c.set(3);
    c.value = 3;
    expect(calls, 2);
    expect(c.peek, 3);
    expect(c, isA<Cell<int>>());
    // Off dart2wasm the cell is a plain Cell<int>; on dart2wasm runtimeType
    // names the private wasm class (see the 0.8.0 CHANGELOG).
    if (!const bool.fromEnvironment('dart.tool.dart2wasm')) {
      expect(c.runtimeType, Cell<int>);
    }
    expect('$c', '3');
  });

  test('a wrong value through a wider static type still throws', () {
    final Cell<num> c = Cell<int>(0);
    expect(() => c.set(1.5), throwsA(isA<TypeError>()));
    expect(c.state, 0);
  });

  test('num cell keeps num equality across int and double', () {
    final c = Cell<num>(2.0);
    var calls = 0;
    c.addListener(() => calls++);
    c.set(2); // 2 == 2.0
    expect(calls, 0);
    c.set(3);
    expect(calls, 1);
    expect(c.state, 3);
    c.set(3.5);
    expect(calls, 2);
    expect(c.state, 3.5);
  });

  test('Object? cell mixes ints, strings and null', () {
    final c = Cell<Object?>(null);
    final seen = <Object?>[];
    c.addListener(() => seen.add(c.peek));
    c.set(1);
    c.set(1);
    c.set('a');
    c.set(null);
    c.set(2);
    expect(seen, [1, 'a', null, 2]);
  });

  test('int cell with a custom equals uses it', () {
    final c = Cell(10, equals: (a, b) => a ~/ 10 == b ~/ 10);
    var calls = 0;
    c.addListener(() => calls++);
    c.set(15);
    expect(calls, 0);
    expect(c.state, 10);
    c.set(21);
    expect(calls, 1);
    expect(c.state, 21);
  });

  test('update, batch and Derived see the unboxed value', () {
    final c = Cell(1);
    final d = Derived(() => c.state * 10);
    expect(d.state, 10);
    c.set(2);
    expect(d.state, 20);
    c.update((v) => v + 1);
    expect(c.state, 3);
    expect(d.state, 30);
    var calls = 0;
    c.addListener(() => calls++);
    batch(() {
      c.set(4);
      c.set(5);
    });
    expect(calls, 1);
    expect(d.state, 50);
  });

  test('a throwing listener is isolated and the value still changes', () {
    final c = Cell(0);
    final errors = <Object>[];
    runZonedGuarded(() {
      c.addListener(() => throw StateError('boom'));
      c.set(1);
    }, (e, _) => errors.add(e));
    expect(errors, hasLength(1));
    expect(c.state, 1);
  });

}
