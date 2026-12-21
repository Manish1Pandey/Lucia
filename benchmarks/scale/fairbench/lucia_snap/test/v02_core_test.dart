// Tests change some stores directly to check the store itself.
// ignore_for_file: invalid_use_of_protected_member

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class AuthStore extends Store<String?> {
  AuthStore() : super('ana');
  void logout() => set(null);
}

class CartStore extends Store<List<String>> {
  CartStore(this.auth) : super(const ['apple']) {
    effect(() {
      effectRuns++;
      if (auth.state == null) set(const []);
    });
  }
  final AuthStore auth;
  int effectRuns = 0;
}

class CheckoutStore extends Store<int> {
  CheckoutStore() : super(0);
  final pay = Mutation<String>();
  Future<void> checkout(Future<String> Function() api) => pay.run(api);
}

class FlakyStore extends AsyncStore<String> {
  FlakyStore({required this.failures});
  int failures;
  int calls = 0;

  Future<String> _fetch() async {
    calls++;
    if (failures > 0) {
      failures--;
      throw StateError('flaky');
    }
    return 'ok';
  }

  Future<void> refresh({RetryPolicy? retry}) => load(_fetch, retry: retry);
}

/// Throws [errors] in turn, then answers 'ok'.
class ErrorsStore extends AsyncStore<String> {
  ErrorsStore(this.errors);
  final List<Object> errors;
  int calls = 0;

  Future<String> _fetch() async {
    calls++;
    if (errors.isNotEmpty) throw errors.removeAt(0);
    return 'ok';
  }

  Future<void> refresh(RetryPolicy retry) => load(_fetch, retry: retry);
}

class Settings extends Store<int> with Persist<int> {
  Settings([this.key = 'settings']) : super(1);
  final String key;
  @override
  String get persistKey => key;
  @override
  Object? toJson(int state) => {'v': state};
  @override
  int fromJson(Object? json) => (json! as Map<String, Object?>)['v']! as int;
  void change(int v) => set(v);
}

class Editor extends Store<int> with Undo<int> {
  Editor([this.limit = 100]) : super(1);
  final int limit;
  @override
  int get historyLimit => limit;
  void type(int v) => set(v);
}

class SavedEditor extends Store<int> with Persist<int>, Undo<int> {
  SavedEditor() : super(0);
  @override
  String get persistKey => 'saved-editor';
  @override
  Object? toJson(int state) => state;
  @override
  int fromJson(Object? json) => json! as int;
  void type(int v) => set(v);
}

class _BadJson extends Store<int> with Persist<int> {
  _BadJson() : super(0);
  @override
  String get persistKey => 'bad';
  @override
  Object? toJson(int state) => DateTime(2026); // not JSON
  @override
  int fromJson(Object? json) => 0;
}

class CountingStorage implements LuciaStorage {
  final inner = MemoryStorage();
  int writes = 0;
  @override
  Object? read(String key) => inner.read(key);
  @override
  Future<void> write(String key, Object? value) {
    writes++;
    return inner.write(key, value);
  }

  @override
  Future<void> delete(String key) => inner.delete(key);
}

class FailingStorage implements LuciaStorage {
  @override
  Object? read(String key) => null;
  @override
  Future<void> write(String key, Object? value) =>
      Future.error(StateError('disk full'));
  @override
  Future<void> delete(String key) => Future.value();
}

void main() {
  late RecordingObserver observer;
  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() {
    Lucia.observer = null;
    Lucia.storage = null;
    Lucia.captureMethodNames = true;
  });

  group('FR-16 cell', () {
    test('anyone can set it; it works with Derived', () {
      final count = Cell(0);
      final doubled = Derived(() => count.state * 2);
      var notified = 0;
      doubled.addListener(() => notified++);
      count.set(2);
      count.update((v) => v + 1);
      expect(count.state, 3);
      expect(doubled.state, 6);
      expect(notified, 2);
    });
  });

  group('FR-19 effects', () {
    test('runs at start, on relevant change, never after dispose', () {
      final auth = AuthStore();
      final cart = CartStore(auth);
      expect(cart.effectRuns, 1);
      cart.set(const ['apple', 'pear']); // cart is not read by the effect
      expect(cart.effectRuns, 1);
      auth.logout();
      expect(cart.effectRuns, 2);
      expect(cart.state, isEmpty);
      cart.dispose();
      auth.set('bo');
      expect(cart.effectRuns, 2);
    });

    test('standalone Effect follows select and stops on dispose', () {
      final profile = ProfileStore();
      final names = <String>[];
      final effect = Effect(() => names.add(profile.select((p) => p.name)));
      profile.birthday();
      profile.rename('Bo');
      effect.dispose();
      profile.rename('Cy');
      expect(names, ['Ana', 'Bo']);
      expect(effect.isDisposed, isTrue);
    });

    test('effect on a disposed store is disposed at once', () {
      final store = CounterStore()..dispose();
      var runs = 0;
      final effect = store.effect(() => runs += store.state);
      expect(effect.isDisposed, isTrue);
      expect(runs, 0);
    });
  });

  group('FR-20 batch', () {
    test('an effect reading two stores runs once per batch', () {
      final a = Cell(0);
      final b = Cell(0);
      var runs = 0;
      Effect(() {
        a.state;
        b.state;
        runs++;
      });
      a.set(1);
      b.set(1);
      expect(runs, 3); // 1 initial + 2 unbatched

      batch(() {
        a.set(2);
        b.set(2);
      });
      expect(runs, 4); // + 1 for the batch
    });

    test('nested batches flush at the outer end; reads are current', () {
      final a = Cell(1);
      final doubled = Derived(() => a.state * 2);
      var notified = 0;
      doubled.addListener(() => notified++);
      final result = batch(() {
        a.set(2);
        batch(() => a.set(3));
        expect(notified, 0);
        expect(doubled.state, 6); // already current inside the batch
        return 'done';
      });
      expect(result, 'done');
      expect(notified, 1);
    });
  });

  group('FR-22 family (core)', () {
    test('one member per key, evict and dispose', () {
      final products = Family<String, CounterStore>(
        (id) => CounterStore(id.length),
      );
      final p1 = products['p1'];
      expect(identical(products['p1'], p1), isTrue);
      expect(identical(products['p22'], p1), isFalse);
      expect(products['p22'].state, 3);
      expect(products.keys, ['p1', 'p22']);
      products.evict('p1');
      expect(p1.disposed, 1);
      expect(products.contains('p1'), isFalse);
      final p22 = products['p22'];
      products.dispose();
      expect(p22.disposed, 1);
      expect(() => products['x'], throwsStateError);
    });
  });

  group('FR-23 mutation', () {
    test('idle -> running -> done; double run executes once', () async {
      final store = CheckoutStore();
      final seen = <Async<String>?>[];
      store.pay.addListener(() => seen.add(store.pay.state));
      expect(store.pay.isIdle, isTrue);
      var calls = 0;
      Future<String> api() async {
        calls++;
        await flush();
        return 'receipt';
      }

      final first = store.checkout(api);
      expect(store.pay.isRunning, isTrue);
      final second = store.checkout(api);
      await Future.wait([first, second]);
      expect(calls, 1);
      expect(seen, [const AsyncLoading<String>(), const AsyncData('receipt')]);
      expect(observer.methods, ['checkout', 'checkout']);
      store.pay.reset();
      expect(store.pay.isIdle, isTrue);
    });

    test('failure is state + observer, not a crash', () async {
      final pay = Mutation<int>();
      await pay.run(() => throw StateError('declined'));
      expect(pay.state, isA<AsyncError<int>>());
      expect(observer.errors.single.$2, isStateError);
    });

    test('dispose mid-run: no state change, no error', () async {
      final pay = Mutation<int>();
      final gate = Completer<int>();
      final done = pay.run(() => gate.future);
      pay.dispose();
      gate.completeError(StateError('late'));
      await done;
      expect(pay.state, const AsyncLoading<int>());
      expect(observer.errors, isEmpty);
    });
  });

  group('FR-24 retry', () {
    test('fails twice then succeeds: one AsyncData, 3 calls', () async {
      final store = FlakyStore(failures: 2);
      final seen = <Async<String>>[];
      store.addListener(() => seen.add(store.state));
      await store.refresh(
        retry: const RetryPolicy(times: 3, delay: Duration.zero),
      );
      expect(store.calls, 3);
      expect(seen, [const AsyncData('ok')]);
      expect(observer.errors, isEmpty);
    });

    test('gives up after the retries: one error', () async {
      final store = FlakyStore(failures: 9);
      await store.refresh(
        retry: const RetryPolicy(times: 2, delay: Duration.zero),
      );
      expect(store.calls, 3);
      expect(store.state, isA<AsyncError<String>>());
      expect(observer.errors, hasLength(1));
    });

    test('without retry, one call', () async {
      final store = FlakyStore(failures: 1);
      await store.refresh();
      expect(store.calls, 1);
    });

    test('stops when a newer load starts or the store is disposed', () async {
      final store = FlakyStore(failures: 9);
      final old = store.refresh(
        retry: const RetryPolicy(times: 5, delay: Duration(milliseconds: 20)),
      );
      await flush();
      store.failures = 0;
      await store.refresh();
      await old;
      expect(store.calls, 2); // the old load never retried
      expect(store.state, const AsyncData('ok'));

      final other = FlakyStore(failures: 9);
      final pending = other.refresh(
        retry: const RetryPolicy(times: 5, delay: Duration(milliseconds: 20)),
      );
      await flush();
      other.dispose();
      await pending;
      expect(other.calls, 1);
    });

    test('when: only the errors it accepts are retried', () async {
      final seen = <Object>[];
      final store = ErrorsStore([
        TimeoutException('slow'),
        TimeoutException('slow'),
        const FormatException('bad'),
      ]);
      await store.refresh(
        RetryPolicy(
          times: 5,
          delay: Duration.zero,
          when: (error) {
            seen.add(error);
            return error is TimeoutException;
          },
        ),
      );
      expect(store.calls, 3); // two retries, then the FormatException stops
      expect(seen, [
        isA<TimeoutException>(),
        isA<TimeoutException>(),
        isFormatException,
      ]);
      expect((store.state as AsyncError<String>).error, isFormatException);
      expect(observer.errors.single.$2, isFormatException);
    });

    test('when accepting every error is the same as no when', () async {
      final store = ErrorsStore([StateError('a'), StateError('b')]);
      await store.refresh(
        RetryPolicy(times: 3, delay: Duration.zero, when: (_) => true),
      );
      expect(store.calls, 3);
      expect(store.state, const AsyncData('ok'));
      expect(observer.errors, isEmpty);
    });

    test('when rejecting: one call, whatever attempts are left', () async {
      final store = ErrorsStore([StateError('a')]);
      await store.refresh(
        RetryPolicy(times: 3, delay: Duration.zero, when: (_) => false),
      );
      expect(store.calls, 1);
      expect(store.state, isA<AsyncError<String>>());
      expect(observer.errors, hasLength(1));
    });

    test('when throwing: its error is reported too, and the failure is not '
        'retried', () async {
      final store = ErrorsStore([StateError('fetch')]);
      await store.refresh(
        RetryPolicy(
          times: 3,
          delay: Duration.zero,
          when: (_) => throw ArgumentError('when'),
        ),
      );
      expect(store.calls, 1);
      expect((store.state as AsyncError<String>).error, isStateError);
      expect(observer.errors.map((e) => e.$2), [isArgumentError, isStateError]);
      expect(observer.errors.map((e) => e.$1), ['refresh', 'refresh']);
    });

    test('AsyncCell.reload keeps the policy, when included', () async {
      var calls = 0;
      final cell = AsyncCell<int>();
      final policy = RetryPolicy(
        times: 3,
        delay: Duration.zero,
        when: (error) => error is TimeoutException,
      );
      Future<int> fetch() async {
        calls++;
        throw calls.isOdd ? TimeoutException('slow') : StateError('down');
      }

      await cell.load(fetch, retry: policy);
      expect(calls, 2); // the timeout is retried, the StateError is not
      await cell.reload();
      expect(calls, 4);
      cell.dispose();
    });

    test('a const policy may name a static or top-level when', () {
      const policy = RetryPolicy(when: _isTimeout);
      expect(policy.when!(TimeoutException('t')), isTrue);
      expect(policy.when!(StateError('s')), isFalse);
      expect(const RetryPolicy().when, isNull);
    });
  });

  group('FR-26 persist', () {
    test('saved after changes, restored by a new instance', () async {
      Lucia.storage = MemoryStorage();
      Settings().change(7);
      await flush();
      expect(Settings().state, 7);
    });

    test('several changes in a row are saved once', () async {
      final storage = Lucia.storage = CountingStorage();
      Settings()
        ..change(2)
        ..change(3)
        ..change(4);
      await flush();
      expect(storage.writes, 1);
      expect(Settings().state, 4);
    });

    test('corrupt data falls back to the initial state and is reported', () {
      final storage = Lucia.storage = MemoryStorage();
      storage.write('settings', {'v': 'not a number'});
      expect(Settings().state, 1);
      expect(observer.errors.single.$1, '<restore>');
    });

    test(
      'write failures and non-JSON values are reported, not thrown',
      () async {
        Lucia.storage = FailingStorage();
        Settings().change(5);
        await flush();
        expect(observer.errors.single.$1, '<persist>');
      },
    );

    test('a non-JSON value is reported, not thrown', () async {
      Lucia.storage = MemoryStorage();
      _BadJson().set(1);
      await flush();
      expect(observer.errors.single.$1, '<persist>');
    });

    test('no storage set: a test gets its own in-memory one', () {
      expect(Lucia.storage, isNull);
      expect(() => Settings().state, returnsNormally);
    });

    test('clearPersisted removes the saved state', () async {
      Lucia.storage = MemoryStorage();
      final settings = Settings()..change(9);
      await flush();
      await settings.clearPersisted();
      expect(Settings().state, 1);
      expect(settings.state, 9);
    });

    test('works together with Undo', () async {
      Lucia.storage = MemoryStorage();
      final editor = SavedEditor()
        ..type(1)
        ..type(2)
        ..undo();
      await flush();
      expect(editor.state, 1);
      expect(SavedEditor().state, 1);
    });
  });

  group('FR-27 undo', () {
    test('1 -> 2 -> 3, undo, undo, redo, new change clears redo', () {
      final editor = Editor()
        ..type(2)
        ..type(3);
      expect(editor.canRedo, isFalse);
      editor.undo();
      expect(editor.state, 2);
      editor.undo();
      expect(editor.state, 1);
      expect(editor.canUndo, isFalse);
      editor.undo(); // nothing to undo
      editor.redo();
      expect(editor.state, 2);
      expect(editor.canRedo, isTrue);
      editor.type(9);
      expect(editor.canRedo, isFalse);
      editor.redo(); // nothing to redo
      expect(editor.state, 9);
      expect(observer.methods, [
        'type',
        'type',
        'undo',
        'undo',
        'redo',
        'type',
      ]);
    });

    test('history limit and clearHistory', () {
      final editor = Editor(2)
        ..type(2)
        ..type(3)
        ..type(4)
        ..undo()
        ..undo()
        ..undo();
      expect(editor.state, 2);
      editor.clearHistory();
      expect(editor.canUndo, isFalse);
      expect(editor.canRedo, isFalse);
    });

    test('canUndo is tracked', () {
      final editor = Editor();
      final canUndo = Derived(() => editor.canUndo);
      var notified = 0;
      canUndo.addListener(() => notified++);
      editor.type(2);
      expect(canUndo.state, isTrue);
      expect(notified, 1);
    });
  });

  group('FR-30 method name switch', () {
    test('off: no stack capture, names read <off>; given names stay', () {
      Lucia.captureMethodNames = false;
      final editor = Editor()
        ..type(2)
        ..undo();
      expect(observer.methods, ['<off>', 'undo']);
      expect(editor.state, 1);
    });
  });
}

bool _isTimeout(Object error) => error is TimeoutException;
