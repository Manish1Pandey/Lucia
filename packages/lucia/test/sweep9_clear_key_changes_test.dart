// Regression tests: a store's or collection cell's clearPersisted whose
// delete fails keeps the save scheduled before it, and a change listener
// that changes its own cell does not give later listeners out-of-order or
// doubled change records.

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

/// A storage whose delete fails (a locked file, an IndexedDB error).
final class _NoDelete implements LuciaStorage {
  final values = <String, Object?>{};
  @override
  Object? read(String key) => values[key];
  @override
  Future<void> write(String key, Object? value) async => values[key] = value;
  @override
  Future<void> delete(String key) => Future<void>.error(StateError('locked'));
}

final class _Profile extends Store<String> with Persist<String> {
  _Profile() : super('');
  @override
  String get persistKey => 'sweep9.profile';
  @override
  Object? toJson(String s) => s;
  @override
  String fromJson(Object? j) => j as String;
}

Future<void> _turn() => Future<void>.delayed(Duration.zero);

void main() {
  tearDown(() => Lucia.storage = null);

  group('a failed per-key clearPersisted keeps the scheduled save', () {
    test('Persist store', () async {
      final storage = _NoDelete();
      Lucia.storage = storage;
      final p = _Profile();
      p.state;
      p.set('old');
      await _turn();
      expect(storage.read('sweep9.profile'), 'old');
      p.set('new');
      await expectLater(p.clearPersisted(), throwsStateError);
      await _turn();
      expect(storage.read('sweep9.profile'), 'new');
    });

    test('ListCell.persisted', () async {
      final storage = _NoDelete();
      Lucia.storage = storage;
      final list = ListCell<String>.persisted('sweep9.list', initial: []);
      list.add('a');
      await _turn();
      list.add('b');
      await expectLater(list.clearPersisted(), throwsStateError);
      await _turn();
      expect(ListCell<String>.persisted('sweep9.list', initial: []), [
        'a',
        'b',
      ]);
    });

    test('SetCell.persisted and MapCell.persisted', () async {
      final storage = _NoDelete();
      Lucia.storage = storage;
      final set = SetCell<String>.persisted(
        'sweep9.set',
        fromJson: (j) => j as String,
      );
      final map = MapCell<String, int>.persisted(
        'sweep9.map',
        fromJson: (j) => j as int,
      );
      set.add('a');
      map['a'] = 1;
      await _turn();
      set.add('b');
      map['b'] = 2;
      await expectLater(set.clearPersisted(), throwsStateError);
      await expectLater(map.clearPersisted(), throwsStateError);
      await _turn();
      expect(
        SetCell<String>.persisted('sweep9.set', fromJson: (j) => j as String),
        {'a', 'b'},
      );
      expect(
        MapCell<String, int>.persisted('sweep9.map', fromJson: (j) => j as int),
        {'a': 1, 'b': 2},
      );
    });

    test('a successful clear still drops the save', () async {
      Lucia.storage = MemoryStorage();
      final p = _Profile();
      p.state;
      p.set('old');
      await _turn();
      p.set('new');
      await p.clearPersisted();
      await _turn();
      expect(Lucia.storage!.read('sweep9.profile'), isNull);
    });
  });

  group('a listener that changes its own cell', () {
    test('ListCell records replay in order', () {
      final list = ListCell<int>([0, 1, 2]);
      final model = [0, 1, 2];
      list.onChange((c) {
        if (list.length > 3) list.removeAt(0);
      });
      list.onChange((c) {
        model.replaceRange(c.index, c.index + c.removed.length, c.added);
      });
      list.add(3);
      expect(list, [1, 2, 3]);
      expect(model, [1, 2, 3]);
      list.add(4);
      expect(model, list.toList());
    });

    test('listeners before the changing one get both changes', () {
      final list = ListCell<int>([0, 1, 2]);
      final model = [0, 1, 2];
      list.onChange((c) {
        model.replaceRange(c.index, c.index + c.removed.length, c.added);
      });
      list.onChange((c) {
        if (list.length > 3) list.removeAt(0);
      });
      list.add(3);
      expect(model, [1, 2, 3]);
    });

    test('SetCell does not report the nested change twice', () {
      final set = SetCell<String>({});
      final added = <String>[];
      set.onChange((c) {
        if (set.contains('A')) {
          set.remove('A');
          set.add('a');
        }
      });
      set.onChange((c) => added.addAll(c.added));
      set.add('A');
      expect(set, {'a'});
      expect(added, ['a']);
    });

    test('MapCell does not report the nested change twice', () {
      final map = MapCell<String, int>({});
      final changes = <MapChange<String, int>>[];
      map.onChange((c) {
        if ((map['n'] ?? 0) > 9) map['n'] = 9;
      });
      map.onChange(changes.add);
      map['n'] = 12;
      expect(map['n'], 9);
      expect(changes.length, 1);
      expect(changes.single.added, {'n': 9});
    });
  });
}
