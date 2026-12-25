part of '../core.dart';

// Reactive building blocks next to `Derived` and `Effect`: `untracked`,
// `reaction` (and `Store.listen`), effect cleanups, `Linked`, `Source`
// and `Atom`. None of them adds anything to a plain store.

/// Runs [body] without subscribing the surrounding `Watch`, `Derived`,
/// `Effect` or reaction to anything [body] reads, and returns its result.
///
/// ```dart
/// effect(() {
///   final q = query.state;                         // followed
///   untracked(() => log(q, cart.state, user.state)); // not followed
/// });
/// ```
R untracked<R>(R Function() body) => _untracked(body);

// ---- Effect cleanup ----

/// The [Effect] whose body is running right now, for [onCleanup].
Effect? _runningEffect;

/// Registers [cleanup] with the running effect body: it runs before the
/// body runs again and when the effect is disposed. For timers,
/// subscriptions and controllers the body opens.
///
/// ```dart
/// effect(() {
///   final every = interval.state;
///   final timer = Timer.periodic(every, (_) => refresh());
///   onCleanup(timer.cancel);
/// });
/// ```
///
/// Throws a [StateError] outside an effect body.
void onCleanup(void Function() cleanup) {
  final effect = _runningEffect;
  if (effect == null) {
    throw StateError(
      'Lucia: onCleanup() was called outside an effect body. Call it inside '
      'effect(() { ... }) or Effect(() { ... }).',
    );
  }
  (effect._cleanups ??= []).add(cleanup);
}

/// Runs and forgets [effect]'s registered cleanups, newest first.
void _runCleanups(Effect effect) {
  final cleanups = effect._cleanups;
  if (cleanups == null) return;
  effect._cleanups = null;
  for (final cleanup in cleanups.reversed) {
    try {
      cleanup();
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}

// ---- Reactions ----

/// Follows what [watch] reads and calls [then] with the previous and the
/// new result each time the result changes (`!=`). Unlike an [Effect],
/// [then] does not run at first (unless [now] is true, then it gets the
/// first result as both values) and what [then] reads is not followed.
///
/// With [debounce], [then] runs only once the result has stopped changing
/// for that long, with the result from before the burst and the last one.
///
/// ```dart
/// final sub = reaction(() => auth.state, (was, now) {
///   if (was != null && now == null) cart.clear();
/// });
/// // later
/// sub.dispose();
/// ```
///
/// Inside a store use `listen(...)`, which is disposed with the store.
Disposable reaction<R>(
  R Function() watch,
  void Function(R previous, R next) then, {
  bool now = false,
  Duration? debounce,
}) => _Reaction<R>(watch, then, now, debounce);

final class _Reaction<R> implements Disposable {
  _Reaction(this._watch, this._then, bool now, this._debounce) {
    _tracker = Tracker(_onStale);
    try {
      _value = _tracker.track(_watch);
      if (now) {
        final first = _value;
        _untracked(() => _then(first, first));
      }
    } catch (_) {
      // Nobody gets this reaction to dispose: stop following now.
      dispose();
      rethrow;
    }
  }

  final R Function() _watch;
  final void Function(R previous, R next) _then;
  final Duration? _debounce;
  late final Tracker _tracker;
  late R _value;
  bool _disposed = false;
  Timer? _timer;
  bool _pending = false;
  late R _before;

  void _onStale() {
    if (_disposed) return;
    final next = _tracker.track(_watch);
    final previous = _value;
    if (next == previous) return;
    _value = next;
    final debounce = _debounce;
    if (debounce == null) {
      _untracked(() => _then(previous, next));
      return;
    }
    if (!_pending) {
      _pending = true;
      _before = previous;
    }
    _timer?.cancel();
    _timer = Timer(debounce, _fire);
  }

  void _fire() {
    _timer = null;
    if (!_pending || _disposed) return;
    _pending = false;
    final previous = _before;
    final next = _value;
    if (previous == next) return;
    _untracked(() => _then(previous, next));
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _timer = null;
    _tracker.unsubscribe();
  }
}

/// `Store.listen`: [reaction] whose [then] counts as the action `listen`
/// under a strict [Lucia.actionRule], like a store's own `effect`.
Disposable _storeListen<R>(
  R Function() watch,
  void Function(R previous, R next) then,
  bool now,
  Duration? debounce,
) => _Reaction<R>(
  watch,
  (previous, next) =>
      Lucia._actionRule != null && Zone.current[_actionKey] == null
      ? runZoned(
          () => then(previous, next),
          zoneValues: {_actionKey: const _Action('listen', null)},
        )
      : then(previous, next),
  now,
  debounce,
);

// ---- Linked ----

/// A value anyone may set, like a [Cell], that is computed from other
/// stores and recomputed (dropping local edits) whenever what [compute]
/// read changes. The signals `linkedSignal`.
///
/// ```dart
/// final sizes = Cell(['S', 'M', 'L']);
/// final selected = Linked(() => sizes.state.first);
/// selected.set('L');          // the user's choice
/// sizes.set(['XS', 'S']);     // selected is back to 'XS'
/// ```
///
/// It follows its sources from creation until [dispose]; inside a store,
/// `late final selected = own(Linked(() => ...));`.
final class Linked<T> extends Store<T> {
  /// Creates a linked value seeded and re-seeded by [compute]; [label]
  /// names it in DevTools.
  factory Linked(T Function() compute, {String? label}) {
    late final Linked<T> linked;
    final tracker = Tracker(() => linked._sourceChanged());
    final T initial;
    try {
      initial = tracker.track(compute);
    } catch (_) {
      // No Linked comes out: stop following what compute read.
      tracker.unsubscribe();
      rethrow;
    }
    return linked = Linked._(compute, tracker, initial, label);
  }

  Linked._(this._compute, this._tracker, T initial, String? label)
    : super(initial, label: label);

  final T Function() _compute;
  final Tracker _tracker;

  void _sourceChanged() {
    if (_disposed) return;
    final T next;
    try {
      next = _tracker.track(_compute);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace, 'linked');
      return;
    }
    _set(next, null, 'linked');
  }

  /// Replaces the value until a source of [compute] changes.
  @override
  void set(T value) => _set(value, null, 'set');

  /// Replaces the value with `change(value)` until a source changes.
  @override
  void update(T Function(T state) change) => _updateCell(change);

  /// The value: reading subscribes like [state], writing is [set].
  T get value => state;
  set value(T value) => set(value);

  @override
  void dispose() {
    _tracker.unsubscribe();
    super.dispose();
  }
}

// ---- Custom sources ----

/// Makes any outside value readable like a store: `Watch`, `Derived`,
/// `Effect` and reactions that read it follow it. The MobX `Atom` / custom
/// signal, for sensors, platform channels and other packages' objects.
///
/// [read] returns the current value. [subscribe] starts listening to the
/// outside source and calls `changed` on every change; it returns a
/// function that stops listening. It is called when the first reader
/// arrives and stopped when the last one leaves.
///
/// ```dart
/// final battery = Source<int>(
///   read: () => device.batteryLevel,
///   subscribe: (changed) {
///     final sub = device.onBatteryChanged.listen((_) => changed());
///     return sub.cancel;
///   },
/// );
/// Watch((_) => Text('${battery.state}%'));
/// ```
///
/// While nothing follows it, reading it calls [read] each time.
final class Source<T> extends _Base<T> {
  /// Creates a source; [label] names it in DevTools.
  Source({
    required T Function() read,
    required void Function() Function(void Function() changed) subscribe,
    String? label,
  }) : _read = read,
       _subscribe = subscribe {
    if (label != null) _labels[this] = label;
  }

  final T Function() _read;
  final void Function() Function(void Function() changed) _subscribe;
  void Function()? _stop;
  late T _last;
  bool _hasLast = false;

  @override
  T get state {
    try {
      _ensureFresh();
    } catch (_) {
      // Still follow it: the reader hears when [read] works again.
      _current?._read(this);
      rethrow;
    }
    return super.state;
  }

  @override
  T get peek {
    _ensureFresh();
    return _last;
  }

  @override
  void _ensureFresh() {
    if (_disposed) {
      if (_hasLast) return;
      throw StateError('Source<$T> was disposed before it was read.');
    }
    // Subscribed: [changed] keeps it current (once a read has worked and
    // no later read failed).
    if (_stop != null && _hasLast && !_readFailed) return;
    final T value;
    try {
      value = _read();
    } catch (_) {
      // A follower meets this error: it hears when [read] works again.
      if (_stop != null) _readFailed = true;
      rethrow;
    }
    _take(value, notify: false);
  }

  /// Whether a follower met a failed [read] and no value came since: the
  /// first value is then a change it hears, also when a read (not
  /// `changed`) brings it.
  bool _readFailed = false;

  /// Takes [value]; a different value is a change.
  void _take(T value, {required bool notify}) {
    if (!_hasLast) {
      _last = value;
      _hasLast = true;
      final recovered = _readFailed;
      _readFailed = false;
      // A reader that saw [read] fail hears that it works now.
      if (!notify) {
        // Only the first follower's silent catch-up (F1) stays silent.
        if (!recovered) return;
        _bits += _versionStep;
        _tick();
        _notifyAfterRun();
        return;
      }
    } else {
      final recovered = _readFailed;
      _readFailed = false;
      if (value == _last && !recovered) return;
      _last = value;
      if (!notify && recovered) {
        // A reader that saw a later [read] fail hears that it works now.
        _bits += _versionStep;
        _tick();
        _notifyAfterRun();
        return;
      }
    }
    _bits += _versionStep;
    _tick();
    if (notify) _notify();
  }

  /// Notifies now or, inside a run (a `Watch` build, an `Effect`, a
  /// [Derived] computing), when that run ends, as a [Derived] does.
  void _notifyAfterRun() {
    final outer = _current ?? _untrackedOuter;
    if (outer == null) {
      _notify();
      return;
    }
    _pendingNotify.add(this);
    outer._holds = true;
    _releaseHeldHook = _releaseHeld;
  }

  void _changed() {
    if (_disposed) return;
    final T value;
    try {
      value = _read();
    } catch (_) {
      // Not thrown into the outside source's callback: readers are told,
      // and reading [state] then meets this error; they hear when [read]
      // works again.
      if (_stop == null) return;
      _readFailed = true;
      _bits += _versionStep;
      _tick();
      _notify();
      return;
    }
    _take(value, notify: true);
  }

  @override
  void _onFirstListener() {
    try {
      _ensureFresh();
    } catch (_) {
      // The reader already got this error; still start listening, so a
      // later change reaches it.
      _readFailed = true;
    }
    _stop = _subscribe(_changed);
  }

  @override
  void _onNoListeners() {
    _readFailed = false;
    final stop = _stop;
    _stop = null;
    stop?.call();
  }

  /// Stops listening to the outside source. Reads keep the last value.
  @override
  void dispose() {
    if (_disposed) return;
    _onNoListeners();
    super.dispose();
    if (_anyDisposeHook) _runDisposeHooks(this); // closes its `stream`
  }
}

/// The lowest-level observable: something that says when it is read and
/// when it changed, for building your own observable types (MobX `Atom`).
///
/// ```dart
/// class Clock {
///   final _atom = Atom(onObserved: _start, onUnobserved: _stop);
///   DateTime get now { _atom.reportRead(); return _now; }
///   void _tick() { _now = DateTime.now(); _atom.reportChanged(); }
/// }
/// ```
final class Atom implements Disposable {
  /// Creates an atom. [onObserved] runs when the first reader starts
  /// following it, [onUnobserved] when the last one stops.
  Atom({void Function()? onObserved, void Function()? onUnobserved})
    : _node = _AtomNode(onObserved, onUnobserved);

  final _AtomNode _node;

  /// Call where the value is read: the running `Watch`, `Derived`,
  /// `Effect` or reaction starts following this atom.
  void reportRead() => _current?._read(_node);

  /// Call after the value changed: everyone following this atom updates.
  void reportChanged() {
    final node = _node;
    if (node._disposed) return;
    node._bits += _versionStep;
    _tick();
    node._notify();
  }

  /// Whether anything follows this atom.
  bool get isObserved => _node._hasListeners;

  /// Whether [dispose] has been called.
  bool get isDisposed => _node._disposed;

  /// Drops every follower; later [reportChanged] calls do nothing.
  @override
  void dispose() {
    if (_node._hasListeners) _node.onUnobserved?.call();
    _node.dispose();
    if (_anyDisposeHook) _runDisposeHooks(_node);
  }
}

final class _AtomNode extends _Base<void> {
  _AtomNode(this.onObserved, this.onUnobserved);
  final void Function()? onObserved;
  final void Function()? onUnobserved;

  @override
  void get peek {}

  @override
  void _onFirstListener() => onObserved?.call();

  @override
  void _onNoListeners() => onUnobserved?.call();
}

// ---- Debug checks ----

/// Whether [tracker]'s last run read no store, derived value or source.
/// For `flutter_lucia`'s debug warning on a `Watch` that reads nothing;
/// not exported from `lucia.dart`.
bool debugTrackerReadNothing(Tracker tracker) => tracker._deps.isEmpty;

/// Derived values already warned about for reading nothing.
final Expando<bool> _warnedNoReads = Expando('lucia.warnedNoReads');

/// For `assert(...)` after a [Derived]'s first computation: warns once
/// when it read nothing, so it can never change (MobX
/// `warnWhenNoObservables`).
bool _debugDerivedReadSomething(Derived<Object?> derived) {
  if (derived._tracker._deps.isNotEmpty) return true;
  if (_warnedNoReads[derived] ?? false) return true;
  _warnedNoReads[derived] = true;
  Lucia.logger.w(
    'Lucia: ${derived.runtimeType} read no store while computing, so it '
    'will never change. Read a store with .state inside the function, '
    'or use a plain value instead.',
  );
  return true;
}

// ---- Re-created objects ----

/// An object (usually a store) made from other stores, and made again
/// whenever a store that `create` read changes: the old one is disposed
/// first (when it is a [Disposable]) and readers are notified. Provider's
/// `ProxyProvider`, a Riverpod provider rebuilt by `ref.watch`.
///
/// ```dart
/// final auth = Cell<String?>('ana');
/// final cart = DerivedStore(() => CartStore(userId: auth.state));
///
/// Watch((_) => Text('${cart.state.state.length} items')); // follows both
/// auth.set('ben'); // the old CartStore is disposed, a new one is made
/// ```
///
/// Only what `create` reads directly decides when to re-create (the
/// store's own effects follow their reads separately); read something
/// with `peek` or `untracked` to leave it out. The object is made on first
/// read (or when a plain listener or a `stream` listener is added), and
/// again on the first read after a change (at once while a plain listener
/// is attached). [dispose] disposes the current object.
final class DerivedStore<T extends Object> extends _Base<T> {
  /// Creates a re-creating holder for what `create` makes; [label] names
  /// it in DevTools.
  DerivedStore(this._create, {String? label}) {
    if (label != null) _labels[this] = label;
  }

  final T Function() _create;
  late final Tracker _tracker = Tracker(_sourceChanged);
  T? _object;
  bool _building = false;

  /// True after `create` threw, until a source it read changes.
  bool _failed = false;

  @override
  T get peek {
    final object = _object;
    if (object != null) return object;
    if (_disposed) {
      throw StateError('DerivedStore<$T> was disposed before it was read.');
    }
    if (_building) {
      throw StateError('DerivedStore<$T> reads itself while creating.');
    }
    _building = true;
    try {
      final T created;
      try {
        created = _tracker.track(_create);
      } catch (_) {
        _failed = true; // readers are told when a source it read changes
        rethrow;
      }
      _failed = false;
      _object = created;
      return created;
    } finally {
      _building = false;
    }
  }

  void _sourceChanged() {
    final old = _object;
    if (_disposed || (old == null && !_failed)) return;
    _failed = false;
    _object = null;
    _tracker.unsubscribe();
    if (old is Disposable) old.dispose();
    _bits += _versionStep;
    _tick();
    _notify();
    // Plain listeners may not read it again: re-create it now so the next
    // change of create's inputs still reaches them.
    if (!_disposed && _object == null && _hasPlainListeners) _follow();
  }

  bool get _hasPlainListeners {
    if (_listener != null) return true;
    final link = _link;
    return link is _Many && link.listeners != null;
  }

  /// Creates the object (if needed) so create's inputs are followed. An
  /// error is not rethrown: create's inputs are still followed, so a
  /// later change reaches the listener, which reads the error itself.
  void _follow() {
    if (_object != null || _failed || _building) return;
    try {
      peek;
    } catch (_) {
      // Reported to whoever reads it.
    }
  }

  /// Also creates the object when nothing read it yet, so [stream] and
  /// plain listeners hear the changes of what `create` reads.
  @override
  void addListener(void Function() listener) {
    super.addListener(listener);
    if (!_disposed) _follow();
  }

  /// Disposes the current object (when it is a [Disposable]) and stops
  /// following the stores `create` read.
  @override
  void dispose() {
    if (_disposed) return;
    _tracker.unsubscribe();
    final old = _object;
    super.dispose();
    if (old is Disposable) old.dispose();
    if (_anyDisposeHook) _runDisposeHooks(this); // closes its `stream`
  }
}
