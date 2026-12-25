part of '../core.dart';

// ---- Timing of reactive work: debounce and throttle ----
//
// Everything here is reached only from `timedReaction`, `Store.listenTimed`
// and `Store.runTask`, so an app that uses none of them compiles none of it.

/// When repeated triggers of a piece of work run it: a debounce or a
/// throttle, each with a leading and a trailing edge. Used by
/// [timedReaction], `Store.listenTimed` and `Store.runTask`.
///
/// ```dart
/// // Search 300 ms after typing stops, and at least once every 2 s.
/// const Timing.debounce(Duration(milliseconds: 300), maxWait: Duration(seconds: 2));
/// // Save at most once a second: the first change at once, the last one
/// // at the end of the second.
/// const Timing.throttle(Duration(seconds: 1));
/// ```
final class Timing {
  /// Runs once the triggers have stopped for [wait] (the trailing edge).
  ///
  /// With [leading], the first trigger after a quiet period runs at once;
  /// with [trailing] false, only that one runs. With [maxWait], a trigger
  /// that keeps being pushed back runs at the latest [maxWait] after it
  /// came, so a steady stream of triggers still runs now and then.
  const Timing.debounce(
    this.wait, {
    this.leading = false,
    this.trailing = true,
    this.maxWait,
  }) : _throttles = false,
       assert(leading || trailing, 'Timing needs a leading or trailing edge');

  /// Runs at most once per [wait]: the first trigger at once (with
  /// [leading]), the last trigger of the window when it ends (with
  /// [trailing]). Unlike a debounce, a steady stream of triggers runs once
  /// per [wait]. `leading: false` runs the last trigger of each window,
  /// like MobX's `delay`.
  const Timing.throttle(this.wait, {this.leading = true, this.trailing = true})
    : maxWait = null,
      _throttles = true,
      assert(leading || trailing, 'Timing needs a leading or trailing edge');

  /// The quiet time of a debounce, or the window of a throttle.
  final Duration wait;

  /// Whether the first trigger after a quiet period runs at once.
  final bool leading;

  /// Whether the last trigger runs when the wait ends.
  final bool trailing;

  /// The longest a debounced trigger waits (null: no limit).
  final Duration? maxWait;

  final bool _throttles;

  /// Whether this is a throttle (else a debounce).
  bool get isThrottle => _throttles;

  @override
  bool operator ==(Object other) =>
      other is Timing &&
      other.wait == wait &&
      other.leading == leading &&
      other.trailing == trailing &&
      other.maxWait == maxWait &&
      other._throttles == _throttles;

  @override
  int get hashCode => Object.hash(wait, leading, trailing, maxWait, _throttles);

  @override
  String toString() =>
      'Timing.${_throttles ? 'throttle' : 'debounce'}($wait'
      '${leading ? ', leading' : ''}${trailing ? ', trailing' : ''}'
      '${maxWait == null ? '' : ', maxWait: $maxWait'})';
}

/// The timer logic behind [Timing]: [trigger] says "run soon", [_fire] is
/// called on each edge that runs.
final class _Pacer {
  _Pacer(this.timing, this._fire, this._rest);

  Timing timing;
  final void Function() _fire;

  /// Called when a window closes without running (a dropped trigger, or
  /// nothing waited).
  final void Function()? _rest;

  Timer? _window;
  Timer? _maxTimer;
  bool _waiting = false;

  /// Whether a trigger waits for its edge.
  bool get waiting => _waiting;

  /// Whether no window is open and nothing waits.
  bool get idle => _window == null && !_waiting;

  void trigger() {
    final t = timing;
    if (_window == null) {
      _open();
      if (t.leading) {
        _fire();
        return;
      }
    } else if (!t._throttles) {
      _window!.cancel();
      _open();
    }
    _waiting = true;
    final maxWait = t.maxWait;
    if (maxWait != null && _maxTimer == null) {
      _maxTimer = Timer(maxWait, _onMaxWait);
    }
  }

  void _open() => _window = Timer(timing.wait, _onWindowEnd);

  void _onWindowEnd() {
    _window = null;
    _maxTimer?.cancel();
    _maxTimer = null;
    if (_waiting && timing.trailing) {
      _waiting = false;
      // A throttle keeps trailing runs at least `wait` apart.
      if (timing._throttles) _open();
      _fire();
      return;
    }
    _waiting = false;
    _rest?.call();
  }

  void _onMaxWait() {
    _maxTimer = null;
    if (!_waiting) return;
    _waiting = false;
    _fire();
  }

  /// Forgets a waiting trigger without running it. A throttle keeps its
  /// window open, so it still runs at most once per `wait`; a debounce
  /// stops like [cancel].
  void drop() {
    if (!timing._throttles) {
      cancel();
      return;
    }
    _maxTimer?.cancel();
    _maxTimer = null;
    _waiting = false;
  }

  /// Stops the timers and forgets a waiting trigger.
  void cancel() {
    _window?.cancel();
    _window = null;
    _maxTimer?.cancel();
    _maxTimer = null;
    _waiting = false;
  }
}

// ---- Timed reactions ----

/// A reaction made by [timedReaction] or `Store.listenTimed`: besides
/// [dispose], a waiting run can be run at once ([flush]) or dropped
/// ([cancel]).
abstract interface class TimedReaction implements Disposable {
  /// Whether a change waits for its debounce or throttle edge.
  bool get isPending;

  /// Runs the waiting change now (nothing happens when none waits); the
  /// next change starts a fresh wait. Useful before leaving a screen or
  /// submitting a form.
  void flush();

  /// Drops the waiting change without running it. The reaction keeps
  /// following: later changes are compared with the current result, so
  /// the dropped change does not come back.
  void cancel();
}

/// [reaction] with full control over its timing: calls [then] with the
/// previous and the new result of [watch], debounced or throttled by
/// [timing] (see [Timing]: leading and trailing edges, `maxWait`).
///
/// [equals] decides when the result counts as unchanged (default `==`),
/// for results such as lists that are rebuilt on every read. [then]
/// gets the result it last saw and the newest one, and is skipped when
/// they are equal. With [now], [then] runs at first with the first result
/// as both values.
///
/// ```dart
/// final sub = timedReaction(
///   () => query.state,
///   (was, now) => search(now),
///   timing: const Timing.debounce(Duration(milliseconds: 300),
///       maxWait: Duration(seconds: 2)),
/// );
/// // later: sub.flush(), sub.cancel() or sub.dispose()
/// ```
///
/// Inside a store use `listenTimed(...)`, which is disposed with the store.
TimedReaction timedReaction<R>(
  R Function() watch,
  void Function(R previous, R next) then, {
  required Timing timing,
  bool now = false,
  bool Function(R previous, R next)? equals,
}) => _TimedReaction<R>(watch, then, timing, now, equals);

final class _TimedReaction<R> implements TimedReaction {
  _TimedReaction(
    this._watch,
    this._then,
    Timing timing,
    bool now,
    this._equals,
  ) {
    _pacer = _Pacer(timing, _fire, null);
    _tracker = Tracker(_onStale);
    try {
      _latest = _tracker.track(_watch);
      _seen = _latest;
      if (now) {
        final first = _latest;
        _untracked(() => _then(first, first));
      }
    } catch (_) {
      dispose();
      rethrow;
    }
  }

  final R Function() _watch;
  final void Function(R previous, R next) _then;
  final bool Function(R previous, R next)? _equals;
  late final _Pacer _pacer;
  late final Tracker _tracker;

  /// The newest result of [_watch].
  late R _latest;

  /// The result [_then] last got as its new value.
  late R _seen;
  bool _disposed = false;

  bool _same(R a, R b) {
    final equals = _equals;
    return equals == null ? a == b : equals(a, b);
  }

  void _onStale() {
    if (_disposed) return;
    final next = _tracker.track(_watch);
    if (_same(next, _latest)) return;
    _latest = next;
    _pacer.trigger();
  }

  void _fire() {
    if (_disposed) return;
    final previous = _seen;
    final next = _latest;
    if (_same(previous, next)) return;
    _seen = next;
    _untracked(() => _then(previous, next));
  }

  @override
  bool get isPending => !_disposed && _pacer.waiting;

  @override
  void flush() {
    if (_disposed || !_pacer.waiting) return;
    _pacer.cancel();
    _fire();
  }

  @override
  void cancel() {
    _pacer.drop();
    _seen = _latest;
  }

  @override
  void dispose() {
    _disposed = true;
    _pacer.cancel();
    _tracker.unsubscribe();
  }
}

/// `Store.listenTimed`: [timedReaction] whose [then] counts as the action
/// `listen` under a strict [Lucia.actionRule], like `Store.listen`.
TimedReaction _storeTimedListen<R>(
  R Function() watch,
  void Function(R previous, R next) then,
  Timing timing,
  bool now,
  bool Function(R previous, R next)? equals,
) => _TimedReaction<R>(
  watch,
  (previous, next) =>
      Lucia._actionRule != null && Zone.current[_actionKey] == null
      ? runZoned(
          () => then(previous, next),
          zoneValues: {_actionKey: const _Action('listen', null)},
        )
      : then(previous, next),
  timing,
  now,
  equals,
);

// ---- Keyed, timed store tasks ----

/// `Store.runTask`.
Future<void> _runTask(
  _StoreCore<Object?> store,
  Object key,
  FutureOr<void> Function() body,
  Concurrency mode,
  Timing? timing,
  String? name,
  StackTrace? trace,
) {
  if (store._disposed) return Future<void>.value();
  final task = store._tasks[key] ??= _TaskState();
  if (timing == null) {
    return _runUnder(store, key, task, mode, body, name, trace);
  }
  final waiter = Completer<void>();
  final superseded = task.waiting;
  task.waiting = waiter;
  // An earlier call still waiting is replaced: it completes without
  // running.
  if (superseded != null && !superseded.isCompleted) superseded.complete();
  task.fire = () {
    task.fire = null;
    final waiting = task.waiting;
    task.waiting = null;
    waiting?.complete(_runUnder(store, key, task, mode, body, name, trace));
  };
  final pacer = task.pacer ??= _Pacer(timing, () => task.fire?.call(), () {
    // The window closed without running: a dropped trigger completes.
    task.fire = null;
    final waiting = task.waiting;
    task.waiting = null;
    if (waiting != null && !waiting.isCompleted) waiting.complete();
    _dropIdle(store, key, task);
  });
  pacer.timing = timing;
  pacer.trigger();
  return waiter.future;
}

/// Runs [body] for [key] now, under [mode].
Future<void> _runUnder(
  _StoreCore<Object?> store,
  Object key,
  _TaskState task,
  Concurrency mode,
  FutureOr<void> Function() body,
  String? name,
  StackTrace? trace,
) {
  if (store._disposed) return Future<void>.value();
  final Future<void> future;
  switch (mode) {
    case Concurrency.droppable:
      final running = task.inFlight;
      if (running != null) return running;
      future = store._start(body, name, trace).$2;
      task.inFlight = future;
    case Concurrency.restartable:
      future = store._restart(task, body, name, trace);
    case Concurrency.sequential:
      future = task.tail.then<void>((_) {
        if (store._disposed) return null;
        return store._start(body, name, trace).$2;
      });
      task.tail = _settled(future);
    case Concurrency.concurrent:
      future = store._start(body, name, trace).$2;
  }
  task.live++;
  unawaited(
    _settled(future).whenComplete(() {
      task.live--;
      if (identical(task.inFlight, future)) task.inFlight = null;
      _dropIdle(store, key, task);
    }),
  );
  return future;
}

/// Forgets [key]'s task state once nothing of it runs or waits, so keys
/// such as `(load, id)` do not pile up.
void _dropIdle(_StoreCore<Object?> store, Object key, _TaskState task) {
  if (task.live != 0 ||
      task.waiting != null ||
      task.timer != null ||
      task.inFlight != null ||
      !(task.pacer?.idle ?? true)) {
    return;
  }
  final tasks = store._extras?.tasks;
  if (tasks != null && identical(tasks[key], task)) tasks.remove(key);
}

/// `Store.flushPending`.
Future<void> _flushTask(_StoreCore<Object?> store, Object key) {
  final task = store._extras?.tasks[key];
  final waiting = task?.waiting;
  final fire = task?.fire;
  if (task == null || waiting == null || fire == null || store._disposed) {
    return Future<void>.value();
  }
  task.pacer?.cancel();
  fire();
  return waiting.future;
}

/// `Store.cancelPending`.
void _cancelTask(_StoreCore<Object?> store, Object key) {
  final task = store._extras?.tasks[key];
  if (task == null) return;
  task.stop(keepWindow: true);
  // A restartable or debounced run of this key keeps its place: the next
  // call must still cancel it, or its late result would win.
  final run = task.current;
  if (run != null && !run.cancelled) return;
  _dropIdle(store, key, task);
}
