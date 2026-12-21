// Timing control of reactive work: Timing, timedReaction, Store.listenTimed,
// Store.runTask (keyed, concurrency policies, debounce / throttle),
// flushPending / cancelPending / isPending, onRunCancel. Time is faked with
// a zone that owns every timer, so the tests run instantly and exactly.
import 'dart:async';

import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

/// A clock for timers created inside [run]: [elapse] fires them in order.
final class FakeTime {
  Duration now = Duration.zero;
  final List<_FakeTimer> _timers = [];
  int _seq = 0;

  late final Zone _zone = Zone.current.fork(
    specification: ZoneSpecification(
      createTimer: (self, parent, zone, duration, callback) {
        final timer = _FakeTimer(this, now + duration, callback, _seq++);
        _timers.add(timer);
        return timer;
      },
    ),
  );

  T run<T>(T Function() body) => _zone.run(body);

  Future<void> _microtasks() async {
    for (var i = 0; i < 30; i++) {
      await Future<void>.value();
    }
  }

  Future<void> elapse(Duration duration) async {
    final end = now + duration;
    await _microtasks();
    while (true) {
      final due = [
        for (final t in _timers)
          if (t.due <= end) t,
      ]..sort((a, b) => a.due != b.due ? a.due.compareTo(b.due) : a.seq - b.seq);
      if (due.isEmpty) break;
      final timer = due.first;
      _timers.remove(timer);
      now = timer.due;
      _zone.run(timer.callback);
      await _microtasks();
    }
    now = end;
    await _microtasks();
  }

  Future<void> ms(int n) => elapse(Duration(milliseconds: n));
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.time, this.due, this.callback, this.seq);
  final FakeTime time;
  final Duration due;
  final void Function() callback;
  final int seq;

  @override
  void cancel() => time._timers.remove(this);

  @override
  bool get isActive => time._timers.contains(this);

  @override
  int get tick => 0;
}

const _ms300 = Duration(milliseconds: 300);

class SearchStore extends Store<List<String>> {
  SearchStore() : super(const []);

  final List<String> ran = [];
  final List<String> cancelled = [];
  final List<String> stoppedEarly = [];

  /// A request that takes [ms]; its cancellation is signalled.
  Future<void> _request(String tag, int ms) async {
    ran.add(tag);
    onRunCancel(() => cancelled.add(tag));
    await Future<void>.delayed(Duration(milliseconds: ms));
    if (inCancelledRun) {
      stoppedEarly.add(tag);
      return;
    }
    set([...state, tag]);
  }

  Future<void> search(String q, {Timing? timing}) => runTask(
    search,
    () => _request(q, 100),
    timing: timing ?? const Timing.debounce(_ms300),
  );

  Future<void> slow(String q) =>
      runTask(slow, () => _request(q, 1000), timing: const Timing.debounce(_ms300));

  Future<void> loadItem(int id, String tag, {Concurrency? mode}) => runTask(
    (loadItem, id),
    () => _request(tag, 100),
    concurrency: mode ?? Concurrency.restartable,
  );

  Future<void> oldDebounce(String q) =>
      debounced(oldDebounce, _ms300, () => _request(q, 10));

  bool pending(Object key) => isPending(key);
  Future<void> flush(Object key) => flushPending(key);
  void cancel(Object key) => cancelPending(key);
}

class DraftStore extends Store<String> {
  DraftStore(Timing timing) : super('') {
    autosave = listenTimed(
      () => state,
      (was, now) => saved.add('$was>$now'),
      timing: timing,
    );
  }
  late final TimedReaction autosave;
  final List<String> saved = [];
  void edit(String text) => set(text);
}

/// The clock of the running test; every test body runs inside it, so all
/// timers (also those a `set` starts) are fake.
late FakeTime time;

void ftest(String name, Future<void> Function() body) =>
    test(name, () => time.run(body));

void main() {
  setUp(() => time = FakeTime());

  group('Timing', () {
    test('needs an edge, compares by value, prints its settings', () {
      expect(
        () => Timing.debounce(_ms300, leading: false, trailing: false),
        throwsA(isA<AssertionError>()),
      );
      expect(
        () => Timing.throttle(_ms300, leading: false, trailing: false),
        throwsA(isA<AssertionError>()),
      );
      expect(
        const Timing.debounce(_ms300, maxWait: Duration(seconds: 1)),
        const Timing.debounce(_ms300, maxWait: Duration(seconds: 1)),
      );
      expect(
        const Timing.debounce(_ms300) == const Timing.throttle(_ms300),
        isFalse,
      );
      expect(const Timing.throttle(_ms300).isThrottle, isTrue);
      expect(
        '${const Timing.throttle(_ms300, trailing: false)}',
        contains('throttle'),
      );
    });
  });

  group('timedReaction', () {
    late Cell<int> cell;
    late List<String> calls;
    setUp(() {
      cell = Cell(0);
      calls = [];
    });

    TimedReaction follow(Timing timing, {bool now = false}) => time.run(
      () => timedReaction(
        () => cell.state,
        (a, b) => calls.add('$a>$b@${time.now.inMilliseconds}'),
        timing: timing,
        now: now,
      ),
    );

    ftest('debounce (trailing): one call after the burst', () async {
      final r = follow(const Timing.debounce(_ms300));
      cell.set(1);
      await time.ms(100);
      cell.set(2);
      await time.ms(100);
      cell.set(3);
      expect(r.isPending, isTrue);
      await time.ms(299);
      expect(calls, isEmpty);
      await time.ms(1);
      expect(calls, ['0>3@500']);
      expect(r.isPending, isFalse);
      r.dispose();
    });

    ftest('debounce leading edge: first change at once, then the last', () async {
      final r = follow(const Timing.debounce(_ms300, leading: true));
      cell.set(1);
      expect(calls, ['0>1@0']);
      await time.ms(100);
      cell.set(2);
      await time.ms(100);
      cell.set(3);
      await time.ms(300);
      expect(calls, ['0>1@0', '1>3@500']);
      r.dispose();
    });

    ftest('debounce leading only drops the trailing edge', () async {
      final r = follow(
        const Timing.debounce(_ms300, leading: true, trailing: false),
      );
      cell.set(1);
      await time.ms(100);
      cell.set(2);
      await time.ms(1000);
      expect(calls, ['0>1@0']);
      cell.set(3); // quiet for > 300 ms: a new leading edge
      expect(calls, ['0>1@0', '1>3@1100']);
      r.dispose();
    });

    ftest('maxWait runs a steady stream at least every maxWait', () async {
      final r = follow(
        const Timing.debounce(_ms300, maxWait: Duration(milliseconds: 500)),
      );
      for (var i = 1; i <= 10; i++) {
        cell.set(i);
        await time.ms(100);
      }
      // Without maxWait nothing would have run yet (changes 100 ms apart).
      expect(calls, ['0>5@500', '5>10@1000']);
      await time.ms(1000);
      expect(calls, ['0>5@500', '5>10@1000']);
      r.dispose();
    });

    ftest('throttle: leading at once, trailing per window, spaced', () async {
      final r = follow(const Timing.throttle(_ms300));
      for (var i = 1; i <= 10; i++) {
        cell.set(i);
        await time.ms(100);
      }
      await time.ms(1000);
      expect(calls, ['0>1@0', '1>3@300', '3>6@600', '6>9@900', '9>10@1200']);
      r.dispose();
    });

    ftest('throttle without leading edge (MobX delay style)', () async {
      final r = follow(const Timing.throttle(_ms300, leading: false));
      cell.set(1);
      await time.ms(100);
      cell.set(2);
      await time.ms(500);
      expect(calls, ['0>2@300']);
      r.dispose();
    });

    ftest('flush runs the waiting change now; cancel drops it', () async {
      final r = follow(const Timing.debounce(_ms300));
      r.flush(); // nothing waits: nothing runs
      cell.set(1);
      await time.ms(50);
      r.flush();
      expect(calls, ['0>1@50']);
      expect(r.isPending, isFalse);
      await time.ms(1000);
      expect(calls, hasLength(1));

      cell.set(2);
      r.cancel();
      expect(r.isPending, isFalse);
      await time.ms(1000);
      expect(calls, hasLength(1));
      // The dropped change does not come back: compared with 2 now.
      cell.set(3);
      await time.ms(300);
      expect(calls, ['0>1@50', '2>3@2350']);
      r.dispose();
    });

    ftest('dispose while a change waits: then never runs', () async {
      final r = follow(const Timing.throttle(_ms300, leading: false));
      cell.set(1);
      r.dispose();
      expect(r.isPending, isFalse);
      await time.ms(1000);
      cell.set(2);
      await time.ms(1000);
      expect(calls, isEmpty);
      r.flush(); // safe after dispose
      r.cancel();
    });

    ftest('a burst that comes back to the start runs nothing', () async {
      final r = follow(const Timing.debounce(_ms300));
      cell.set(1);
      cell.set(0);
      await time.ms(1000);
      expect(calls, isEmpty);
      r.dispose();
    });

    ftest('equals: rebuilt but equal results count as unchanged', () async {
      final list = Cell(<int>[1]);
      final seen = <List<int>>[];
      final r = time.run(
        () => timedReaction<List<int>>(
          () => [...list.state],
          (_, next) => seen.add(next),
          timing: const Timing.debounce(_ms300),
          equals: (a, b) => a.length == b.length && a.every(b.contains),
        ),
      );
      list.set([1]); // new list, same items
      await time.ms(500);
      expect(seen, isEmpty);
      list.set([1, 2]);
      await time.ms(500);
      expect(seen, [
        [1, 2],
      ]);
      r.dispose();
    });

    ftest('now: runs at first with the first result', () async {
      final r = follow(const Timing.debounce(_ms300), now: true);
      expect(calls, ['0>0@0']);
      r.dispose();
    });
  });

  group('Store.listenTimed', () {
    ftest('throttled autosave, flush on submit, stopped by dispose', () async {
      final store = time.run(
        () => DraftStore(const Timing.throttle(_ms300, leading: false)),
      );
      store.edit('a');
      store.edit('ab');
      await time.ms(300);
      expect(store.saved, ['>ab']);
      store.edit('abc');
      expect(store.autosave.isPending, isTrue);
      store.autosave.flush();
      expect(store.saved, ['>ab', 'ab>abc']);
      store.edit('abcd');
      store.dispose();
      await time.ms(1000);
      expect(store.saved, ['>ab', 'ab>abc']);
    });
  });

  group('Store.runTask', () {
    late SearchStore store;
    setUp(() {
      store = time.run(SearchStore.new);
    });

    ftest('debounced: only the last call runs; others complete', () async {
      final done = <String>[];
      time.run(() {
        unawaited(store.search('a').then((_) => done.add('a')));
        unawaited(store.search('ab').then((_) => done.add('ab')));
        unawaited(store.search('abc').then((_) => done.add('abc')));
      });
      await time.ms(1);
      expect(done, ['a', 'ab']); // superseded calls complete at once
      expect(store.pending(store.search), isTrue);
      await time.ms(299);
      expect(store.ran, ['abc']);
      await time.ms(100);
      expect(store.state, ['abc']);
      expect(done, ['a', 'ab', 'abc']);
      expect(store.pending(store.search), isFalse);
    });

    ftest('a new edge cancels the running body and signals it', () async {
      unawaited(store.slow('a'));
      await time.ms(350); // 'a' started at 300, runs until 1300
      unawaited(store.slow('b')); // its edge at 650 cancels 'a'
      await time.ms(2000);
      expect(store.ran, ['a', 'b']);
      expect(store.cancelled, ['a']);
      expect(store.state, ['b']); // 'a' could not change state
    });

    ftest('flushPending runs now; cancelPending drops', () async {
      late Future<void> first;
      time.run(() {
        first = store.search('x');
      });
      final flushed = time.run(() => store.flush(store.search));
      expect(store.ran, ['x']);
      await time.ms(100);
      await flushed;
      await first;
      expect(store.state, ['x']);

      var completed = false;
      unawaited(store.search('y').then((_) => completed = true));
      store.cancel(store.search);
      await time.ms(1);
      expect(completed, isTrue);
      await time.ms(1000);
      expect(store.ran, ['x']);
      await store.flush(store.search); // nothing waits
      store.cancel(#nothing);
    });

    ftest('flushPending / cancelPending also work for debounced', () async {
      unawaited(store.oldDebounce('d1'));
      expect(store.pending(store.oldDebounce), isTrue);
      final f = time.run(() => store.flush(store.oldDebounce));
      expect(store.ran, ['d1']);
      await time.ms(20);
      await f;
      unawaited(store.oldDebounce('d2'));
      store.cancel(store.oldDebounce);
      await time.ms(1000);
      expect(store.ran, ['d1']);
      expect(store.state, ['d1']);
    });

    ftest('throttle trailing:false drops calls in the window', () async {
      final done = <String>[];
      const t = Timing.throttle(_ms300, trailing: false);
      time.run(() {
        unawaited(store.search('1', timing: t).then((_) => done.add('1')));
        unawaited(store.search('2', timing: t).then((_) => done.add('2')));
        unawaited(store.search('3', timing: t).then((_) => done.add('3')));
      });
      await time.ms(1000);
      expect(store.ran, ['1']);
      expect(done, containsAll(['1', '2', '3']));
    });

    ftest('per-key latest-wins: keys run side by side', () async {
      time.run(() {
        unawaited(store.loadItem(1, '1a'));
        unawaited(store.loadItem(2, '2a'));
      });
      await time.ms(50);
      unawaited(store.loadItem(1, '1b'));
      await time.ms(500);
      expect(store.ran, ['1a', '2a', '1b']);
      expect(store.cancelled, ['1a']);
      expect(store.stoppedEarly, ['1a']);
      expect(store.state, ['2a', '1b']);
    });

    ftest('droppable, sequential and concurrent per key', () async {
      time.run(() {
        unawaited(store.loadItem(1, 'd1', mode: Concurrency.droppable));
        unawaited(store.loadItem(1, 'd2', mode: Concurrency.droppable));
      });
      await time.ms(200);
      expect(store.ran, ['d1']);

      store.ran.clear();
      time.run(() {
        unawaited(store.loadItem(2, 's1', mode: Concurrency.sequential));
        unawaited(store.loadItem(2, 's2', mode: Concurrency.sequential));
      });
      await time.ms(50);
      expect(store.ran, ['s1']);
      await time.ms(100);
      expect(store.ran, ['s1', 's2']);
      await time.ms(100);

      store.ran.clear();
      time.run(() {
        unawaited(store.loadItem(3, 'c1', mode: Concurrency.concurrent));
        unawaited(store.loadItem(3, 'c2', mode: Concurrency.concurrent));
      });
      await time.ms(200);
      expect(store.ran, ['c1', 'c2']);
      expect(store.state, ['d1', 's1', 's2', 'c1', 'c2']);
      expect(store.cancelled, isEmpty);
    });

    ftest('10,000 keys: every lane finishes and nothing stays pending', () async {
      final futures = <Future<void>>[];
      time.run(() {
        for (var i = 0; i < 10000; i++) {
          futures.add(store.loadItem(i, 'k$i'));
        }
      });
      await time.ms(200);
      await Future.wait(futures);
      expect(store.state, hasLength(10000));
      for (var i = 0; i < 10000; i += 997) {
        expect(store.pending((store.loadItem, i)), isFalse);
      }
    });

    ftest('dispose while a call waits: completes, body never runs', () async {
      var completed = false;
      unawaited(store.search('z').then((_) => completed = true));
      store.dispose();
      await time.ms(1);
      expect(completed, isTrue);
      await time.ms(1000);
      expect(store.ran, isEmpty);
      await store.flush(store.search);
      await time.run(() => store.search('after'));
      expect(store.ran, isEmpty);
    });

    ftest('dispose while a body runs: cancelled and signalled', () async {
      unawaited(store.loadItem(1, 'r'));
      await time.ms(10);
      store.dispose();
      await time.ms(200);
      expect(store.cancelled, ['r']);
      expect(store.state, isEmpty);
    });
  });
}
