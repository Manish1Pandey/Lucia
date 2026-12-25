// Regression tests: a failed clearPersisted / Lucia.clearPersisted does not
// write back a value that a later clear removed, and FileStorage keeps a
// state file that is not UTF-8 as .corrupt instead of throwing.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart';

/// A storage whose delete / clear finish when the test says so.
final class _Slow implements ClearableStorage {
  final data = <String, Object?>{};
  final deletes = <Completer<void>>[];
  final clears = <Completer<void>>[];
  bool slowDelete = false;
  bool slowClear = false;

  @override
  Object? read(String key) => data[key];

  @override
  Future<void> write(String key, Object? value) async => data[key] = value;

  @override
  Future<void> delete(String key) {
    if (!slowDelete) {
      data.remove(key);
      return Future<void>.value();
    }
    final done = Completer<void>();
    deletes.add(done);
    return done.future.then((_) => data.remove(key));
  }

  @override
  Future<void> clear() {
    if (!slowClear) {
      data.clear();
      return Future<void>.value();
    }
    final done = Completer<void>();
    clears.add(done);
    return done.future.then((_) => data.clear());
  }
}

final class _Settings extends Store<int> with Persist<int> {
  _Settings() : super(0);
  @override
  String get persistKey => 'sweep10.settings';
  @override
  Object? toJson(int s) => s;
  @override
  int fromJson(Object? j) => j! as int;
  void change(int v) => set(v);
}

Future<void> _turn() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(() => Lucia.storage = null);

  group('a failed clear does not undo a later clear', () {
    test('store: key clear fails after Lucia.clearPersisted succeeded',
        () async {
      final storage = _Slow();
      Lucia.storage = storage;
      final s = _Settings()..state;
      s.change(5);
      await _turn();
      expect(storage.data['sweep10.settings'], 5);
      s.change(6);
      storage.slowDelete = true;
      final keyClear = s.clearPersisted();
      await Lucia.clearPersisted();
      expect(storage.data, isEmpty);
      storage.deletes.single.completeError(StateError('disk'));
      await expectLater(keyClear, throwsStateError);
      await _turn();
      expect(storage.data, isEmpty);
    });

    test('ListCell: key clear fails after Lucia.clearPersisted succeeded',
        () async {
      final storage = _Slow();
      Lucia.storage = storage;
      final list = ListCell<int>.persisted('sweep10.list', initial: []);
      list.add(1);
      await _turn();
      expect(storage.data['sweep10.list'], isNotNull);
      list.add(2);
      storage.slowDelete = true;
      final keyClear = list.clearPersisted();
      await Lucia.clearPersisted();
      storage.deletes.single.completeError(StateError('disk'));
      await expectLater(keyClear, throwsStateError);
      await _turn();
      expect(storage.data, isEmpty);
    });

    test('Lucia.clearPersisted fails after a key clear succeeded', () async {
      final storage = _Slow();
      Lucia.storage = storage;
      final s = _Settings()..state;
      s.change(5);
      await _turn();
      s.change(6);
      storage.slowClear = true;
      final all = Lucia.clearPersisted();
      await s.clearPersisted();
      expect(storage.data, isEmpty);
      storage.clears.single.completeError(StateError('disk'));
      await expectLater(all, throwsStateError);
      await _turn();
      expect(storage.data, isEmpty);
    });

    test('both clears fail: the change is still written', () async {
      final storage = _Slow();
      Lucia.storage = storage;
      final s = _Settings()..state;
      s.change(5);
      await _turn();
      s.change(6);
      storage
        ..slowDelete = true
        ..slowClear = true;
      final keyClear = s.clearPersisted();
      final all = Lucia.clearPersisted();
      // The earlier clear fails first: the later one is still running.
      storage.deletes.single.completeError(StateError('disk'));
      await expectLater(keyClear, throwsStateError);
      await _turn();
      expect(storage.data['sweep10.settings'], 5);
      storage.clears.single.completeError(StateError('disk'));
      await expectLater(all, throwsStateError);
      await _turn();
      expect(storage.data['sweep10.settings'], 6);
    });

    test('both clears fail, the later one first', () async {
      final storage = _Slow();
      Lucia.storage = storage;
      final s = _Settings()..state;
      s.change(5);
      await _turn();
      s.change(6);
      storage
        ..slowDelete = true
        ..slowClear = true;
      final keyClear = s.clearPersisted();
      final all = Lucia.clearPersisted();
      storage.clears.single.completeError(StateError('disk'));
      await expectLater(all, throwsStateError);
      storage.deletes.single.completeError(StateError('disk'));
      await expectLater(keyClear, throwsStateError);
      await _turn();
      expect(storage.data['sweep10.settings'], 6);
    });

    test('a later clear that succeeds after the failure still wins',
        () async {
      final storage = _Slow();
      Lucia.storage = storage;
      final s = _Settings()..state;
      s.change(5);
      await _turn();
      s.change(6);
      storage
        ..slowDelete = true
        ..slowClear = true;
      final keyClear = s.clearPersisted();
      final all = Lucia.clearPersisted();
      storage.deletes.single.completeError(StateError('disk'));
      await expectLater(keyClear, throwsStateError);
      storage.clears.single.complete();
      await all;
      await _turn();
      expect(storage.data, isEmpty);
    });
  });

  group('FileStorage with a state file that is not UTF-8', () {
    late Directory dir;
    setUp(() async => dir = await Directory.systemTemp.createTemp('lucia'));
    tearDown(() => dir.delete(recursive: true));

    for (final sync in [false, true]) {
      test(sync ? 'openSync' : 'open', () async {
        final name = sync ? 'sync_state.json' : 'async_state.json';
        final path = '${dir.path}${Platform.pathSeparator}$name';
        File(path).writeAsBytesSync([0x7b, 0xff, 0xfe]);
        final storage = sync
            ? FileStorage.openSync(dir, fileName: name)
            : await FileStorage.open(dir, fileName: name);
        expect(storage.read('anything'), isNull);
        expect(File('$path.corrupt').readAsBytesSync(), [0x7b, 0xff, 0xfe]);
        await storage.write('k', 1);
        expect(File(path).readAsStringSync(), contains('"k"'));
      });
    }
  });
}
