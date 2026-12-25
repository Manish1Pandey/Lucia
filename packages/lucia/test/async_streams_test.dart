// Streams in and out of stores, awaiting helpers, Async extras and
// AsyncDerived (FEATURE_PARITY rows 24, 29, 34, 36-38, 40, 43-45).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/core.dart' show debugListenerCount;

import 'support.dart';

class FeedStore extends AsyncStore<int> {
  FeedStore(Stream<int> Function() open) {
    listenTo(open());
  }
  void follow(Stream<int> stream) => listenTo(stream);
  Future<void> fetch(Future<int> Function() f) => load(f);
}

class OnlineStore extends Store<bool> {
  OnlineStore(Stream<bool> events, {bool handleErrors = false}) : super(true) {
    subscription = subscribe(
      events,
      set,
      onError: handleErrors ? (Object e, _) => errors.add(e) : null,
      onDone: () => done = true,
    );
  }
  // Cancelled by the store on dispose (or by the test).
  // ignore: cancel_subscriptions
  late final StreamSubscription<bool> subscription;
  final List<Object> errors = [];
  bool done = false;
}

class TickerStore extends Store<int> {
  TickerStore() : super(0);
  void follow(Stream<int> ticks) => subscribe(ticks, set);
}

class ThrowingSubscriber extends Store<int> {
  ThrowingSubscriber(Stream<int> events) : super(0) {
    subscribe(events, (int e) {
      if (e < 0) throw StateError('negative');
      set(e);
    });
  }
}

class UploadStore extends AsyncStore<String> {
  Completer<String>? next;
  void Function(double)? report;
  Future<void> upload() => loadWithProgress((report) {
    this.report = report;
    return (next = Completer<String>()).future;
  });
}

void main() {
  _helpersTests();
  late RecordingObserver observer;
  setUp(() => Lucia.observer = observer = RecordingObserver());
  tearDown(() => Lucia.observer = null);

  group('row 45: store.stream', () {
    test('emits each new state, async, same stream every time', () async {
      final count = Cell(0);
      expect(count.stream, count.stream); // one shared stream
      final seen = <int>[];
      final sub = count.stream.listen(seen.add);
      count.set(1);
      count.set(1); // equal: skipped
      count.set(2);
      expect(seen, isEmpty); // delivered in a microtask
      await flush();
      expect(seen, [1, 2]);
      await sub.cancel();
    });

    test('works with stream matchers', () async {
      final count = Cell(0);
      final expectation = expectLater(count.stream, emitsInOrder([1, 2, 3]));
      count
        ..set(1)
        ..set(2)
        ..set(3);
      await expectation;
    });

    test('batch emits once with the final state', () async {
      final count = Cell(0);
      final seen = <int>[];
      count.stream.listen(seen.add);
      batch(() {
        count.set(1);
        count.set(2);
      });
      await flush();
      expect(seen, [2]);
    });

    test(
      'closes on dispose; listening after dispose is done at once',
      () async {
        final count = Cell(0);
        var done = false;
        count.stream.listen((_) {}, onDone: () => done = true);
        count.dispose();
        await flush();
        expect(done, isTrue);
        expect(await count.stream.isEmpty, isTrue);
      },
    );

    test('no listener left once every subscriber cancels', () async {
      final count = Cell(0);
      final a = count.stream.listen((_) {});
      final b = count.stream.listen((_) {});
      expect(debugListenerCount(count), 1);
      await a.cancel();
      await b.cancel();
      expect(debugListenerCount(count), 0);
      // Re-listening works.
      final again = expectLater(count.stream, emits(5));
      count.set(5);
      await again;
    });

    test('firstWhere awaits a condition', () async {
      final count = Cell(0);
      final reached = count.stream.firstWhere((v) => v >= 3);
      for (var i = 1; i <= 4; i++) {
        count.set(i);
      }
      expect(await reached, 3);
    });

    test('Derived stream emits changes and closes on dispose', () async {
      final count = Cell(1);
      final doubled = Derived(() => count.state * 2);
      final seen = <int>[];
      var done = false;
      doubled.stream.listen(seen.add, onDone: () => done = true);
      count.set(2);
      count.set(3);
      await flush();
      expect(seen, [4, 6]);
      doubled.dispose();
      await flush();
      expect(done, isTrue);
    });

    test('a wider static type still gets a working stream', () async {
      final count = Cell(0);
      final Readable<Object?> wide = count;
      final w = wide.stream; // created as Stream<Object?>
      final narrow = expectLater(count.stream, emits(7));
      final wideSeen = expectLater(w, emits(7));
      count.set(7);
      await narrow;
      await wideSeen;
    });
  });

  group('row 44: stream into state', () {
    test(
      'AsyncCell.stream: loading, data per event, error kept going',
      () async {
        final controller = StreamController<int>();
        final cell = AsyncCell.stream(() => controller.stream);
        expect(cell.state, const AsyncLoading<int>());
        controller.add(1);
        await flush();
        expect(cell.state, const AsyncData(1));
        controller.addError(StateError('boom'));
        await flush();
        expect(cell.state, isA<AsyncError<int>>());
        expect(cell.state.data, 1); // previous data kept
        expect(observer.errors.single.$2, isA<StateError>());
        controller.add(2);
        await flush();
        expect(cell.state, const AsyncData(2));
        cell.dispose();
        await flush();
        expect(controller.hasListener, isFalse); // cancelled on dispose
      },
    );

    test('AsyncCell.stream reload reopens the stream', () async {
      var opened = 0;
      final controllers = <StreamController<int>>[];
      final cell = AsyncCell.stream(() {
        opened++;
        final c = StreamController<int>();
        controllers.add(c);
        return c.stream;
      });
      controllers[0].add(1);
      await flush();
      await cell.reload();
      expect(opened, 2);
      expect(controllers[0].hasListener, isFalse);
      expect(cell.state, const AsyncLoading(previousData: 1));
      controllers[1].add(2);
      await flush();
      expect(cell.state, const AsyncData(2));
      cell.dispose();
    });

    test('open throwing becomes AsyncError', () async {
      final cell = AsyncCell<int>.stream(() => throw StateError('no db'));
      expect(cell.state, isA<AsyncError<int>>());
      expect(observer.errors.single.$2, isA<StateError>());
      cell.dispose();
    });

    test('listenTo replaces the earlier stream; load stops it', () async {
      final first = StreamController<int>();
      final second = StreamController<int>();
      final store = FeedStore(() => first.stream);
      store.follow(second.stream);
      expect(first.hasListener, isFalse);
      first.add(9); // ignored: cancelled
      second.add(1);
      await flush();
      expect(store.state, const AsyncData(1));
      await store.fetch(() async => 5);
      expect(second.hasListener, isFalse);
      second.add(2);
      await flush();
      expect(store.state, const AsyncData(5));
      store.dispose();
    });

    test('listenTo drops a load still running', () async {
      final controller = StreamController<int>();
      final store = FeedStore(() => const Stream<int>.empty());
      final pending = Completer<int>();
      final loading = store.fetch(() => pending.future);
      store.follow(controller.stream);
      pending.complete(99);
      await loading;
      expect(store.state, isNot(const AsyncData(99)));
      controller.add(3);
      await flush();
      expect(store.state, const AsyncData(3));
      store.dispose();
    });

    test('AsyncCell public listenTo; changes named after the caller', () async {
      final controller = StreamController<int>.broadcast();
      final cell = AsyncCell<int>();
      cell.listenTo(controller.stream);
      controller.add(4);
      await flush();
      expect(cell.state, const AsyncData(4));
      cell.dispose();
      await flush();
      expect(controller.hasListener, isFalse);
    });

    test(
      'Store.subscribe: events, onError, onDone, cancel on dispose',
      () async {
        final controller = StreamController<bool>();
        final store = OnlineStore(controller.stream, handleErrors: true);
        controller.add(false);
        await flush();
        expect(store.state, isFalse);
        controller.addError('offline?');
        await flush();
        expect(store.errors, ['offline?']);
        expect(observer.errors, isEmpty);
        store.dispose();
        await flush();
        expect(controller.hasListener, isFalse);
      },
    );

    test(
      'Store.subscribe: errors without onError go to the observer',
      () async {
        final controller = StreamController<bool>();
        final store = OnlineStore(controller.stream);
        controller.addError(StateError('x'));
        await flush();
        expect(observer.errors.single.$2, isA<StateError>());
        await controller.close();
        await flush();
        expect(store.done, isTrue);
        store.dispose();
      },
    );

    test('changes from a stream are named after the method', () async {
      final controller = StreamController<int>();
      final store = TickerStore()..follow(controller.stream);
      controller.add(1);
      await flush();
      expect(store.state, 1);
      expect(observer.methods, contains('follow'));
      store.dispose();
    });

    test(
      'Store.subscribe: a throwing onData is reported, stream goes on',
      () async {
        final controller = StreamController<int>();
        final store = ThrowingSubscriber(controller.stream);
        controller
          ..add(-1)
          ..add(3);
        await flush();
        expect(observer.errors.single.$2, isA<StateError>());
        expect(store.state, 3);
        store.dispose();
      },
    );

    test('Store.subscribe: cancelling the subscription stops it', () async {
      final controller = StreamController<bool>();
      final store = OnlineStore(controller.stream);
      await store.subscription.cancel();
      expect(controller.hasListener, isFalse);
      controller.add(false);
      await flush();
      expect(store.state, isTrue);
      store.dispose();
    });

    test('Store.subscribe after dispose listens to nothing', () async {
      final controller = StreamController<bool>();
      final store = OnlineStore(const Stream.empty())..dispose();
      expect(store.isDisposed, isTrue);
      expect(controller.hasListener, isFalse);
    });
  });

  group('rows 34, 37, 38: Async getters and keepData', () {
    test('hasData, requireData, error, stackTrace, isRefreshing', () {
      const loading = AsyncLoading<int>();
      const refreshing = AsyncLoading<int>(previousData: 1);
      const data = AsyncData(2);
      final error = const AsyncError<int>('e', StackTrace.empty);
      final errorWithData = const AsyncError<int>(
        'e',
        StackTrace.empty,
        previousData: 3,
      );
      expect(
        [loading, refreshing, data, error, errorWithData].map((a) => a.hasData),
        [false, true, true, false, true],
      );
      expect(refreshing.requireData, 1);
      expect(data.requireData, 2);
      expect(errorWithData.requireData, 3);
      expect(() => loading.requireData, throwsStateError);
      expect(() => error.requireData, throwsA('e'));
      expect(error.error, 'e');
      expect(error.stackTrace, StackTrace.empty);
      expect(data.error, isNull);
      expect(loading.stackTrace, isNull);
      expect(refreshing.isRefreshing, isTrue);
      expect(loading.isRefreshing, isFalse);
      expect(errorWithData.isRefreshing, isFalse);
    });

    test('when(keepData) shows data while reloading, not on first load', () {
      String show(Async<List<int>> s) => s.when(
        loading: () => 'spinner',
        error: (e) => 'error',
        empty: () => 'empty',
        data: (d) => 'list $d',
        keepData: true,
      );
      expect(show(const AsyncLoading()), 'spinner');
      expect(show(const AsyncLoading(previousData: [1])), 'list [1]');
      expect(show(const AsyncLoading(previousData: [])), 'empty');
      expect(
        show(const AsyncError('x', StackTrace.empty, previousData: [1])),
        'error',
      );
      // Default unchanged.
      expect(
        const AsyncLoading(previousData: [1]).when(
          loading: () => 'spinner',
          error: (e) => 'error',
          data: (d) => 'list',
        ),
        'spinner',
      );
    });

    test('when(refreshing) gets the kept data', () {
      String show(Async<int> s) => s.when(
        loading: () => 'spinner',
        error: (e) => 'error',
        data: (d) => 'data $d',
        refreshing: (d) => 'refreshing $d',
      );
      expect(show(const AsyncLoading()), 'spinner');
      expect(show(const AsyncLoading(previousData: 4)), 'refreshing 4');
      expect(show(const AsyncData(5)), 'data 5');
    });

    test('a reloading AsyncStore is refreshing', () async {
      final cell = AsyncCell.data(1);
      final pending = Completer<int>();
      final done = cell.load(() => pending.future);
      expect(cell.state.isRefreshing, isTrue);
      pending.complete(2);
      await done;
      expect(cell.state.isRefreshing, isFalse);
    });
  });

  group('row 36: mapData', () {
    test('maps data, kept data, keeps loading and error', () {
      final st = StackTrace.current;
      expect(const AsyncData(2).mapData((v) => v * 10), const AsyncData(20));
      expect(
        const AsyncLoading(previousData: 2, progress: 0.5).mapData((v) => '$v'),
        const AsyncLoading(previousData: '2', progress: 0.5),
      );
      expect(
        const AsyncLoading<int>().mapData((v) => '$v'),
        const AsyncLoading<String>(),
      );
      expect(
        AsyncError<int>('e', st, previousData: 1).mapData((v) => v + 1),
        AsyncError<int>('e', st, previousData: 2),
      );
    });

    test('a throwing convert becomes AsyncError', () {
      final mapped = const AsyncData(1).mapData<int>((_) => throw 'bad');
      expect(mapped, isA<AsyncError<int>>());
      expect(mapped.error, 'bad');
    });

    test('in a Derived', () async {
      final orders = AsyncCell<List<int>>.data(const [1, 2]);
      final count = Derived(() => orders.state.mapData((o) => o.length));
      expect(count.peek, const AsyncData(2));
      orders.set(const AsyncData([1, 2, 3]));
      expect(count.peek, const AsyncData(3));
    });
  });

  group('row 40: progress', () {
    test('loadWithProgress reports progress while loading', () async {
      final store = UploadStore();
      final seen = <Async<String>>[];
      store.addListener(() => seen.add(store.state));
      final done = store.upload();
      store.report!(0.25);
      expect(store.state.progress, 0.25);
      expect(store.state, const AsyncLoading<String>(progress: 0.25));
      store.report!(0.5);
      store.next!.complete('ok');
      await done;
      store.report!(0.9); // after the result: ignored
      expect(store.state, const AsyncData('ok'));
      expect(seen, [
        const AsyncLoading<String>(progress: 0.25),
        const AsyncLoading<String>(progress: 0.5),
        const AsyncData('ok'),
      ]);
    });

    test('a superseded load cannot report progress', () async {
      final store = UploadStore();
      final first = store.upload();
      final old = store.report!;
      final oldNext = store.next!;
      final second = store.upload();
      old(0.7);
      expect(store.state.progress, isNull);
      store.report!(0.1);
      expect(store.state.progress, 0.1);
      oldNext.complete('old');
      store.next!.complete('new');
      await Future.wait([first, second]);
      expect(store.state, const AsyncData('new'));
    });

    test('AsyncCell.loadWithProgress is public; reload repeats it', () async {
      final cell = AsyncCell<int>();
      var calls = 0;
      await cell.loadWithProgress((report) {
        calls++;
        report(0.5);
        return calls;
      });
      expect(cell.state, const AsyncData(1));
      final reloading = cell.reload();
      expect(cell.state, const AsyncLoading(previousData: 1, progress: 0.5));
      await reloading;
      expect(cell.state, const AsyncData(2));
    });
  });

  group('rows 43, 29: future and until', () {
    test('future: data now, error now, next data, next error', () async {
      expect(await AsyncCell.data(3).future, 3);
      final failed = AsyncCell<int>()
        ..set(const AsyncError('nope', StackTrace.empty));
      await expectLater(failed.future, throwsA('nope'));

      final cell = AsyncCell<int>();
      final later = cell.future;
      final pending = Completer<int>();
      final loading = cell.load(() => pending.future);
      pending.complete(8);
      await loading;
      expect(await later, 8);
      expect(debugListenerCount(cell), 0);

      final cell2 = AsyncCell<int>();
      final later2 = expectLater(cell2.future, throwsStateError);
      await cell2.load(() => throw StateError('x'));
      await later2;
    });

    test('future fails when disposed while loading', () async {
      final cell = AsyncCell<int>();
      final later = cell.future;
      cell.dispose();
      await expectLater(later, throwsStateError);
      await expectLater(cell.future, throwsStateError);
    });

    test('until completes at once, or after the change', () async {
      final user = Cell<String?>(null);
      var done = false;
      unawaited(Lucia.until(() => user.state != null).then((_) => done = true));
      await flush();
      expect(done, isFalse);
      user.set('ana');
      await flush();
      expect(done, isTrue);
      expect(debugListenerCount(user), 0);
      await Lucia.until(() => user.state == 'ana'); // already true
    });

    test('until times out and stops watching', () async {
      final user = Cell<String?>(null);
      await expectLater(
        Lucia.until(
          () => user.state != null,
          timeout: const Duration(milliseconds: 10),
        ),
        throwsA(isA<TimeoutException>()),
      );
      expect(debugListenerCount(user), 0);
    });

    test('until fails with the condition error', () async {
      final n = Cell(0);
      final waiting = Lucia.until(() {
        if (n.state < 0) throw StateError('neg');
        return false;
      });
      n.set(-1);
      await expectLater(waiting, throwsStateError);
    });
  });

  group('row 29: store.until', () {
    test('completes with the first accepted state', () async {
      final count = Cell(0);
      final reached = count.until((v) => v >= 2);
      count
        ..set(1)
        ..set(3);
      expect(await reached, 3);
      expect(debugListenerCount(count), 0);
      expect(await count.until((v) => v == 3), 3); // already true
    });

    test('times out; test errors fail the future', () async {
      final count = Cell(0);
      await expectLater(
        count.until((v) => v > 0, timeout: const Duration(milliseconds: 5)),
        throwsA(isA<TimeoutException>()),
      );
      await expectLater(
        count.until((v) => throw StateError('x')),
        throwsStateError,
      );
      expect(debugListenerCount(count), 0);
    });
  });

  group('row 24: AsyncDerived', () {
    test('fetches for the input, again when it changes; keeps data', () async {
      final id = Cell(1);
      final fetched = <int>[];
      final product = AsyncDerived(id.watch, (int i) async {
        fetched.add(i);
        return 'p$i';
      });
      expect(product.state, const AsyncLoading<String>());
      await flush();
      expect(product.state, const AsyncData('p1'));
      id.set(2);
      expect(product.state, const AsyncLoading(previousData: 'p1'));
      await flush();
      expect(product.state, const AsyncData('p2'));
      expect(fetched, [1, 2]);
      product.dispose();
    });

    test('newest input wins: an older fetch is cancelled', () async {
      final id = Cell(1);
      final pending = <int, Completer<String>>{};
      final product = AsyncDerived(id.watch, (int i) {
        return (pending[i] = Completer<String>()).future;
      });
      id.set(2);
      pending[2]!.complete('p2');
      await flush();
      pending[1]!.complete('p1'); // late: ignored
      await flush();
      expect(product.state, const AsyncData('p2'));
      product.dispose();
    });

    test('an equal input does not fetch again', () async {
      final user = Cell((id: 1, name: 'a'));
      var calls = 0;
      final orders = AsyncDerived(() => user.state.id, (int id) async {
        calls++;
        return id;
      });
      await flush();
      user.set((id: 1, name: 'b'));
      await flush();
      expect(calls, 1);
      orders.dispose();
    });

    test('reload fetches again; errors become AsyncError', () async {
      final id = Cell(1);
      var fail = false;
      final product = AsyncDerived(id.watch, (int i) async {
        if (fail) throw StateError('down');
        return 'p$i';
      });
      await flush();
      fail = true;
      await product.reload();
      expect(product.state, isA<AsyncError<String>>());
      expect(product.state.data, 'p1');
      expect(observer.errors.single.$2, isA<StateError>());
      product.dispose();
    });

    test('a throwing input becomes AsyncError; recovers', () async {
      final id = Cell(1);
      final product = AsyncDerived(() {
        if (id.state < 0) throw ArgumentError('bad id');
        return id.state;
      }, (int i) async => 'p$i');
      await flush();
      id.set(-1);
      expect(product.state, isA<AsyncError<String>>());
      id.set(1);
      await flush();
      expect(product.state, const AsyncData('p1'));
      product.dispose();
    });

    test('future awaits the derived data; stops after dispose', () async {
      final id = Cell(1);
      var calls = 0;
      final product = AsyncDerived(id.watch, (int i) async {
        calls++;
        return 'p$i';
      });
      expect(await product.future, 'p1');
      product.dispose();
      id.set(2);
      await flush();
      expect(calls, 1);
      expect(debugListenerCount(id), 0);
    });

    test('only input is tracked, not reads inside fetch', () async {
      final id = Cell(1);
      final other = Cell(0);
      var calls = 0;
      final product = AsyncDerived(id.watch, (int i) {
        calls++;
        return '${other.state}$i'; // read synchronously: not tracked
      });
      await flush();
      other.set(5);
      await flush();
      expect(calls, 1);
      product.dispose();
    });
  });
}

extension on Cell<int> {
  int watch() => state;
}

void _helpersTests() {
  group('row 35: whenOrNull, maybeWhen, map, maybeMap', () {
    const loading = AsyncLoading<int>(previousData: 1, progress: 0.5);
    const data = AsyncData(2);
    final error = const AsyncError<int>('e', StackTrace.empty);

    test('whenOrNull', () {
      expect(data.whenOrNull(data: (v) => 'd$v'), 'd2');
      expect(data.whenOrNull(error: (e) => 'e'), isNull);
      expect(loading.whenOrNull(loading: () => 'l'), 'l');
      expect(error.whenOrNull(error: (e) => 'err $e'), 'err e');
    });

    test('maybeWhen', () {
      expect(data.maybeWhen(data: (v) => 'd$v', orElse: () => 'x'), 'd2');
      expect(loading.maybeWhen(data: (v) => 'd', orElse: () => 'x'), 'x');
      expect(error.maybeWhen(error: (e) => 'err', orElse: () => 'x'), 'err');
    });

    test('map and maybeMap get the whole state', () {
      String show(Async<int> s) => s.map(
        loading: (l) => 'loading ${l.progress}',
        error: (e) => 'error ${e.stackTrace == StackTrace.empty}',
        data: (d) => 'data ${d.value}',
      );
      expect(show(loading), 'loading 0.5');
      expect(show(error), 'error true');
      expect(show(data), 'data 2');
      expect(
        loading.maybeMap(loading: (l) => l.previousData, orElse: () => 0),
        1,
      );
      expect(data.maybeMap(loading: (l) => 1, orElse: () => 0), 0);
    });
  });

  group('row 39: Async.guard', () {
    test('data or error, never throws', () async {
      expect(await Async.guard(() async => 3), const AsyncData(3));
      expect(await Async.guard(() => 4), const AsyncData(4));
      final failed = await Async.guard<int>(() => throw StateError('x'));
      expect(failed, isA<AsyncError<int>>());
      expect(failed.error, isA<StateError>());
    });
  });

  group('row 41: retry attempt', () {
    test('AsyncLoading.attempt counts retries; isRetrying', () async {
      final cell = AsyncCell<int>();
      final seen = <Async<int>>[];
      cell.addListener(() => seen.add(cell.state));
      var calls = 0;
      await cell.load(
        () {
          calls++;
          if (calls < 3) throw StateError('flaky');
          return 7;
        },
        retry: const RetryPolicy(
          times: 3,
          delay: Duration(milliseconds: 1),
          showAttempts: true,
        ),
      );
      expect(seen, [
        const AsyncLoading<int>(attempt: 1),
        const AsyncLoading<int>(attempt: 2),
        const AsyncData(7),
      ]);
      expect(seen.first.isRetrying, isTrue);
      expect(const AsyncLoading<int>().isRetrying, isFalse);
      expect(
        const AsyncLoading<int>(attempt: 2).mapData((v) => '$v'),
        const AsyncLoading<String>(attempt: 2),
      );
    });
  });

  test('a load superseded during its own loading notice does not fetch, '
      'and its progress reports are ignored', () async {
    final calls = <String>[];
    final reports = <String, void Function(double)>{};
    final completers = <String, Completer<int>>{};
    final store = _ProgressStore();
    addTearDown(store.dispose);
    Future<int> fetch(String id, void Function(double) report) {
      calls.add(id);
      reports[id] = report;
      return (completers[id] = Completer<int>()).future;
    }

    var started = false;
    store.addListener(() {
      if (started || store.peek is! AsyncLoading<int>) return;
      started = true;
      unawaited(store.run((r) => fetch('second', r)));
    });
    final first = store.run((r) => fetch('first', r));
    expect(calls, ['second']);
    // Even a stray report from the superseded load is ignored.
    reports['first']?.call(0.5);
    expect(store.peek.progress, isNull);
    reports['second']!(0.25);
    expect(store.peek.progress, 0.25);
    completers['second']!.complete(2);
    await first;
    await pumpEventQueue();
    expect(store.peek, const AsyncData<int>(2));
  });

  test('a superseded load whose fetch runs anyway reports through its own '
      'gate, not the newest load\'s', () async {
    // With the early stale() return the superseded fetch never runs and
    // this passes trivially; it guards the gate if that return is ever
    // dropped: the superseded fetch must read its own (stale) gate, so its
    // reports are ignored instead of landing as the newer load's. The
    // gate's own effect is covered by the 'second' reports landing here
    // and by the retry test below (both fail without the gate swap).
    final reports = <String, void Function(double)>{};
    final completers = <String, Completer<int>>{};
    final store = _ProgressStore();
    addTearDown(store.dispose);
    Future<int> fetch(String id, void Function(double) report) {
      reports[id] = report;
      return (completers[id] = Completer<int>()).future;
    }

    var started = false;
    store.addListener(() {
      if (started || store.peek is! AsyncLoading<int>) return;
      started = true;
      unawaited(store.run((r) => fetch('second', r)));
    });
    final first = store.run((r) => fetch('first', r));
    reports['second']!(0.25);
    expect(store.peek.progress, 0.25);
    reports['first']?.call(0.5);
    expect(store.peek.progress, 0.25);
    completers['first']?.complete(1);
    completers['second']!.complete(2);
    await first;
    await pumpEventQueue();
    expect(store.peek, const AsyncData<int>(2));
  });

  test('each retry of loadWithProgress gets a report that lands', () async {
    final reports = <void Function(double)>[];
    final done = Completer<int>();
    final store = _ProgressStore();
    addTearDown(store.dispose);
    final load = store.run((report) {
      reports.add(report);
      return reports.length == 1
          ? Future<int>.error(StateError('first attempt fails'))
          : done.future;
    }, retry: const RetryPolicy(times: 1, delay: Duration.zero));
    await pumpEventQueue();
    expect(reports, hasLength(2));
    reports[1](0.75);
    expect(store.peek.progress, 0.75);
    done.complete(3);
    await load;
    expect(store.peek, const AsyncData<int>(3));
  });
}

class _ProgressStore extends AsyncStore<int> {
  _ProgressStore() : super.data(0);
  Future<void> run(
    Future<int> Function(void Function(double)) f, {
    RetryPolicy? retry,
  }) => loadWithProgress(f, retry: retry);
}
