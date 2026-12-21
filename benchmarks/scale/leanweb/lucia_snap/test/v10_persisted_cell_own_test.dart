import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart'
    show resetStoreRefsExcept, storeRefInstances;

import 'support.dart';

typedef Todo = ({int id, bool done});

/// The learnability todo's shape: a list that is not saved, plus one
/// saved counter inside the same store.
class TodoStore extends Store<List<Todo>> {
  TodoStore() : super(const []);

  late final doneCount = own(PersistedCell('todo.doneCount', 0));

  void add(int id) => set([...state, (id: id, done: false)]);
  void toggle(int id) {
    set([
      for (final t in state)
        if (t.id == id) (id: t.id, done: !t.done) else t,
    ]);
    doneCount.value += state.firstWhere((t) => t.id == id).done ? 1 : -1;
  }
}

class Owner extends Store<int> {
  Owner() : super(0);
  late final first = own(CounterStore());
  late final second = own(CounterStore());
  late final loads = own(AsyncCell<int>.data(0));
}

class Logged implements Disposable {
  Logged(this.log, this.name);
  final List<String> log;
  final String name;
  @override
  void dispose() => log.add(name);
}

class LogOwner extends Store<int> {
  LogOwner(this.log) : super(0);
  final List<String> log;
  void take(String name) => own(Logged(log, name));
}

void main() {
  late MemoryStorage storage;
  setUp(() => Lucia.storage = storage = MemoryStorage());
  tearDown(() => Lucia.storage = null);

  group('PersistedCell', () {
    test('saves after a change and restores in a new instance', () async {
      final todos = TodoStore()
        ..add(1)
        ..toggle(1);
      expect(todos.doneCount.value, 1);
      expect(storage.read('todo.doneCount'), isNull); // saved in a microtask
      await flush();
      expect(storage.read('todo.doneCount'), 1);
      todos.dispose();

      final again = TodoStore();
      expect(again.state, isEmpty); // the list is not saved
      expect(again.doneCount.value, 1);
      again.dispose();
    });

    test('several changes in a row are saved once', () async {
      var writes = 0;
      Lucia.storage = _CountingStorage(storage, () => writes++);
      final cell = PersistedCell('n', 0);
      cell
        ..value = 1
        ..value = 2
        ..value = 3;
      await flush();
      expect(writes, 1);
      expect(storage.read('n'), 3);
      cell.dispose();
    });

    test('scalars need no converters, nullable too', () async {
      await storage.write('s', 'hi');
      await storage.write('b', true);
      await storage.write('d', 2.5);
      await storage.write('ns', null);
      expect(PersistedCell('s', '').value, 'hi');
      expect(PersistedCell('b', false).value, isTrue);
      expect(PersistedCell('d', 0.0).value, 2.5);
      expect(PersistedCell<String?>('ns', 'x').value, 'x');
      expect(PersistedCell<num>('d', 0).value, 2.5);
    });

    test('an int saved for a double cell reads as a double', () async {
      await storage.write('d', 2);
      final cell = PersistedCell('d', 0.0);
      expect(cell.value, 2.0);
      expect(cell.value, isA<double>());
    });

    test('other types need fromJson; with it they round-trip', () async {
      expect(
        () => PersistedCell<List<String>>('tags', const []),
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.message,
            'message',
            contains('PersistedCell<List<String>> needs fromJson'),
          ),
        ),
      );
      final tags = PersistedCell<List<String>>(
        'tags',
        const [],
        fromJson: (json) => [for (final t in json! as List) t as String],
      )..value = ['a', 'b'];
      await flush();
      expect(storage.read('tags'), ['a', 'b']);
      final read = PersistedCell<List<String>>(
        'tags',
        const [],
        fromJson: (json) => [for (final t in json! as List) t as String],
      );
      expect(read.value, ['a', 'b']);
      tags.dispose();
      read.dispose();
    });

    test('toJson converts before saving', () async {
      final at = PersistedCell<DateTime>(
        'at',
        DateTime.utc(2000),
        toJson: (d) => d.toIso8601String(),
        fromJson: (json) => DateTime.parse(json! as String),
      )..value = DateTime.utc(2026, 12, 19);
      await flush();
      expect(storage.read('at'), '2026-12-19T00:00:00.000Z');
      expect(
        PersistedCell<DateTime>(
          'at',
          DateTime.utc(2000),
          fromJson: (json) => DateTime.parse(json! as String),
        ).value,
        DateTime.utc(2026, 12, 19),
      );
      at.dispose();
    });

    test('unreadable saved data falls back to initial, reported', () async {
      final observer = RecordingObserver();
      Lucia.observer = observer;
      addTearDown(() => Lucia.observer = null);
      await storage.write('n', 'not a number');
      final cell = PersistedCell('n', 7);
      expect(cell.value, 7);
      expect(observer.errors.single.$1, '<restore>');
    });

    test('is a Cell: public set and update, reported as set', () {
      final observer = RecordingObserver();
      Lucia.observer = observer;
      addTearDown(() => Lucia.observer = null);
      final Cell<int> cell = PersistedCell('n', 0)
        ..set(1)
        ..update((v) => v + 1);
      expect(cell.state, 2);
      expect(observer.methods, ['set', 'update']);
    });
  });

  group('Store.own', () {
    test('owned stores are disposed with their owner', () {
      final owner = Owner();
      final first = owner.first;
      final second = owner.second;
      final loads = owner.loads;
      owner.dispose();
      expect(first.isDisposed, isTrue);
      expect(second.isDisposed, isTrue);
      expect(loads.isDisposed, isTrue);
      expect(first.disposed, 1);
    });

    test('newest first, and at once when the owner is disposed', () {
      final log = <String>[];
      final owner = LogOwner(log)
        ..take('a')
        ..take('b');
      owner.dispose();
      expect(log, ['b', 'a']);
      owner.take('late');
      expect(log, ['b', 'a', 'late']);
    });

    test('a lazy field never read is never made', () {
      final owner = Owner()..dispose();
      // Reading it after dispose makes it and disposes it at once.
      expect(owner.first.isDisposed, isTrue);
    });

    test('an owned debounced load is cancelled with the owner', () async {
      final owner = Owner();
      var calls = 0;
      unawaited(
        owner.loads.loadDebounced(const Duration(milliseconds: 20), () async {
          calls++;
          return 1;
        }),
      );
      owner.dispose();
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(calls, 0);
    });
  });

  group('StoreRef test helpers', () {
    test('reset only instances not kept', () {
      final kept = StoreRef(CounterStore.new);
      final dropped = StoreRef(CounterStore.new);
      final family = StoreRef.family<int, CounterStore>(CounterStore.new);
      final keep = kept.instance;
      final drop = dropped.instance;
      final member = family(3).instance;
      expect(storeRefInstances(), containsAll(<Object>[keep, drop, member]));
      resetStoreRefsExcept(Set.identity()..add(keep));
      expect(keep.isDisposed, isFalse);
      expect(drop.isDisposed, isTrue);
      expect(member.isDisposed, isTrue);
      expect(kept.hasInstance, isTrue);
      expect(dropped.hasInstance, isFalse);
      expect(family.keys, isEmpty);
      kept.reset();
    });

    test('every reset runs when a dispose throws', () {
      final throwing = StoreRef(_ThrowingStore.new);
      final plain = StoreRef(CounterStore.new);
      throwing.instance;
      final other = plain.instance;
      expect(
        () => resetStoreRefsExcept(Set.identity()),
        throwsA(isA<StateError>()),
      );
      expect(other.isDisposed, isTrue);
      expect(throwing.hasInstance, isFalse);
    });
  });
}

class _ThrowingStore extends Store<int> {
  _ThrowingStore() : super(0);
  @override
  void dispose() {
    super.dispose();
    throw StateError('dispose failed');
  }
}

class _CountingStorage implements LuciaStorage {
  _CountingStorage(this._inner, this._onWrite);
  final LuciaStorage _inner;
  final void Function() _onWrite;

  @override
  Object? read(String key) => _inner.read(key);

  @override
  Future<void> write(String key, Object? value) {
    _onWrite();
    return _inner.write(key, value);
  }

  @override
  Future<void> delete(String key) => _inner.delete(key);
}
