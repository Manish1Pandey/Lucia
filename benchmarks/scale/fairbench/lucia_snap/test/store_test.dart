// Tests change some stores directly to check the store itself.
// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

void main() {
  late RecordingObserver observer;
  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() => Lucia.observer = null);

  group('FR-01 plain store', () {
    test('set changes state and notifies once', () {
      final store = CounterStore();
      var notified = 0;
      store.addListener(() => notified++);
      store.increment();
      expect(store.state, 1);
      expect(notified, 1);
    });

    test('update applies a function of the current state', () {
      final store = CounterStore(5)..addTwo();
      expect(store.state, 7);
    });

    test('removeListener stops notifications', () {
      final store = CounterStore();
      var notified = 0;
      void listener() => notified++;
      store
        ..addListener(listener)
        ..removeListener(listener)
        ..increment();
      expect(notified, 0);
    });
  });

  group('FR-02 skip equal states', () {
    test('setting the same value notifies nobody, even on the first call', () {
      final store = CounterStore();
      var notified = 0;
      store.addListener(() => notified++);
      store.reset(); // 0 -> 0, first ever call
      expect(notified, 0);
      expect(observer.transitions, isEmpty);
      store.increment();
      store.update((s) => s);
      expect(notified, 1);
    });
  });

  group('FR-03 named transitions', () {
    test('method name is captured from set', () {
      CounterStore().increment();
      final t = observer.transitions.single;
      expect(t.method, 'increment');
      expect((t.previous, t.next), (0, 1));
      expect(t.toString(), 'CounterStore.increment: 0 -> 1');
    });

    test('method name is captured through update', () {
      CounterStore().addTwo();
      expect(observer.methods, ['addTwo']);
    });

    // JS builds (dartdevc, dart2js) run an async body after its first
    // await in an anonymous function with no caller frames, so there the
    // name is `<unknown>` unless the change is in an action or a task.
    test('method name survives an await', () async {
      await CounterStore().incrementLater();
      expect(observer.methods, ['incrementLater']);
    }, testOn: '!js');

    test('method name survives an await inside a task', () async {
      final store = SearchStore();
      final done = store.latestSearch();
      store.pending.single.complete('x');
      await done;
      expect(observer.methods, ['latestSearch']);
    });

    test('AsyncStore.load reports the calling method for every step', () async {
      final store = UserStore();
      final done = store.refresh();
      store.next!.complete('ana');
      await done;
      // AsyncLoading() -> AsyncLoading() is skipped, so only data is recorded.
      expect(observer.methods, ['refresh']);
      final again = store.refresh();
      store.next!.complete('bo');
      await again;
      expect(observer.methods, ['refresh', 'refresh', 'refresh']);
    });

    test('a set from outside any store method is <unknown>', () {
      final store = CounterStore();
      // Calling set directly from a test body is not a store method.
      store.set(9);
      expect(observer.methods, ['<unknown>']);
    });

    test('names are not captured while no observer is set', () {
      Lucia.observer = null;
      final store = CounterStore()..increment();
      expect(store.state, 1);
      expect(observer.transitions, isEmpty);
    });
  });

  group('FR-04 errors captured', () {
    test('error in update is reported with method name and rethrown', () {
      final store = CounterStore(3);
      expect(store.failingUpdate, throwsStateError);
      expect(store.state, 3);
      expect(observer.errors.single.$1, 'failingUpdate');
      expect(observer.transitions, isEmpty);
    });

    test('error in a task is reported with method name and rethrown', () async {
      final store = SearchStore();
      await expectLater(store.failingTask(), throwsStateError);
      expect(observer.errors.single.$1, 'failingTask');
    });

    test('a throwing observer does not break the store', () async {
      Lucia.observer = _ThrowingObserver();
      final store = CounterStore();
      var notified = 0;
      store.addListener(() => notified++);
      final errors = <Object>[];
      await runZonedGuardedAsync(() async => store.increment(), errors.add);
      expect(store.state, 1);
      expect(notified, 1);
      expect(errors, hasLength(1));
    });
  });

  group('listeners', () {
    test('a throwing listener does not stop the others', () async {
      final store = CounterStore();
      var second = 0;
      store
        ..addListener(() => throw StateError('listener'))
        ..addListener(() => second++);
      final errors = <Object>[];
      await runZonedGuardedAsync(() async => store.increment(), errors.add);
      expect(second, 1);
      expect(errors.single, isStateError);
    });
  });

  group('FR-14 global observer', () {
    test('a bare observer ignores everything by default', () {
      Lucia.observer = _BareObserver();
      final store = CounterStore()..increment();
      expect(store.failingUpdate, throwsStateError);
      expect(store.state, 1);
    });

    test('receives transitions from every store', () {
      CounterStore().increment();
      ProfileStore().birthday();
      expect(observer.transitions.map((t) => t.store.runtimeType), [
        CounterStore,
        ProfileStore,
      ]);
    });
  });

  group('dispose', () {
    test('changes after dispose are ignored, dispose is idempotent', () {
      final store = CounterStore();
      var notified = 0;
      store.addListener(() => notified++);
      store
        ..dispose()
        ..dispose()
        ..increment();
      expect(store.isDisposed, isTrue);
      expect(store.state, 0);
      expect(notified, 0);
    });
  });
}

class _BareObserver extends LuciaObserver {}

class _ThrowingObserver extends LuciaObserver {
  @override
  void onTransition(Transition<Object?> transition) =>
      throw StateError('observer');
}

Future<void> runZonedGuardedAsync(
  Future<void> Function() body,
  void Function(Object error) onError,
) {
  final completer = Completer<void>();
  runZonedGuarded(() async {
    await body();
    completer.complete();
  }, (error, _) => onError(error));
  return completer.future;
}
