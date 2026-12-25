import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugReplaceState;
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

class _Failing extends Store<int> {
  _Failing() : super(0);
  void fail(Object error) => action('fail', () => throw error);
}

void main() {
  tearDown(() {
    Lucia.log = null;
    Lucia.observer = null;
    Lucia.crashes = null;
    Lucia.storage = null;
  });

  group('ListCell undo during time travel', () {
    test('undo while traveling does nothing and keeps history intact', () {
      final log = Lucia.log = TransitionLog();
      final cell = ListCell<String>.undoable();
      cell.add('a');
      cell.add('b');
      cell.add('c');
      log.jumpTo(0);
      expect(cell.peek, ['a']);
      expect(cell.undo, returnsNormally);
      expect(cell.redo, returnsNormally);
      expect(cell.peek, ['a']);
      log.resume();
      expect(cell.peek, ['a', 'b', 'c']);
      expect(cell.canUndo, isTrue);
      expect(cell.canRedo, isFalse);
      cell.undo();
      expect(cell.peek, ['a', 'b']);
      cell.undo();
      expect(cell.peek, ['a']);
      cell.redo();
      expect(cell.peek, ['a', 'b']);
    });

    test('debugReplaceState with other contents drops the stale history', () {
      final cell = ListCell<String>.undoable();
      cell.add('a');
      cell.add('b');
      cell.add('c');
      debugReplaceState(cell, <String>['x']);
      expect(cell.undo, returnsNormally);
      expect(cell.peek, ['x']);
      expect(cell.canUndo, isFalse);
      cell.add('y');
      cell.undo();
      expect(cell.peek, ['x']);
    });
  });

  test('the same String/num error thrown again is reported again', () {
    final observer = RecordingObserver();
    Lucia.observer = observer;
    var crashes = 0;
    Lucia.crashes = CrashReporter.callback((_) => crashes++);
    final store = _Failing();
    for (final Object error in [
      'Network down',
      'Network down',
      42,
      42,
      StateError('x'),
      StateError('x'),
    ]) {
      expect(() => store.fail(error), throwsA(anything));
    }
    expect(observer.errors.length, 6);
    expect(crashes, 6);
  });

  test('clearHistory notifies readers of canUndo / canRedo', () {
    final cell = ListCell<int>.undoable();
    cell.add(1);
    cell.add(2);
    cell.undo();
    final undo = Derived(() => cell.canUndo);
    final redo = Derived(() => cell.canRedo);
    final seen = <String>[];
    undo.addListener(() => seen.add('undo ${undo.state}'));
    redo.addListener(() => seen.add('redo ${redo.state}'));
    expect(undo.state, isTrue);
    expect(redo.state, isTrue);
    cell.clearHistory();
    expect(undo.state, isFalse);
    expect(redo.state, isFalse);
    expect(seen, containsAll(['undo false', 'redo false']));
    // Nothing to clear: no notification.
    seen.clear();
    cell.clearHistory();
    expect(seen, isEmpty);
  });

  test(
    'a change saved in the same turn as jumpTo saves the live contents',
    () async {
      final storage = MemoryStorage();
      Lucia.storage = storage;
      final log = Lucia.log = TransitionLog();
      final cell = ListCell<int>.persisted('sweep_data_travel');
      cell.add(1);
      await flush();
      expect(storage.read('sweep_data_travel'), [1]);
      cell.add(2);
      log.jumpTo(0); // same turn as the change
      await flush();
      log.resume();
      await flush();
      expect(cell.peek, [1, 2]);
      expect(storage.read('sweep_data_travel'), [1, 2]);
    },
  );

  test(
    'ListCell.first= / last= on an empty list throw StateError like List',
    () {
      expect(() => <int>[].first = 1, throwsStateError);
      expect(() => ListCell<int>().first = 1, throwsStateError);
      expect(() => <int>[].last = 1, throwsStateError);
      expect(() => ListCell<int>().last = 1, throwsStateError);
      final cell = ListCell<int>([1, 2]);
      cell.first = 5;
      cell.last = 6;
      expect(cell, [5, 6]);
    },
  );

  test('onChange reports the index the call used next to equal elements', () {
    final cell = ListCell<String>(['milk', 'milk', 'eggs']);
    final seen = <ListChange<String>>[];
    cell.onChange(seen.add);
    cell.removeAt(0);
    cell.insert(0, 'milk');
    cell.insertAll(1, ['milk']);
    cell.remove('milk');
    cell.removeRange(0, 1);
    expect([for (final c in seen) c.index], [0, 0, 1, 0, 0]);
    expect(seen[0].removed, ['milk']);
    expect(seen[1].added, ['milk']);
    expect(cell.peek, ['milk', 'eggs']);
    // Changes without a known position still use the diff.
    seen.clear();
    cell[1] = 'tea';
    expect(seen.single.index, 1);
    expect(seen.single.removed, ['eggs']);
    expect(seen.single.added, ['tea']);
  });

  group(r'a saved map with a $lucia entry', () {
    test('MapCell restores it', () async {
      final storage = MemoryStorage();
      Lucia.storage = storage;
      final m = MapCell<String, int>.persisted('sweep_data_map');
      m[r'$lucia'] = 1;
      m['x'] = 2;
      await flush();
      final errors = <Object>[];
      final observer = RecordingObserver();
      Lucia.observer = observer;
      final again = MapCell<String, int>.persisted('sweep_data_map');
      errors.addAll([for (final e in observer.errors) e.$2]);
      expect(errors, isEmpty);
      expect(again.peek, {r'$lucia': 1, 'x': 2});
    });

    test('an older bare save without data is read as plain data', () {
      final storage = MemoryStorage();
      Lucia.storage = storage;
      storage.write('sweep_data_old', {r'$lucia': 1, 'x': 2});
      final again = MapCell<String, int>.persisted('sweep_data_old');
      expect(again.peek, {r'$lucia': 1, 'x': 2});
    });
  });
}
