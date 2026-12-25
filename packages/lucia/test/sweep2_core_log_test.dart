// Round-2 sweep fixes: errors reported once through task + action/update,
// TransitionLog import of PersistedAsyncCell and nullable list cells, and
// FileSink after the app deletes its files.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_log.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class _TaskStore extends Store<int> {
  _TaskStore() : super(0);

  Future<void> ta() => restartable(ta, () async {
    action('inTask', () => throw StateError('x'));
  });

  Future<void> tu() => restartable(tu, () async {
    update((_) => throw StateError('u'));
  });

  Future<void> plain() => restartable(plain, () async {
    throw StateError('p');
  });

  void updateAroundAction() =>
      update((s) => action('inner', () => throw StateError('i')));
}

List<Object?> _roundTrip(TransitionLog log) =>
    jsonDecode(jsonEncode(log.toJson())) as List<Object?>;

void main() {
  group('an error is reported once through several layers', () {
    late RecordingObserver observer;
    setUp(() {
      observer = RecordingObserver();
      Lucia.observer = observer;
      Lucia.captureMethodNames = true;
    });
    tearDown(() => Lucia.observer = null);

    test('task + action', () async {
      final s = _TaskStore();
      await expectLater(s.ta(), throwsStateError);
      expect(observer.errors, hasLength(1));
      expect(observer.errors.single.$1, 'inTask');
    });

    test('task + update', () async {
      final s = _TaskStore();
      await expectLater(s.tu(), throwsStateError);
      expect(observer.errors, hasLength(1));
    });

    test('update + action', () {
      final s = _TaskStore();
      expect(s.updateAroundAction, throwsStateError);
      expect(observer.errors, hasLength(1));
      expect(observer.errors.single.$1, 'inner');
    });

    test('a plain task error is still reported', () async {
      final s = _TaskStore();
      await expectLater(s.plain(), throwsStateError);
      expect(observer.errors, hasLength(1));
    });
  });

  group('TransitionLog.fromJson with a PersistedAsyncCell', () {
    setUp(() => Lucia.storage = MemoryStorage());
    tearDown(() {
      Lucia.log = null;
      Lucia.storage = null;
    });

    test('import does not change the live isFromCache', () async {
      final log = Lucia.log = TransitionLog();
      final c = PersistedAsyncCell<int>('sweep2.n');
      await c.load(() => 5);
      final json = _roundTrip(log);
      final pending = Completer<int>();
      unawaited(c.load(() => pending.future));
      await flush();
      expect(c.state, isA<AsyncLoading<int>>());
      expect(c.isFromCache, isFalse);
      final imported = TransitionLog.fromJson(json, stores: [c]);
      expect(imported.length, greaterThan(0));
      expect(c.isFromCache, isFalse);
      pending.complete(6);
      await flush();
      Lucia.log = null;
      c.dispose();
    });

    test(
      'loading states come back as loading, fresh data not cached',
      () async {
        final log = Lucia.log = TransitionLog();
        final c = PersistedAsyncCell<String>('sweep2.k');
        await c.load(() => 'fresh');
        final json = _roundTrip(log);
        final imported = TransitionLog.fromJson(json, stores: [c]);
        expect(imported.length, log.length);
        for (final e in imported.entries) {
          for (final v in [e.previous, e.next]) {
            if (v is AsyncData<String>) {
              expect(v.value, isNot(startsWith('Async')));
            }
          }
        }
        final last = imported.entries.last;
        expect(last.previous, isA<AsyncLoading<String>>());
        expect(last.next, isA<AsyncData<String>>());
        final data = last.next! as AsyncData<String>;
        expect(data.value, 'fresh');
        expect(data.fromCache, isFalse);
        Lucia.log = null;
        c.dispose();
      },
    );

    test('an error state comes back as an error', () async {
      final log = Lucia.log = TransitionLog();
      final c = PersistedAsyncCell<int>('sweep2.e');
      await c.load(() => 1);
      await c.load(() => throw StateError('down'));
      final json = _roundTrip(log);
      final imported = TransitionLog.fromJson(json, stores: [c]);
      expect(imported.length, log.length);
      final last = imported.entries.last.next;
      expect(last, isA<AsyncError<int>>());
      expect((last! as AsyncError<int>).previousData, 1);
      expect('${(last as AsyncError<int>).error}', contains('down'));
      Lucia.log = null;
      c.dispose();
    });
  });

  test('TransitionLog.fromJson keeps entries of a null list cell', () {
    final log = Lucia.log = TransitionLog();
    final c = Cell<List<int>?>(null);
    c.set([1, 2]);
    c.set(null);
    final json = _roundTrip(log);
    Lucia.log = null;
    final imported = TransitionLog.fromJson(json, stores: [c]);
    expect(imported.length, 2);
    expect(imported.entries.first.next, [1, 2]);
    expect(imported.entries.first.next, isA<List<int>>());
  });

  test('FileSink writes to a new file after the files were deleted', () async {
    final dir = Directory.systemTemp.createTempSync('sweep2_sink');
    addTearDown(() => dir.deleteSync(recursive: true));
    final logger = Logger(sinks: []);
    final sink = FileSink(dir);
    logger.sinks.add(sink);
    logger.i('one');
    await sink.flush();
    for (final f in sink.files) {
      f.deleteSync();
    }
    expect(sink.files, isEmpty);
    logger.i('two');
    await sink.flush();
    expect(sink.files, hasLength(1));
    final text = sink.files.single.readAsStringSync();
    expect(text, contains('two'));
    expect(text, isNot(contains('one')));
    await sink.close();
  });
}
