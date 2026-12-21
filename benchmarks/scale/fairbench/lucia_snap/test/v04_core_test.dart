// v0.4: FR-38 (.cell / value), FR-40 (observer lifecycle), FR-41 (when +
// empty), FR-42 (once). onReady is tested with Scope in flutter_lucia.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;
import 'package:flutter_test/flutter_test.dart';

class Counter extends Store<int> {
  Counter() : super(0);
  void increment() => set(state + 1);
}

class Gate extends Store<int> {
  Gate(this.source, this.log) : super(0) {
    once(() => source.state >= 2, () {
      log.add('fired at ${source.state}');
      other.state; // read in the action: must not be watched
    });
  }
  final Cell<int> source;
  final List<String> log;
  final other = 0.cell;
}

class Recorder extends LuciaObserver {
  Recorder(this.name, this.calls);
  final String name;
  final List<String> calls;
  @override
  void onCreate(Readable<Object?> store) =>
      calls.add('$name create ${store.runtimeType}');
  @override
  void onTransition(Transition<Object?> t) =>
      calls.add('$name change ${t.next}');
  @override
  void onDispose(Readable<Object?> store) =>
      calls.add('$name dispose ${store.runtimeType}');
  @override
  void onError(
    Readable<Object?> store,
    String method,
    Object error,
    StackTrace stackTrace,
  ) => calls.add('$name error $error');
}

class Thrower extends LuciaObserver {
  @override
  void onCreate(Readable<Object?> store) => throw StateError('observer bug');
}

void main() {
  tearDown(() => Lucia.observer = null);

  group('FR-38 .cell and value', () {
    test('.cell makes a cell of any type', () {
      final count = 0.cell;
      final name = ''.cell;
      final items = <String>[].cell;
      expect(count, isA<Cell<int>>());
      expect(name, isA<Cell<String>>());
      expect(items, isA<Cell<List<String>>>());
      expect(count.value, 0);
    });

    test('value++ changes once and notifies once', () {
      final count = 0.cell;
      var notified = 0;
      count.addListener(() => notified++);
      count.value++;
      expect(count.value, 1);
      expect(notified, 1);
      count.value = 1; // equal: no change
      expect(notified, 1);
    });

    test('toString shows the value and subscribes when read in a tracker', () {
      final count = 5.cell;
      expect('$count', '5');
      final seen = <String>[];
      final effect = Effect(() => seen.add('total: $count'));
      count.value = 6;
      expect(seen, ['total: 5', 'total: 6']);
      effect.dispose();
    });
  });

  group('FR-40 observer lifecycle', () {
    test('onCreate and onDispose', () {
      final calls = <String>[];
      Lucia.observer = Recorder('a', calls);
      final store = Counter()..increment();
      store.dispose();
      store.dispose(); // once only
      expect(calls, ['a create Counter', 'a change 1', 'a dispose Counter']);
    });

    test('MultiObserver forwards every call to each, in order', () {
      final calls = <String>[];
      Lucia.observer = MultiObserver([
        Recorder('a', calls),
        Recorder('b', calls),
      ]);
      final store = Counter()..increment();
      store.dispose();
      expect(calls, [
        'a create Counter',
        'b create Counter',
        'a change 1',
        'b change 1',
        'a dispose Counter',
        'b dispose Counter',
      ]);
    });

    test('a failing observer does not stop the others or the store', () {
      final calls = <String>[];
      final errors = <Object>[];
      runZonedGuardedSync(() {
        Lucia.observer = MultiObserver([Thrower(), Recorder('b', calls)]);
        Counter().increment();
      }, errors.add);
      expect(calls, ['b create Counter', 'b change 1']);
      expect(errors.single, isA<StateError>());
    });

    test('no observer: nothing is called', () {
      expect(() => Counter().dispose(), returnsNormally);
    });
  });

  group('FR-41 when with empty', () {
    String show<T>(Async<T> a, {bool withEmpty = true}) => a.when(
      loading: () => 'loading',
      error: (e) => 'error $e',
      data: (d) => 'data $d',
      empty: withEmpty ? () => 'empty' : null,
    );

    test('every branch', () {
      expect(show<int>(const AsyncLoading()), 'loading');
      expect(
        show<int>(const AsyncError('boom', StackTrace.empty)),
        'error boom',
      );
      expect(show(const AsyncData(3)), 'data 3');
      expect(show(const AsyncData(<int>[])), 'empty');
      expect(show(const AsyncData(<String, int>{})), 'empty');
      expect(show(const AsyncData('')), 'empty');
      expect(show(const AsyncData<int?>(null)), 'empty');
      expect(show(const AsyncData([1])), 'data [1]');
      expect(show(const AsyncData(0)), 'data 0'); // zero is data, not empty
    });

    test('without empty, data gets empty values', () {
      expect(show(const AsyncData(<int>[]), withEmpty: false), 'data []');
    });
  });

  group('FR-42 once', () {
    test('fires the first time the condition is true, then never again', () {
      final source = 0.cell;
      final log = <String>[];
      final gate = Gate(source, log);
      source.value = 1;
      expect(log, isEmpty);
      source.value = 2;
      source.value = 3;
      source.value = 1;
      source.value = 5;
      expect(log, ['fired at 2']);
      gate.other.value = 9; // read in the action, not watched
      expect(log, ['fired at 2']);
      gate.dispose();
    });

    test('fires at once when already true, and stops', () {
      final source = 2.cell;
      final log = <String>[];
      final gate = Gate(source, log);
      expect(log, ['fired at 2']);
      source.value = 3;
      expect(log, ['fired at 2']);
      gate.dispose();
    });

    test('stops following its sources once fired', () {
      final source = 0.cell;
      final gate = Gate(source, []);
      expect(debugListenerCount(source), 1);
      source.value = 2;
      expect(debugListenerCount(source), 0);
      expect(debugListenerCount(gate.other), 0);
      final already = Gate(2.cell, []);
      expect(debugListenerCount(already.source), 0);
      gate.dispose();
      already.dispose();
    });

    test('an effect that disposes itself in its run follows nothing', () {
      final source = 0.cell;
      late Effect effect;
      effect = Effect(() {
        if (source.state == 1) effect.dispose();
      });
      source.value = 1;
      expect(debugListenerCount(source), 0);
    });

    test('disposed store: never fires', () {
      final source = 0.cell;
      final log = <String>[];
      Gate(source, log).dispose();
      source.value = 5;
      expect(log, isEmpty);
    });
  });
}

void runZonedGuardedSync(
  void Function() body,
  void Function(Object error) onError,
) {
  runZonedGuarded(body, (e, _) => onError(e));
}
