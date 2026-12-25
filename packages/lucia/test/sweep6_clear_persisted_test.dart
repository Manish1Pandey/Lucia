// Regression tests for the sweep-6 core fixes: a clear of everything that
// fails keeps the saves scheduled before it, a loading state after a clear
// does not write the cleared data back, and the LuciaEnv.development doc
// matches the default log level.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

/// A storage written by an app that does not implement ClearableStorage.
final class _Plain implements LuciaStorage {
  final values = <String, Object?>{};
  @override
  Object? read(String key) => values[key];
  @override
  Future<void> write(String key, Object? value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}

final class _Reverse implements StorageCipher {
  @override
  String encrypt(String plain) => plain.split('').reversed.join();
  @override
  String decrypt(String sealed) => sealed.split('').reversed.join();
}

final class _Profile extends Store<String> with Persist<String> {
  _Profile() : super('');
  @override
  String get persistKey => 'sweep6.profile';
  @override
  Object? toJson(String s) => s;
  @override
  String fromJson(Object? j) => j as String;
}

final class _Loader extends PersistedAsyncStore<int> {
  @override
  String get persistKey => 'sweep6.async';
  @override
  Object? dataToJson(int d) => d;
  @override
  int dataFromJson(Object? j) => j as int;
  void data(int v) => set(AsyncData(v));
  void loading() => set(const AsyncLoading());
  void failed() => set(AsyncError(StateError('x'), StackTrace.empty));
}

Future<void> _turn() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(() => Lucia.storage = null);

  group('a failed Lucia.clearPersisted keeps the scheduled saves', () {
    test('storage without ClearableStorage', () async {
      final storage = _Plain();
      Lucia.storage = storage;
      final cell = PersistedCell<int>('sweep6.n', 0);
      cell.value;
      final p = _Profile();
      p.state;
      final list = ListCell<String>.persisted('sweep6.list', initial: []);
      cell.set(7);
      p.set('x');
      list.add('a');
      await expectLater(Lucia.clearPersisted(), throwsUnsupportedError);
      await _turn();
      expect(storage.read('sweep6.n'), isNotNull);
      expect(PersistedCell<int>('sweep6.n', 0).value, 7);
      expect(storage.read('sweep6.profile'), isNotNull);
      expect(storage.read('sweep6.list'), isNotNull);
    });

    test('CipherStorage over a storage that cannot clear', () async {
      final inner = _Plain();
      Lucia.storage = CipherStorage(inner: inner, cipher: _Reverse());
      final cell = PersistedCell<int>('sweep6.c', 0);
      cell.value;
      final p = _Profile();
      p.state;
      final list = ListCell<String>.persisted('sweep6.list2', initial: []);
      cell.set(9);
      p.set('y');
      list.add('b');
      await expectLater(Lucia.clearPersisted(), throwsUnsupportedError);
      await _turn();
      await _turn();
      expect(PersistedCell<int>('sweep6.c', 0).value, 9);
      expect(inner.read('sweep6.profile'), isNotNull);
      expect(inner.read('sweep6.list2'), isNotNull);
    });

    test('a clear that works still drops them', () async {
      final storage = MemoryStorage();
      Lucia.storage = storage;
      final cell = PersistedCell<int>('sweep6.m', 0);
      cell.value;
      cell.set(3);
      await Lucia.clearPersisted();
      await _turn();
      expect(storage.read('sweep6.m'), isNull);
    });
  });

  group('PersistedAsyncStore: data, clear, then a state not saved', () {
    late MemoryStorage storage;
    setUp(() => Lucia.storage = storage = MemoryStorage());

    test('store clearPersisted then loading', () async {
      final s = _Loader();
      s.state;
      s.data(5);
      unawaited(s.clearPersisted());
      s.loading();
      await _turn();
      expect(storage.read('sweep6.async'), isNull);
    });

    test('Lucia.clearPersisted then error', () async {
      final s = _Loader();
      s.state;
      s.data(5);
      unawaited(Lucia.clearPersisted());
      s.failed();
      await _turn();
      expect(storage.read('sweep6.async'), isNull);
    });

    test('new data after the clear is saved', () async {
      final s = _Loader();
      s.state;
      s.data(5);
      unawaited(s.clearPersisted());
      s.loading();
      s.data(6);
      await _turn();
      expect(storage.read('sweep6.async'), isNotNull);
      final again = _Loader();
      expect(again.state.data, 6);
    });
  });

  test('development logs info and up by default (doc of LuciaEnv)', () {
    expect(Logger.quietInTests, isTrue);
    expect(Logger.defaultLevel(LuciaEnv.development), LogLevel.info);
    Logger.quietInTests = false;
    addTearDown(() => Logger.quietInTests = true);
    expect(Logger.defaultLevel(LuciaEnv.development), LogLevel.trace);
  });
}
