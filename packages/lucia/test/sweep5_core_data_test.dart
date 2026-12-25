// Regression tests for the sweep-5 core / data fixes: clearPersisted right
// after a change is not undone by the save scheduled for that change, the
// transition log export / import reads an overridden `label` getter, and
// FileSink forgets the old size of a file deleted while no handle is open.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_log.dart';
import 'package:lucia/lucia.dart';

final class _Profile extends Store<String> with Persist<String> {
  _Profile() : super('');
  @override
  String get persistKey => 'sweep5.profile';
  @override
  Object? toJson(String s) => s;
  @override
  String fromJson(Object? j) => j as String;
}

final class _Counter extends Store<int> {
  _Counter(this.id) : super(0);
  final String id;
  @override
  String? get label => 'counter-$id';
  void inc() => set(state + 1);
}

Future<void> _turn() => Future<void>.delayed(Duration.zero);

void main() {
  group('clearPersisted drops saves scheduled before it', () {
    late MemoryStorage storage;
    setUp(() => Lucia.storage = storage = MemoryStorage());
    tearDown(() => Lucia.storage = null);

    test('Lucia.clearPersisted', () async {
      final p = _Profile()..set('x');
      await _turn();
      final list = ListCell<String>.persisted('sweep5.todos', initial: []);
      p.set('asha@example.com');
      list.add('secret');
      await Lucia.clearPersisted();
      await _turn();
      expect(storage.read('sweep5.profile'), isNull);
      expect(storage.read('sweep5.todos'), isNull);
      // The next change is saved again.
      p.set('b');
      list.add('c');
      await _turn();
      expect(storage.read('sweep5.profile'), 'b');
      expect(storage.read('sweep5.todos'), isNotNull);
    });

    test("a store's clearPersisted", () async {
      final p = _Profile()..set('x');
      await _turn();
      p.set('b');
      await p.clearPersisted();
      await _turn();
      expect(storage.read('sweep5.profile'), isNull);
      p.set('c');
      await _turn();
      expect(storage.read('sweep5.profile'), 'c');
    });

    test("a collection cell's clearPersisted", () async {
      final list = ListCell<String>.persisted('sweep5.list', initial: []);
      list.add('a');
      await _turn();
      list.add('b');
      await list.clearPersisted();
      await _turn();
      expect(storage.read('sweep5.list'), isNull);
      list.add('c');
      await _turn();
      expect(storage.read('sweep5.list'), isNotNull);
    });

    test('a change after the clear in the same turn is still saved', () async {
      final p = _Profile()..set('x');
      await _turn();
      p.set('before');
      final cleared = p.clearPersisted();
      p.set('after');
      await cleared;
      await _turn();
      expect(storage.read('sweep5.profile'), 'after');
    });

    test('clearing one key keeps the save of another', () async {
      final p = _Profile()..set('x');
      final list = ListCell<String>.persisted('sweep5.other', initial: []);
      await _turn();
      p.set('kept');
      list.add('gone');
      await list.clearPersisted();
      await _turn();
      expect(storage.read('sweep5.profile'), 'kept');
      expect(storage.read('sweep5.other'), isNull);
    });
  });

  test('TransitionLog export / import uses an overridden label', () {
    final log = Lucia.log = TransitionLog();
    addTearDown(() => Lucia.log = null);
    _Counter('a');
    final b = _Counter('b');
    b
      ..inc()
      ..inc();
    final json = jsonDecode(jsonEncode(log.toJson())) as List<Object?>;
    expect((json.first as Map)['label'], 'counter-b');
    Lucia.log = null;
    final a2 = _Counter('a'), b2 = _Counter('b');
    final imported = TransitionLog.fromJson(json, stores: [a2, b2]);
    expect(imported.entries, hasLength(2));
    for (final e in imported.entries) {
      expect((e.store as _Counter).id, 'b');
    }
  });

  test('FileSink forgets the size of a file deleted before the first write',
      () async {
    final dir = Directory.systemTemp.createTempSync('lucia_sweep5_log');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/lucia.log').writeAsStringSync('x' * 600);
    final sink = FileSink(dir, maxBytes: 1000, keep: 2);
    for (final f in sink.files) {
      f.deleteSync();
    }
    final record = LogRecord(LogLevel.info, 'y' * 100);
    final size = utf8.encode('$record\n').length;
    for (var i = 0; i < 6; i++) {
      sink.write(record);
    }
    await sink.close();
    expect(sink.files, hasLength(1));
    expect(sink.files.single.lengthSync(), 6 * size);

    // Deleted after close(): the next file starts from zero too.
    sink.files.single.deleteSync();
    sink.write(record);
    await sink.close();
    expect(sink.files.single.lengthSync(), size);
  });
}
