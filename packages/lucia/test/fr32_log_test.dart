import 'dart:convert';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class Name extends Store<String> {
  Name() : super('ana');
  void rename(String value) => set(value);
}

class Point {
  const Point(this.x);
  final int x;
  @override
  String toString() => 'Point($x)';
}

void main() {
  late TransitionLog log;
  setUp(() => Lucia.log = log = TransitionLog());
  tearDown(() => Lucia.log = null);

  test('FR-32 records transitions with store and method names', () {
    final counter = CounterStore()..increment();
    Name().rename('bo');
    expect(log.length, 2);
    expect(log.entries[0].method, 'increment');
    expect(log.entries[1].store, isA<Name>());
    expect(log.entries[1].next, 'bo');
    expect(counter.state, 1);
  });

  test('FR-32 jumpTo shows every store at that point; resume returns live', () {
    final counter = CounterStore();
    final name = Name();
    counter.increment(); // 0: counter 1
    name.rename('bo'); // 1: name bo
    counter.increment(); // 2: counter 2

    log.jumpTo(1);
    expect(counter.state, 1);
    expect(name.state, 'bo');
    expect(log.isTraveling, isTrue);

    log.jumpTo(0);
    expect(counter.state, 1);
    expect(name.state, 'ana'); // its first change comes later

    counter.increment(); // ignored while traveling
    expect(counter.state, 1);
    expect(log.length, 3);

    log.resume();
    expect(counter.state, 2);
    expect(name.state, 'bo');
    expect(log.isTraveling, isFalse);
    counter.increment();
    expect(counter.state, 3);
  });

  test('FR-32 a store changed twice later shows its state before both', () {
    final counter = CounterStore();
    final name = Name();
    counter.increment(); // 0
    name.rename('bo'); // 1
    name.rename('cy'); // 2
    log.jumpTo(0);
    expect(name.state, 'ana');
    log.jumpTo(1);
    expect(name.state, 'bo');
    log.resume();
    expect(name.state, 'cy');
  });

  test('FR-32 jumping notifies listeners and Derived values follow', () {
    final counter = CounterStore();
    final doubled = Derived(() => counter.state * 2);
    final seen = <int>[];
    doubled.addListener(() => seen.add(doubled.state));
    counter
      ..increment()
      ..increment();
    log.jumpTo(0);
    expect(doubled.state, 2);
    log.resume();
    expect(seen, [2, 4, 2, 4]);
  });

  test('FR-32 toJson exports JSON values, falling back to toString', () {
    CounterStore().increment();
    Cell(const Point(1)).set(const Point(2));
    final json = log.toJson();
    expect(json[0], containsPair('store', 'CounterStore'));
    expect(json[0], containsPair('method', 'increment'));
    expect(json[0], containsPair('previous', 0));
    expect(json[0], containsPair('next', 1));
    expect(json[1], containsPair('next', 'Point(2)'));
    expect(json[1]['seq'], 1);
    expect(() => jsonEncode(json), returnsNormally);
  });

  test('FR-32 keeps only the latest limit entries', () {
    Lucia.log = log = TransitionLog(limit: 2);
    final counter = CounterStore();
    for (var i = 0; i < 5; i++) {
      counter.increment();
    }
    expect(log.length, 2);
    expect(log.dropped, 3);
    expect(log.toJson().first['seq'], 3);
    expect(log.entries.map((t) => t.next), [4, 5]);
  });

  test(
    'FR-32 listeners hear records and jumps; clear and limits are checked',
    () {
      var calls = 0;
      log.addListener(() => calls++);
      final counter = CounterStore()..increment();
      log.jumpTo(0);
      expect(() => log.clear(), throwsStateError);
      log.resume();
      expect(calls, 3);
      log.clear();
      expect(log.length, 0);
      expect(() => log.jumpTo(0), throwsRangeError);
      expect(() => TransitionLog(limit: 0), throwsArgumentError);
      expect(counter.state, 1);
    },
  );

  test('FR-32 replacing the log while traveling resumes first', () {
    final counter = CounterStore()
      ..increment()
      ..increment();
    log.jumpTo(0);
    Lucia.log = null;
    expect(counter.state, 2);
    counter.increment();
    expect(counter.state, 3);
  });
}
