// Regression tests for sweep 8 (async/time): setData with an equal value
// marks the data fresh, a stream whose listen() throws ends in AsyncError,
// and cancelPending keeps a Store.throttled window open.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class _Saver extends Store<int> {
  _Saver() : super(0);
  int runs = 0;
  Future<void> save() =>
      throttled(save, const Duration(milliseconds: 300), () => runs++);
  void cancel() => cancelPending(save);
  Future<void> later() =>
      debounced(save, const Duration(milliseconds: 50), () => runs += 10);
}

void main() {
  late RecordingObserver observer;
  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() => Lucia.observer = null);

  test(
    'setData with an equal value marks stale data fresh, no notify',
    () async {
      var fetches = 0;
      final query = CachedQuery<int, String>((key) async {
        fetches++;
        return 'server';
      }, staleAfter: null);
      query.setData(1, 'v');
      final cell = query[1];
      expect(cell.isStale, isFalse);
      await query.invalidate();
      expect(cell.isStale, isTrue);
      expect(fetches, 0);
      var notified = 0;
      void listener() => notified++;
      // The first reader schedules a fetch of stale data in a microtask;
      // the equal setData before it runs confirms the data instead.
      cell.addListener(listener);
      query.setData(1, 'v');
      expect(cell.isStale, isFalse);
      expect(notified, 0); // FR-02: an equal value does not notify
      await flush();
      expect(fetches, 0);
      expect(cell.peek, const AsyncData<String>('v'));
      cell.removeListener(listener);
      query.dispose();
    },
  );

  test('reload of a stream whose listen() throws ends in AsyncError', () async {
    final controller = StreamController<int>();
    final cell = AsyncCell<int>.stream(() => controller.stream);
    controller.add(1);
    await flush();
    expect(cell.peek, const AsyncData<int>(1));
    expect(cell.reload, returnsNormally);
    final now = cell.peek;
    expect(now, isA<AsyncError<int>>());
    expect(now.data, 1);
    expect((now as AsyncError<int>).error, isA<StateError>());
    expect(observer.errors.single.$2, isA<StateError>());
    cell.dispose();
    await controller.close();
  });

  test('cancelPending on a throttled key keeps its window open', () async {
    final store = _Saver();
    unawaited(store.save());
    unawaited(store.save());
    await flush();
    expect(store.runs, 1);
    store.cancel();
    unawaited(store.save());
    await flush();
    expect(store.runs, 1);
    await Future<void>.delayed(const Duration(milliseconds: 400));
    unawaited(store.save());
    await flush();
    expect(store.runs, 2);
    store.dispose();
  });

  test('cancelPending stops a debounce on a key once used by throttled', () async {
    final store = _Saver();
    unawaited(store.save());
    await Future<void>.delayed(const Duration(milliseconds: 400));
    expect(store.runs, 1);
    final waiting = store.later();
    store.cancel();
    await waiting;
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(store.runs, 1);
    store.dispose();
  });
}
