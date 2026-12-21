// Persistence, undo, cipher storage and interceptor fixes (review of
// 2026-12-19). Each test failed before its fix.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

/// Not a cipher: a marker that `decrypt` checks, enough to tell sealed
/// text from plain text in tests.
final class _MarkCipher implements StorageCipher {
  const _MarkCipher([this.mark = 'X']);
  final String mark;
  @override
  String encrypt(String plain) => '$mark$plain';
  @override
  String decrypt(String sealed) {
    if (!sealed.startsWith(mark)) throw const FormatException('bad key');
    return sealed.substring(mark.length);
  }
}

class _Editor extends Store<int> with Undo<int> {
  _Editor() : super(0);
  final gate = Completer<void>();
  void put(int v) => action('put', () => set(v));
  Future<void> undoLater() => action('undoLater', () async {
    await gate.future;
    undo();
  }, concurrency: Concurrency.restartable);
}

class _Words extends Store<String> with Undo<String>, StoreHooks<String> {
  _Words() : super('');
  void put(String v) => action('put', () => set(v));
  @override
  bool equals(String previous, String next) =>
      previous.toLowerCase() == next.toLowerCase();
  @override
  bool keepInHistory(String state) => state != 'skip';
}

void main() {
  setUp(() => Lucia.storage = MemoryStorage());

  group('Undo mixin', () {
    test('undo from a cancelled run leaves the history alone', () async {
      final e = _Editor()
        ..put(1)
        ..put(2);
      final first = e.undoLater();
      final second = e.undoLater(); // cancels the first
      e.gate.complete();
      await first;
      await second;
      expect(e.state, 1);
      expect(e.canUndo, isTrue);
      e.undo();
      expect(e.state, 0);
    });

    test('undo to a state equal by equals does not keep it for redo', () {
      final w = _Words()
        ..put('a')
        ..put('skip')
        ..put('A');
      w.undo(); // 'a' equals 'A': nothing to show
      expect(w.state, 'A');
      expect(w.canRedo, isFalse);
      w.undo();
      expect(w.state, '');
    });
  });

  test(
    'PersistedAsyncCell saves fresh data when a reload starts at once',
    () async {
      final p = PersistedAsyncCell<int>('n');
      var reloaded = false;
      p.addListener(() {
        if (p.peek is AsyncData<int> && !reloaded) {
          reloaded = true;
          unawaited(p.load(() => Completer<int>().future));
        }
      });
      await p.load(() async => 5);
      await Future<void>.delayed(Duration.zero);
      expect(Lucia.storage!.read('n'), 5);
    },
  );

  group('collection undo inside batch', () {
    test('undo twice inside one batch', () {
      final l = ListCell<String>.undoable(initial: ['a']);
      l.add('b');
      l.add('c');
      batch(() {
        l.undo();
        l.undo();
      });
      expect(l.toList(), ['a']);
      expect(l.canUndo, isFalse);
      l.redo();
      expect(l.toList(), ['a', 'b']);
    });

    test('undo inside a batch keeps redo', () {
      final l = ListCell<String>.undoable(initial: ['a']);
      l.add('b');
      batch(l.undo);
      expect(l.toList(), ['a']);
      expect(l.canRedo, isTrue);
      l.redo();
      expect(l.toList(), ['a', 'b']);
    });

    test('change then undo in one batch undoes that change', () {
      final l = ListCell<String>.undoable(initial: ['a']);
      l.add('b');
      batch(() {
        l.add('x');
        l.undo();
      });
      expect(l.toList(), ['a', 'b']);
      l.undo();
      expect(l.toList(), ['a']);
    });

    test('a batch is one step; two batches are two', () {
      final s = SetCell<int>.undoable();
      batch(() {
        s.add(1);
        s.add(2);
      });
      batch(() => s.add(3));
      s.undo();
      expect(s.toSet(), {1, 2});
      s.undo();
      expect(s.toSet(), isEmpty);
      expect(s.canUndo, isFalse);
    });

    test('a batch that changes nothing in the end is no step', () {
      final m = MapCell<String, int>.undoable();
      m['a'] = 1;
      batch(() {
        m['b'] = 2;
        m.remove('b');
      });
      m.undo();
      expect(m.peek, isEmpty);
    });
  });

  group('persisted collections', () {
    test('a change just before dispose is saved', () async {
      final l = ListCell<int>.persisted('k');
      l.add(1);
      l.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(Lucia.storage!.read('k'), [1]);
    });

    test('StoreRef autoDispose disposes a persisted, undoable cell', () async {
      final ref = StoreRef(
        () => ListCell<int>.persisted('k2', undo: true),
        autoDispose: true,
      );
      final c = ref.instance;
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.isDisposed, isTrue);
    });

    test('a batch of changes is saved once, with the last contents', () async {
      final storage = _CountingStorage();
      Lucia.storage = storage;
      final m = MapCell<String, int>.persisted('m');
      batch(() {
        m['a'] = 1;
        m['b'] = 2;
      });
      m['c'] = 3;
      await Future<void>.delayed(Duration.zero);
      expect(storage.writes, 1);
      expect(storage.read("m"), {'a': 1, 'b': 2, 'c': 3});
    });
  });

  test('interceptors see a whole-collection set and update', () {
    final seen = <Object?>[];
    final d = Lucia.addInterceptor((store, previous, next) {
      seen.add(next);
      return next is List<int> ? [...next, 0] : next;
    });
    addTearDown(d.dispose);
    final l = ListCell<int>();
    l.set([1]);
    expect(l.toList(), [1, 0]);
    l.update((s) => [...s, 2]);
    expect(seen, hasLength(2));
    expect(l.toList(), [1, 0, 2, 0]);
  });

  group('CipherStorage', () {
    test('acceptPlain keeps a plain String value', () async {
      final inner = MemoryStorage();
      await inner.write('name', 'ana');
      final cs = CipherStorage(
        inner: inner,
        cipher: const _MarkCipher(),
        acceptPlain: true,
      );
      expect(cs.read('name'), 'ana');
    });

    test('a value from another key is never read as plain', () async {
      final inner = MemoryStorage();
      final writer = CipherStorage(inner: inner, cipher: const _MarkCipher());
      await writer.write('name', 'ana');
      expect(writer.read('name'), 'ana');
      final errors = <String>[];
      final reader = CipherStorage(
        inner: inner,
        cipher: const _MarkCipher('Y'),
        acceptPlain: true,
        onError: (key, _) => errors.add(key),
      );
      expect(reader.read('name'), isNull);
      expect(errors, ['name']);
    });

    test('values written by the earlier format are still read', () async {
      final inner = MemoryStorage();
      // The earlier format: the sealed text alone, no marker.
      await inner.write('n', 'X{"k":"n","v":5}');
      final cs = CipherStorage(inner: inner, cipher: const _MarkCipher());
      expect(cs.read('n'), 5);
      final plain = CipherStorage(
        inner: inner,
        cipher: const _MarkCipher(),
        acceptPlain: true,
      );
      expect(plain.read('n'), 5);
    });
  });
}

final class _CountingStorage implements LuciaStorage {
  final Map<String, Object?> _data = {};
  int writes = 0;
  @override
  Object? read(String key) => _data[key];
  @override
  Future<void> write(String key, Object? value) {
    writes++;
    _data[key] = value;
    return Future<void>.value();
  }

  @override
  Future<void> delete(String key) {
    _data.remove(key);
    return Future<void>.value();
  }
}
