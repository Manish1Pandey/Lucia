// Regression tests for the sweep-3 reactive error fixes: a const exception
// thrown again is reported again, a failing Derived is reported (and
// computed) once along a chain of Derived values above it, and an Effect
// that catches a failing Source read and writes in its catch block runs
// once.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

class _Offline implements Exception {
  const _Offline();
}

class _CountingObserver extends LuciaObserver {
  int errors = 0;
  @override
  void onError(
    Readable<Object?> store,
    String method,
    Object error,
    StackTrace stackTrace,
  ) => errors++;
}

class _Prices extends Store<int> {
  _Prices() : super(0);
  void refresh() => update((s) => throw const _Offline());
  Future<void> load() => runTask('load', () async => throw const _Offline());
}

void main() {
  tearDown(() => Lucia.observer = null);

  group('a const exception thrown again', () {
    test('is reported by update each time', () {
      final observer = _CountingObserver();
      Lucia.observer = observer;
      final prices = _Prices();
      for (var i = 0; i < 3; i++) {
        expect(prices.refresh, throwsA(isA<_Offline>()));
      }
      expect(observer.errors, 3);
    });

    test('is reported by runTask each time, after update reported it', () async {
      final observer = _CountingObserver();
      Lucia.observer = observer;
      final prices = _Prices();
      expect(prices.refresh, throwsA(isA<_Offline>()));
      observer.errors = 0;
      for (var i = 0; i < 3; i++) {
        await expectLater(prices.load(), throwsA(isA<_Offline>()));
      }
      expect(observer.errors, 3);
    });

    test('one throw passing through update and runTask is reported once',
        () async {
      final observer = _CountingObserver();
      Lucia.observer = observer;
      final prices = _Prices();
      await expectLater(
        // ignore: invalid_use_of_protected_member
        prices.runTask('both', () async => prices.refresh()),
        throwsA(isA<_Offline>()),
      );
      expect(observer.errors, 1);
    });
  });

  group('a failing Derived under a chain of Derived values', () {
    test('is reported once and computed once', () {
      final reported = <Object>[];
      var computes = 0;
      runZonedGuarded(() {
        final src = Cell(0);
        final d1 = Derived(() {
          computes++;
          if (src.state == 1) throw StateError('bad');
          return src.state;
        });
        final d2 = Derived(() => d1.state + 1);
        final d3 = Derived(() => d2.state + 1);
        d3.addListener(() {});
        computes = 0;
        src.set(1);
        expect(computes, 1);
        src.set(2);
        expect(d3.peek, 4);
      }, (error, _) => reported.add(error));
      expect(reported, hasLength(1));
      expect(reported.single, isA<StateError>());
    });

    test('an Effect on top that does not catch adds no second report', () {
      final reported = <Object>[];
      var computes = 0;
      runZonedGuarded(() {
        final src = Cell(0);
        final d1 = Derived(() {
          computes++;
          if (src.state == 1) throw StateError('bad');
          return src.state;
        });
        final d2 = Derived(() => d1.state + 1);
        var seen = 0;
        final effect = Effect(() => seen = d2.state);
        computes = 0;
        src.set(1);
        expect(computes, 1);
        src.set(2);
        expect(seen, 3);
        effect.dispose();
      }, (error, _) => reported.add(error));
      expect(reported, hasLength(1));
    });

    test('a Derived above that catches the error still updates', () {
      final reported = <Object>[];
      runZonedGuarded(() {
        final src = Cell(0);
        final d1 = Derived(() {
          if (src.state == 1) throw StateError('bad');
          return src.state;
        });
        final safe = Derived(() {
          try {
            return d1.state;
          } catch (_) {
            return -1;
          }
        });
        final top = Derived(() => safe.state * 10);
        final heard = <int>[];
        top.addListener(() => heard.add(top.peek));
        src.set(1);
        expect(top.peek, -10);
        src.set(2);
        expect(top.peek, 20);
        expect(heard, [-10, 20]);
      }, (error, _) => reported.add(error));
      expect(reported, hasLength(1));
    });
  });

  test('an Effect that catches a failing Source read and writes runs once',
      () {
    final warnings = <String>[];
    var runs = 0;
    runZoned(() {
      final sensor = Source<int>(
        read: () => throw StateError('sensor down'),
        subscribe: (changed) => () {},
      );
      final lastError = Cell<Object?>(null);
      final effect = Effect(() {
        runs++;
        try {
          sensor.state;
        } catch (e) {
          lastError.set(e);
        }
      });
      effect.dispose();
    }, zoneSpecification: ZoneSpecification(
      print: (self, parent, zone, line) => warnings.add(line),
    ));
    expect(runs, 1);
    expect([for (final w in warnings) if (w.contains('runs in a row')) w],
        isEmpty);
  });
}
