// Persistence features: versions + migration, expiry, offline async data,
// encrypted storage, persisted and undoable collections. Runs on the VM
// and in Chrome (MemoryStorage only).
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugReplaceState;

import 'support.dart';

class V1 extends Store<int> with Persist<int> {
  V1() : super(0);
  @override
  String get persistKey => 'k';
  @override
  Object? toJson(int s) => s;
  @override
  int fromJson(Object? json) => json! as int;
  void set7() => set(7);
}

/// Version 3: saved as {'n': int}.
class V3 extends Store<int> with Persist<int> {
  V3() : super(0);
  @override
  String get persistKey => 'k';
  @override
  int get persistVersion => 3;
  @override
  Object? toJson(int s) => {'n': s};
  @override
  int fromJson(Object? json) => (json! as Map)['n']! as int;
  @override
  Object? migrate(int fromVersion, Object? json) => switch (fromVersion) {
    1 => {'count': json}, // v1 saved a bare int
    2 => {'n': (json! as Map)['count']},
    _ => null,
  };
  void set5() => set(5);
}

class Aged extends Store<int> with Persist<int> {
  Aged(this.age, [this.expires]) : super(0);
  final Duration? age;
  final DateTime? expires;
  @override
  String get persistKey => 'k';
  @override
  Object? toJson(int s) => s;
  @override
  int fromJson(Object? json) => json! as int;
  @override
  Duration? get persistMaxAge => age;
  @override
  DateTime? persistExpiresAt(int state) => expires;
  void set9() => set(9);
}

/// A "cipher" for tests only: reverses text. Not secure, and not shipped.
final class ReverseCipher implements StorageCipher {
  @override
  String encrypt(String plain) => plain.split('').reversed.join();
  @override
  String decrypt(String sealed) {
    final plain = sealed.split('').reversed.join();
    jsonDecode(plain); // throws on garbage, like an authenticated cipher
    return plain;
  }
}

class Products extends PersistedAsyncStore<List<String>> {
  @override
  String get persistKey => 'products';
  @override
  Object? dataToJson(List<String> data) => data;
  @override
  List<String> dataFromJson(Object? json) => [
    for (final e in json! as List) e as String,
  ];
  Future<void> refresh(Future<List<String>> Function() fetch) => load(fetch);
}

int _now() => DateTime.now().millisecondsSinceEpoch;

void main() {
  late MemoryStorage storage;
  late RecordingObserver observer;
  setUp(() {
    storage = MemoryStorage();
    Lucia.storage = storage;
    observer = RecordingObserver();
    Lucia.observer = observer;
  });
  tearDown(() {
    Lucia.storage = null;
    Lucia.observer = null;
  });

  group('versions and migration', () {
    test('version 1 with no expiry saves bare JSON, as before', () async {
      V1().set7();
      await flush();
      expect(storage.read('k'), 7);
    });

    test('higher version wraps and restores', () async {
      V3().set5();
      await flush();
      final saved = storage.read('k')! as Map;
      expect(saved[r'$lucia'], 1);
      expect(saved['v'], 3);
      expect(saved['data'], {'n': 5});
      expect(saved['at'], isA<int>());
      expect(V3().state, 5);
    });

    test('migrates step by step from unversioned data', () async {
      await storage.write('k', 4); // v1: bare int
      expect(V3().state, 4);
      await flush();
      // rewritten at the current version
      expect((storage.read('k')! as Map)['v'], 3);
      expect(((storage.read('k')! as Map)['data'] as Map)['n'], 4);
    });

    test('migrates from a middle version', () async {
      await storage.write('k', {
        r'$lucia': 1,
        'v': 2,
        'data': {'count': 8},
      });
      expect(V3().state, 8);
    });

    test('no migration (null) drops the old data', () async {
      await storage.write('k', {r'$lucia': 1, 'v': 1, 'data': 4});
      // V1 reading data saved as v1 is fine; make a store at v2 w/o migrate:
      final s = _Plain2();
      expect(s.state, 0);
      await flush();
      expect(storage.read('k'), isNull);
    });

    test('data from a newer version is ignored, reported, kept', () async {
      await storage.write('k', {
        r'$lucia': 1,
        'v': 9,
        'data': {'n': 1},
      });
      expect(V3().state, 0);
      expect(observer.errors.single.$1, '<restore>');
      expect(storage.read('k'), isNotNull);
    });
  });

  group('expiry', () {
    test('fresh data within maxAge is restored', () async {
      final a = Aged(const Duration(hours: 1))..set9();
      await flush();
      expect(a.state, 9);
      expect(Aged(const Duration(hours: 1)).state, 9);
    });

    test('data older than maxAge is ignored and deleted', () async {
      await storage.write('k', {
        r'$lucia': 1,
        'v': 1,
        'at': _now() - 7200000,
        'data': 9,
      });
      expect(Aged(const Duration(hours: 1)).state, 0);
      await flush();
      expect(storage.read('k'), isNull);
    });

    test('bare data has no save time: expired under a maxAge', () async {
      await storage.write('k', 9);
      expect(Aged(const Duration(days: 1)).state, 0);
    });

    test('persistExpiresAt is stored and honored', () async {
      final past = DateTime.now().subtract(const Duration(seconds: 1));
      Aged(null, past).set9();
      await flush();
      final stored = storage.read('k')! as Map;
      expect(stored['exp'], past.millisecondsSinceEpoch);
      // the saved expiry has passed: ignored, even with no expiry now
      expect(Aged(null).state, 0);
      await flush();
      expect(storage.read('k'), isNull);
    });

    test('PersistedCell options', () async {
      final c = PersistedCell<int>(
        'pc',
        0,
        version: 2,
        migrate: (from, json) => (json! as int) * 10,
        maxAge: const Duration(hours: 1),
      );
      c.set(3);
      await flush();
      expect(
        PersistedCell<int>(
          'pc',
          0,
          version: 2,
          maxAge: const Duration(hours: 1),
        ).state,
        3,
      );
      await storage.write('old', 2);
      final m = PersistedCell<int>(
        'old',
        0,
        version: 2,
        migrate: (f, j) => (j! as int) * 10,
      );
      expect(m.state, 20);
    });
  });

  group('offline async data', () {
    test('starts loading with nothing saved', () {
      expect(Products().state, isA<AsyncLoading<List<String>>>());
    });

    test('fresh data is saved; next start shows it from cache', () async {
      final a = Products();
      await a.refresh(() async => ['a', 'b']);
      await flush();
      expect(a.isFromCache, isFalse);
      expect((a.state as AsyncData).fromCache, isFalse);
      expect(storage.read('products'), ['a', 'b']);

      final b = Products();
      final first = b.state as AsyncData<List<String>>;
      expect(first.value, ['a', 'b']);
      expect(first.fromCache, isTrue);
      expect(b.isFromCache, isTrue);
    });

    test('while refreshing and offline the cache stays visible', () async {
      await storage.write('products', ['x']);
      final s = Products();
      final fetch = Completer2<List<String>>();
      final done = s.refresh(() => fetch.future);
      expect(s.state, isA<AsyncLoading<List<String>>>());
      expect(s.state.data, ['x']);
      expect(s.isFromCache, isTrue);
      fetch.fail(StateError('offline'));
      await done;
      expect(s.state, isA<AsyncError<List<String>>>());
      expect(s.state.data, ['x']);
      expect(s.isFromCache, isTrue);
      await s.refresh(() async => ['y']);
      expect(s.isFromCache, isFalse);
      expect((s.state as AsyncData).fromCache, isFalse);
    });

    test('the cached state is not saved again (age not renewed)', () async {
      await storage.write('products', ['x']);
      Products().state;
      await flush();
      expect(storage.read('products'), ['x']);
    });

    test('expired cache is ignored', () async {
      await storage.write('products', {
        r'$lucia': 1,
        'v': 1,
        'at': 1,
        'data': ['old'],
      });
      expect(_Expiring().state, isA<AsyncLoading<List<String>>>());
    });

    test('PersistedAsyncCell', () async {
      final c = PersistedAsyncCell<int>('n');
      await c.load(() => 5);
      await flush();
      expect(storage.read('n'), 5);
      final d = PersistedAsyncCell<int>('n');
      expect((d.state as AsyncData<int>).fromCache, isTrue);
      await d.reload(); // before first load: nothing
      await d.load(() => 6);
      await d.reload();
      expect(d.state, const AsyncData(6));
      expect(() => PersistedAsyncCell<List<int>>('x'), throwsArgumentError);
    });

    test('AsyncData equality includes fromCache', () {
      expect(const AsyncData(1), isNot(const AsyncData(1, fromCache: true)));
      expect(const AsyncData(1), const AsyncData(1));
    });
  });

  group('clear', () {
    test('Lucia.clearPersisted empties storage; stores keep state', () async {
      final a = V1()..set7();
      ListCell<int>.persisted('l').add(1);
      await flush();
      expect(storage.read('k'), 7);
      await Lucia.clearPersisted();
      expect(storage.read('k'), isNull);
      expect(storage.read('l'), isNull);
      expect(a.state, 7);
      a.set(8);
      await flush();
      expect(storage.read('k'), 8);
    });

    test('clear through CipherStorage and with no storage', () async {
      final inner = MemoryStorage();
      final s = CipherStorage(inner: inner, cipher: ReverseCipher());
      await s.write('a', 1);
      await s.clear();
      expect(inner.read('a'), isNull);
      Lucia.storage = null;
      await Lucia.clearPersisted(); // nothing to clear
    });

    test('a storage that cannot clear says so', () async {
      await expectLater(
        _Counting(storage, () {}).clear(),
        throwsUnsupportedError,
      );
    });
  });

  group('CipherStorage', () {
    test('values are unreadable in the inner storage and round trip', () async {
      final inner = MemoryStorage();
      final s = CipherStorage(inner: inner, cipher: ReverseCipher());
      await s.write('a', {'secret': 'hunter2'});
      final raw = inner.read('a');
      expect(raw, isA<String>());
      expect(raw as String, isNot(contains('hunter2')));
      expect(s.read('a'), {'secret': 'hunter2'});
      await s.delete('a');
      expect(inner.read('a'), isNull);
      expect(s.read('a'), isNull);
    });

    test('works under Persist', () async {
      final inner = MemoryStorage();
      Lucia.storage = CipherStorage(inner: inner, cipher: ReverseCipher());
      V1().set7();
      await flush();
      expect(inner.read('k'), isA<String>());
      expect(V1().state, 7);
    });

    test('damaged, moved or plain values are not read', () async {
      final inner = MemoryStorage();
      final errors = <String>[];
      final s = CipherStorage(
        inner: inner,
        cipher: ReverseCipher(),
        onError: (k, e) => errors.add(k),
      );
      await s.write('a', 1);
      await inner.write('b', inner.read('a')); // copied under another key
      await inner.write('c', 'not valid');
      await inner.write('d', {'plain': true});
      expect(s.read('b'), isNull);
      expect(s.read('c'), isNull);
      expect(s.read('d'), isNull);
      expect(errors, ['b', 'c']);
      final lenient = CipherStorage(
        inner: inner,
        cipher: ReverseCipher(),
        acceptPlain: true,
      );
      expect(lenient.read('d'), {'plain': true});
    });

    test('a cipher that throws fails the write future', () async {
      final s = CipherStorage(inner: MemoryStorage(), cipher: _Broken());
      await expectLater(s.write('a', 1), throwsStateError);
    });
  });

  group('collection cells', () {
    test(
      'ListCell.persisted saves, restores, ignores unrelated keys',
      () async {
        final l = ListCell<String>.persisted('l', initial: ['x']);
        expect(l.toList(), ['x']);
        l.add('y');
        l.add('z');
        await flush();
        expect(storage.read('l'), ['x', 'y', 'z']);
        expect(ListCell<String>.persisted('l').toList(), ['x', 'y', 'z']);
      },
    );

    test('a batch is saved once', () async {
      final l = ListCell<int>.persisted('l');
      var writes = 0;
      Lucia.storage = _Counting(storage, () => writes++);
      batch(() {
        l.add(1);
        l.add(2);
        l.add(3);
      });
      l.add(4);
      await flush();
      expect(writes, 1);
      expect(storage.read('l'), [1, 2, 3, 4]);
    });

    test('elements with toJson / fromJson; double and int', () async {
      ListCell<(int, String)>.persisted(
        'p',
        toJson: (e) => [e.$1, e.$2],
        fromJson: (j) => ((j! as List)[0] as int, (j as List)[1] as String),
      ).add((1, 'a'));
      await flush();
      final again = ListCell<(int, String)>.persisted(
        'p',
        toJson: (e) => [e.$1, e.$2],
        fromJson: (j) => ((j! as List)[0] as int, (j as List)[1] as String),
      );
      expect(again.single, (1, 'a'));
      await storage.write('d', [2]); // web: 2.0 saved as 2
      expect(ListCell<double>.persisted('d').single, 2.0);
    });

    test('needs fromJson for non-scalar elements', () {
      expect(() => ListCell<List<int>>.persisted('q'), throwsArgumentError);
      expect(() => SetCell<Object>.persisted('q'), throwsArgumentError);
      expect(() => MapCell<String, Object>.persisted('q'), throwsArgumentError);
      expect(
        () => MapCell<(int, int), int>.persisted('q'),
        throwsArgumentError,
      );
    });

    test('with no Lucia.storage, a test gets its own in-memory one', () {
      Lucia.storage = null;
      final q = ListCell<int>.persisted('q')..add(1);
      expect(q, [1]);
      expect(Lucia.storage, isNull); // the test default is not set here
    });

    test('SetCell and MapCell persist (int keys too)', () async {
      final s = SetCell<int>.persisted('s')..addAll([3, 1, 2]);
      MapCell<int, String>.persisted('m', initial: {1: 'a'})[2] = 'b';
      await flush();
      expect(storage.read('s'), [3, 1, 2]);
      expect(storage.read('m'), {'1': 'a', '2': 'b'});
      expect(SetCell<int>.persisted('s').toList(), [3, 1, 2]);
      expect(MapCell<int, String>.persisted('m'), {1: 'a', 2: 'b'});
      expect(s.length, 3);
    });

    test('unreadable saved data is reported and ignored', () async {
      await storage.write('l', {'not': 'a list'});
      expect(ListCell<int>.persisted('l', initial: [1]).toList(), [1]);
      expect(observer.errors.single.$1, '<restore>');
    });

    test('version, migrate, maxAge on a collection', () async {
      await storage.write('l', [1, 2]);
      final l = ListCell<int>.persisted(
        'l',
        persistVersion: 2,
        migrate: (from, json) => [
          for (final e in json! as List) (e as int) * 2,
        ],
      );
      expect(l.toList(), [2, 4]);
      await flush();
      expect((storage.read('l')! as Map)['v'], 2);
      final old = ListCell<int>.persisted(
        'l',
        persistVersion: 2,
        persistMaxAge: const Duration(hours: 1),
      );
      expect(old.toList(), isEmpty); // saved without a time
      await flush();
      expect(storage.read('l'), isNull);
    });

    test('undo and redo on a list', () async {
      final l = ListCell<int>.undoable();
      expect(l.canUndo, isFalse);
      l.add(1);
      l.add(2);
      batch(() {
        l.add(3);
        l.add(4);
      });
      expect(l.canUndo, isTrue);
      l.undo();
      expect(l.toList(), [1, 2]);
      l.undo();
      expect(l.toList(), [1]);
      expect(l.canRedo, isTrue);
      l.redo();
      expect(l.toList(), [1, 2]);
      l.add(9); // clears redo
      expect(l.canRedo, isFalse);
      l.clearHistory();
      expect(l.canUndo, isFalse);
      l.undo();
      expect(l.toList(), [1, 2, 9]);
    });

    test('undo is named in the log and not recorded as a change', () async {
      final l = ListCell<int>.undoable()..add(1);
      observer.transitions.clear();
      l.undo();
      expect(observer.methods, ['undo']);
      expect(l.canUndo, isFalse);
      expect(l.canRedo, isTrue);
    });

    test('history limit', () {
      final l = ListCell<int>.undoable(historyLimit: 2);
      for (var i = 0; i < 5; i++) {
        l.add(i);
      }
      l.undo();
      l.undo();
      l.undo();
      expect(l.toList(), [0, 1, 2]);
    });

    test('undo steps are exact for inserts, sorts, ranges and clears', () {
      final l = ListCell<int>.undoable(initial: [3, 1, 2]);
      final states = <List<int>>[l.toList()];
      void step(void Function() change) {
        change();
        states.add(l.toList());
      }

      step(() => l.insert(1, 9));
      step(l.sort);
      step(() => l.replaceRange(0, 2, [7, 7, 7]));
      step(() => l.removeAt(2));
      step(l.clear);
      step(() => l.addAll([4, 4]));
      for (var i = states.length - 2; i >= 0; i--) {
        l.undo();
        expect(l.toList(), states[i]);
      }
      for (var i = 1; i < states.length; i++) {
        l.redo();
        expect(l.toList(), states[i]);
      }
    });

    test('Set and Map undo', () {
      final s = SetCell<int>.undoable()..add(1);
      s.add(2);
      s.undo();
      expect(s, {1});
      final m = MapCell<String, int>.undoable()..['a'] = 1;
      m['a'] = 2;
      m.remove('a');
      m.undo();
      expect(m, {'a': 2});
      m.undo();
      expect(m, {'a': 1});
      m.redo();
      expect(m, {'a': 2});
    });

    test('undo is saved; persisted + undo together', () async {
      final l = ListCell<int>.persisted('l', undo: true)..add(1);
      l.add(2);
      await flush();
      l.undo();
      await flush();
      expect(storage.read('l'), [1]);
    });

    test('plain cells: undo does nothing, no hooks', () {
      final l = ListCell<int>()..add(1);
      l.undo();
      l.redo();
      expect(l.canUndo, isFalse);
      expect(l.toList(), [1]);
    });

    test('clearPersisted deletes the saved copy only', () async {
      final l = ListCell<int>.persisted('l')..add(1);
      await flush();
      await l.clearPersisted();
      expect(storage.read('l'), isNull);
      expect(l.toList(), [1]);
    });

    test('debugReplaceState is not saved or recorded', () async {
      final l = ListCell<int>.persisted('l', undo: true);
      debugReplaceState(l, [5]);
      await flush();
      expect(l.toList(), [5]);
      expect(storage.read('l'), isNull);
      expect(l.canUndo, isFalse);
    });
  });
}

class _Plain2 extends Store<int> with Persist<int> {
  _Plain2() : super(0);
  @override
  String get persistKey => 'k';
  @override
  int get persistVersion => 2;
  @override
  Object? toJson(int s) => s;
  @override
  int fromJson(Object? json) => json! as int;
}

class _Expiring extends Products {
  @override
  Duration? get persistMaxAge => const Duration(hours: 1);
}

class _Broken implements StorageCipher {
  @override
  String encrypt(String plain) => throw StateError('no key');
  @override
  String decrypt(String sealed) => throw StateError('no key');
}

class _Counting implements LuciaStorage {
  _Counting(this.inner, this.onWrite);
  final LuciaStorage inner;
  final void Function() onWrite;
  @override
  Object? read(String key) => inner.read(key);
  @override
  Future<void> write(String key, Object? value) {
    onWrite();
    return inner.write(key, value);
  }

  @override
  Future<void> delete(String key) => inner.delete(key);
}

/// A completer that can fail without an unhandled-error warning.
class Completer2<T> {
  final _c = Completer<T>();
  Future<T> get future => _c.future;
  void fail(Object e) => _c.completeError(e);
}
