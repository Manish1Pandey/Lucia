// Action zones are kept and reused by name (base cost of a store change):
// a reused zone must behave exactly like a newly forked one.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class Cart extends Store<List<String>> {
  Cart() : super(const []);

  void add(String item) => action('add', () => set([...state, item]));
  void clear() => action('clear', () => set(const []));
  void named(String name, String item) =>
      action(name, () => set([...state, item]));
  void withData(String item) =>
      action('withData', () => set([...state, item]), data: item);
  Future<void> addLater(String item) => action('addLater', () async {
    await flush();
    set([...state, item]);
  });
  // A sync body that starts async work without awaiting it.
  void startLoad(String item) => action('startLoad', () {
    unawaited(flush().then((_) => set([...state, item])));
  });
  void outer() => action('outer', () {
    set([...state, 'o1']);
    action('inner', () => set([...state, 'i']));
    set([...state, 'o2']);
  });
  Future<void> inTask(String item) => restartable(inTask, () async {
    await flush();
    action('inTask', () => set([...state, item]));
  });
  void fail() => action('fail', () => throw StateError('boom'));
}

final _parentKey = Object();

void main() {
  late RecordingObserver observer;

  setUp(() {
    observer = RecordingObserver();
    Lucia.observer = observer;
    Lucia.captureMethodNames = true;
  });

  tearDown(() {
    Lucia.observer = null;
    Lucia.actionRule = ActionRule.optional;
  });

  test('alternating names keep their own name every time', () {
    final cart = Cart();
    for (var i = 0; i < 50; i++) {
      cart
        ..add('x')
        ..clear();
    }
    expect(observer.methods, [
      for (var i = 0; i < 50; i++) ...['add', 'clear'],
    ]);
  });

  test('an observer set after zones were kept still sees the names', () {
    Lucia.observer = null;
    final cart = Cart()
      ..add('a')
      ..clear();
    Lucia.observer = observer;
    cart
      ..add('b')
      ..clear();
    expect(observer.methods, ['add', 'clear']);
  });

  test('changes after await and in unawaited work keep the name', () async {
    final cart = Cart();
    await cart.addLater('a');
    cart.startLoad('b');
    cart.startLoad('c');
    await flush();
    await flush();
    expect(cart.state, ['a', 'b', 'c']);
    expect(observer.methods, ['addLater', 'startLoad', 'startLoad']);
  });

  test('data is never taken from an earlier call', () {
    Cart()
      ..withData('a')
      ..add('b')
      ..withData('c');
    expect(observer.methods, ['withData', 'add', 'withData']);
    expect([for (final t in observer.transitions) t.data], ['a', null, 'c']);
  });

  test('nested actions: inner name inside, outer name after', () {
    Cart()
      ..outer()
      ..outer();
    expect(observer.methods, [
      ...['outer', 'inner', 'outer'],
      ...['outer', 'inner', 'outer'],
    ]);
  });

  test('an action inside a task run is named', () async {
    final cart = Cart();
    await cart.inTask('a');
    await cart.inTask('b');
    expect(observer.methods, ['inTask', 'inTask']);
  });

  test('names built at run time, more than are kept, stay right', () {
    final cart = Cart();
    final names = [for (var i = 0; i < 200; i++) 'n$i'];
    for (final name in names) {
      cart.named(name, name);
    }
    // Equal strings that are other objects than the first ones.
    for (var i = 0; i < 200; i++) {
      cart.named('n${i + 0}', 'again');
    }
    expect(observer.methods, [...names, ...names]);
  });

  test('the body sees its own parent zone, also after a switch', () {
    final seen = <Object?>[];
    void body() => seen.add(Zone.current[_parentKey]);
    for (var i = 0; i < 3; i++) {
      Lucia.action('read', body);
      runZoned(() => Lucia.action('read', body), zoneValues: {_parentKey: i});
    }
    expect(seen, [null, 0, null, 1, null, 2]);
  });

  test('a strict action rule accepts changes in reused zones', () async {
    Lucia.actionRule = ActionRule.required;
    final cart = Cart();
    for (var i = 0; i < 3; i++) {
      cart
        ..add('x')
        ..clear();
    }
    cart.startLoad('y');
    await flush();
    await flush();
    expect(cart.state, ['y']);
  });

  test('an error is reported once under the action name', () {
    final cart = Cart();
    for (var i = 0; i < 2; i++) {
      expect(cart.fail, throwsStateError);
    }
    expect([for (final e in observer.errors) e.$1], ['fail', 'fail']);
  });
}
