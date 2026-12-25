// Regression tests (sweep 3, 2026-12-25): a throwing owned resource or
// family member no longer leaves a store or family half disposed, and
// `Mutation.run` reports an error an action already reported only once.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class _Bad implements Disposable {
  _Bad(this.message);
  final String message;
  int calls = 0;
  @override
  void dispose() {
    calls++;
    throw StateError(message);
  }
}

class _Good implements Disposable {
  bool disposed = false;
  @override
  void dispose() => disposed = true;
}

class _Owner extends Store<int> {
  _Owner(this.src, List<Disposable> resources) : super(0) {
    effect(() {
      runs++;
      src.state;
    });
    resources.forEach(own);
  }
  final Cell<int> src;
  int runs = 0;
  void bump() => set(state + 1);
}

class _Member implements Disposable {
  _Member(this.key, {this.bad = false});
  final int key;
  final bool bad;
  bool disposed = false;
  @override
  void dispose() {
    disposed = true;
    if (bad) throw StateError('m$key');
  }
}

class _Obs extends LuciaObserver {
  final errors = <String>[];
  @override
  void onError(
    Readable<Object?>? store,
    String method,
    Object error,
    StackTrace stackTrace,
  ) => errors.add('$method: $error');
}

class _Cart extends Store<int> {
  _Cart() : super(0);
  Future<void> checkout() =>
      action('checkout', () async => throw StateError('declined'));
}

void main() {
  group('Store.dispose with a throwing owned resource', () {
    test('disposes everything, marks disposed, rethrows once', () {
      final src = Cell(0);
      final before = _Good();
      final after = _Good();
      final bad = _Bad('bad dispose');
      final store = _Owner(src, [before, bad, after]);
      expect(store.runs, 1);
      expect(store.dispose, throwsA(isA<StateError>()));
      expect(before.disposed, isTrue);
      expect(after.disposed, isTrue);
      expect(store.isDisposed, isTrue);
      src.value = 1;
      expect(store.runs, 1, reason: 'the effect stopped');
      store.bump();
      expect(store.peek, 0, reason: 'changes after dispose are ignored');
      store.dispose(); // safe the second time: no throw, no re-dispose
      expect(bad.calls, 1);
    });

    test('a second throwing resource goes to the zone', () {
      final zoneErrors = <Object>[];
      Object? thrown;
      runZonedGuarded(() {
        final store = _Owner(Cell(0), [_Bad('one'), _Bad('two')]);
        try {
          store.dispose();
        } catch (e) {
          thrown = e;
        }
        expect(store.isDisposed, isTrue);
      }, (e, _) => zoneErrors.add(e));
      // Owned resources are disposed in reverse: 'two' first.
      expect('$thrown', contains('two'));
      expect(zoneErrors.map((e) => '$e'), [contains('one')]);
    });
  });

  test('Family.dispose disposes every member when one throws', () {
    final family = Family<int, _Member>((k) => _Member(k, bad: k == 2));
    final members = [family[1], family[2], family[3]];
    expect(family.dispose, throwsA(isA<StateError>()));
    expect(members.map((m) => m.disposed), [true, true, true]);
    expect(family.keys, isEmpty);
    expect(() => family[1], throwsStateError);
  });

  test('Mutation.run reports an error its action reported only once', () async {
    final obs = _Obs();
    final previous = Lucia.observer;
    Lucia.observer = obs;
    addTearDown(() => Lucia.observer = previous);
    final cart = _Cart();
    final pay = Mutation<void>();
    await pay.run(cart.checkout);
    expect(obs.errors, ['checkout: Bad state: declined']);
    expect(pay.error, isA<StateError>());
  });

  test('Mutation.run still reports an error nobody reported', () async {
    final obs = _Obs();
    final previous = Lucia.observer;
    Lucia.observer = obs;
    addTearDown(() => Lucia.observer = previous);
    final pay = Mutation<void>();
    await pay.run(() async => throw StateError('raw'));
    expect(obs.errors, hasLength(1));
    expect(obs.errors.single, endsWith('Bad state: raw'));
  });
}
