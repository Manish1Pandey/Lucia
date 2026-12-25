import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_log.dart';
import 'package:lucia/lucia.dart';

class _SelfRemoving extends LogSink {
  _SelfRemoving(this.logger);
  final Logger logger;
  int lines = 0;

  @override
  void write(LogRecord record) {
    lines++;
    logger.sinks.remove(this);
  }
}

class _Adding extends LogSink {
  _Adding(this.logger);
  final Logger logger;

  @override
  void write(LogRecord record) => logger.sinks.add(MemorySink());
}

class _BadDispose implements Disposable {
  @override
  void dispose() => throw StateError('bad dispose');
}

void main() {
  tearDown(() {
    Lucia.log = null;
    Lucia.storage = null;
  });

  group('refused removals throw instead of returning a kept element', () {
    test('ListCell.removeLast / removeAt during time travel', () {
      final log = Lucia.log = TransitionLog();
      final list = ListCell<int>([]);
      list.addAll([1, 2]);
      list.add(3);
      log.jumpTo(0);
      expect(list.length, 2);
      expect(list.removeLast, throwsStateError);
      expect(() => list.removeAt(0), throwsStateError);
      expect(list.length, 2);
      // A drain loop ends (with the error) instead of spinning.
      var spins = 0;
      expect(() {
        while (list.isNotEmpty && spins < 100) {
          spins++;
          list.removeLast();
        }
      }, throwsStateError);
      expect(spins, 1);
      log.resume();
      expect(list.removeLast(), 3);
    });

    test('ItemsCell.removeLast / removeAt during time travel', () {
      final log = Lucia.log = TransitionLog();
      final items = ItemsCell<int>();
      items.add(1);
      items.add(2);
      log.jumpTo(0);
      expect(items.removeLast, throwsStateError);
      expect(() => items.removeAt(0), throwsStateError);
      expect(items.length, 1);
      log.resume();
      expect(items.removeLast(), 2);
    });
  });

  test('TransitionLog.fromJson imports ListCell, MapCell and Cell<List/Map> '
      'entries', () {
    final list = ListCell<int>([]);
    final map = MapCell<String, int>({});
    final cell = Cell(0, label: 'n');
    final listCell = Cell<List<int>>(const [], label: 'li');
    final mapCell = Cell<Map<String, int>>(const {}, label: 'ma');
    Lucia.log = TransitionLog();
    list.add(1);
    map['a'] = 1;
    cell.set(5);
    listCell.set([7, 8]);
    mapCell.set({'b': 2});
    final exported =
        jsonDecode(jsonEncode(Lucia.log!.toJson())) as List<Object?>;
    Lucia.log = null;
    final log = TransitionLog.fromJson(
      exported,
      stores: [list, map, cell, listCell, mapCell],
    );
    expect(log.length, 5);
    expect(log.entries[0].next, [1]);
    expect(log.entries[1].next, {'a': 1});
    expect(log.entries[3].next, isA<List<int>>());
    expect(log.entries[4].next, isA<Map<String, int>>());
    // Replaying puts typed values back.
    Lucia.log = log;
    log.jumpTo(0);
    expect(list.peek, [1]);
    log.jumpTo(4);
    expect(mapCell.peek, {'b': 2});
    log.resume();
  });

  test('TransitionLog.fromJson still skips values of the wrong type', () {
    final list = ListCell<int>([]);
    final json = [
      {
        'seq': 0,
        'store': 'ListCell<int>',
        'method': 'add',
        'previous': <Object?>[],
        'next': ['x'],
      },
    ];
    expect(TransitionLog.fromJson(json, stores: [list]).length, 0);
  });

  test('FileSink keeps writing after the app deletes its files', () {
    final dir = Directory.systemTemp.createTempSync('lucia_filesink_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final keep in [3, 0]) {
      final sub = Directory('${dir.path}/k$keep');
      final sink = FileSink(sub, maxBytes: 200, keep: keep);
      sink.write(LogRecord(LogLevel.info, 'first line'));
      for (final f in sink.files) {
        f.deleteSync();
      }
      for (var i = 0; i < 20; i++) {
        sink.write(LogRecord(LogLevel.info, 'line $i ' * 3));
      }
      expect(sink.files, isNotEmpty, reason: 'keep $keep');
      sink.close();
    }
  });

  test('a sink adding or removing sinks does not break log()', () {
    final logger = Logger();
    final mem = MemorySink();
    final self = _SelfRemoving(logger);
    logger.sinks
      ..add(self)
      ..add(mem);
    logger.i('hello');
    expect(self.lines, 1);
    expect(mem.records, hasLength(1));
    expect(logger.sinks, [mem]);

    final adding = Logger();
    final mem2 = MemorySink();
    adding.sinks
      ..add(_Adding(adding))
      ..add(mem2);
    adding.i('one');
    expect(mem2.records, hasLength(1));
  });

  test('BatchSink retries a failed batch on its interval', () async {
    var calls = 0;
    final sent = <String>[];
    final sink = BatchSink(
      send: (batch) async {
        calls++;
        if (calls == 1) throw StateError('down');
        sent.addAll([for (final r in batch) r.message]);
      },
      interval: const Duration(milliseconds: 20),
    );
    sink.write(LogRecord(LogLevel.info, 'x'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(calls, 2);
    expect(sent, ['x']);
    expect(sink.waiting, 0);
    await sink.close();
  });

  test('BatchSink written after a failed close still sends on its '
      'interval', () async {
    var fail = true;
    final sent = <String>[];
    final sink = BatchSink(
      send: (batch) async {
        if (fail) throw StateError('down');
        sent.addAll([for (final r in batch) r.message]);
      },
      interval: const Duration(milliseconds: 20),
    );
    sink.write(LogRecord(LogLevel.info, 'a'));
    await sink.close();
    expect(sink.waiting, 1);
    fail = false;
    sink.write(LogRecord(LogLevel.info, 'b'));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(sent, ['a', 'b']);
  });

  test('StoreRef.resetAll resets every ref and family even when a dispose '
      'throws', () {
    final a = StoreRef(_BadDispose.new);
    final b = StoreRef(() => Cell(1));
    final fam = StoreRef.family<int, Object>(
      (k) => k == 1 ? _BadDispose() : Cell(k),
    );
    a.instance;
    b.instance;
    fam(1).instance;
    fam(2).instance;
    expect(StoreRef.resetAll, throwsStateError);
    expect(b.hasInstance, isFalse);
    expect(fam(2).hasInstance, isFalse);
    expect(StoreRef.resetAll, returnsNormally);
  });

  test('PersistedAsyncCell.isFromCache is false after fresh data equal to '
      'the cached value', () async {
    Lucia.storage = MemoryStorage();
    await Lucia.storage!.write('n_round3', 5);
    final c = PersistedAsyncCell<int>('n_round3');
    expect(c.isFromCache, isTrue);
    await c.load(() async => 5);
    // Nobody reads isFromCache while the fresh AsyncData shows.
    final next = c.load(() async {
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return 6;
    });
    expect(c.state, isA<AsyncLoading<int>>());
    expect(c.isFromCache, isFalse);
    await next;
  });
}
