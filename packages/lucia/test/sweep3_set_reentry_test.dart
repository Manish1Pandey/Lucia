import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class _Saver extends Store<int> {
  _Saver() : super(0);
  Future<void> save(Future<void> Function() body) =>
      restartable(save, body);
}

Future<void> _flush() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  group('AsyncCell.set keeps a load its own listener starts', () {
    test('listener reloads on error: the reload lands', () async {
      var fetches = 0;
      final cell = AsyncCell<int>.data(0);
      addTearDown(cell.dispose);
      await cell.load(() => ++fetches);
      expect(cell.peek, const AsyncData<int>(1));
      cell.addListener(() {
        if (cell.peek is AsyncError<int>) cell.reload();
      });
      cell.set(AsyncError<int>(StateError('x'), StackTrace.empty));
      await _flush();
      expect(fetches, 2);
      expect(cell.peek, const AsyncData<int>(2));
    });

    test('listener starts loadDebounced: it runs', () async {
      final cell = AsyncCell<int>.data(0);
      addTearDown(cell.dispose);
      var started = false;
      cell.addListener(() {
        if (!started && cell.peek is AsyncError<int>) {
          started = true;
          cell.loadDebounced(const Duration(milliseconds: 1), () => 7);
        }
      });
      cell.set(AsyncError<int>(StateError('x'), StackTrace.empty));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cell.peek, const AsyncData<int>(7));
    });

    test('a load running before set is still dropped', () async {
      final c = Completer<int>();
      final cell = AsyncCell<int>.data(0);
      addTearDown(cell.dispose);
      unawaited(cell.load(() => c.future));
      cell.set(const AsyncData<int>(5));
      c.complete(9);
      await _flush();
      expect(cell.peek, const AsyncData<int>(5));
    });
  });

  group('QueryCell.setData from a cancelled run', () {
    test('CachedQuery.setData does not cancel the running fetch', () async {
      final first = Completer<String>();
      var calls = 0;
      final q = CachedQuery<int, String>((k) {
        calls++;
        return first.future;
      });
      addTearDown(q.dispose);
      final cell = q[1];
      expect(cell.isFetching, isTrue);
      final saver = _Saver();
      addTearDown(saver.dispose);
      final gate = Completer<void>();
      unawaited(
        saver.save(() async {
          await gate.future;
          q.setData(1, 'stale-save');
        }),
      );
      unawaited(saver.save(() async {})); // cancels the first run
      gate.complete();
      await _flush();
      expect(cell.isFetching, isTrue);
      first.complete('server');
      await _flush();
      expect(cell.peek, const AsyncData<String>('server'));
      expect(cell.isFetching, isFalse);
      expect(calls, 1);
    });

    test('QueryCell.setData does not cancel the running fetch', () async {
      final first = Completer<String>();
      var calls = 0;
      final q = CachedQuery<int, String>((k) {
        calls++;
        return first.future;
      });
      addTearDown(q.dispose);
      final cell = q[1];
      expect(cell.isFetching, isTrue);
      final saver = _Saver();
      addTearDown(saver.dispose);
      final gate = Completer<void>();
      unawaited(
        saver.save(() async {
          await gate.future;
          cell.setData('stale-save');
        }),
      );
      unawaited(saver.save(() async {})); // cancels the first run
      gate.complete();
      await _flush();
      expect(cell.isFetching, isTrue);
      first.complete('server');
      await _flush();
      expect(cell.peek, const AsyncData<String>('server'));
      expect(cell.isFetching, isFalse);
      expect(calls, 1);
    });

    test('updateAll and cell.setData are refused too', () async {
      var n = 0;
      final q = CachedQuery<int, String>((k) async => 'v${++n}');
      addTearDown(q.dispose);
      await q.fetch(1);
      expect(q.dataOf(1), 'v1');
      final saver = _Saver();
      addTearDown(saver.dispose);
      final gate = Completer<void>();
      unawaited(
        saver.save(() async {
          await gate.future;
          q.updateAll((k, d) => 'stale');
          q[1].setData('stale');
          q.setData(2, 'stale');
        }),
      );
      unawaited(saver.save(() async {}));
      gate.complete();
      await _flush();
      expect(q.dataOf(1), 'v1');
      expect(q.dataOf(2), isNull);
    });
  });
}
