part of '../core.dart';

/// A value computed from stores (or other [Derived]s), recomputed only when
/// something it read changes (FR-12). Readable like a store.
///
/// ```dart
/// late final total = Derived(() => cart.state.items.fold(0, (s, i) => s + i.price));
/// ```
///
/// It listens to its sources only while it has listeners itself, so an
/// unused [Derived] holds no subscriptions.
///
/// Hot reload: an edited formula shows at once with the state kept, an
/// inline closure included (debug builds). A closure that reads local
/// variables of an enclosing function keeps its old code until a hot
/// restart.
final class Derived<T> extends _Base<T> {
  /// Creates a derived value computed by the given function.
  ///
  /// [equals] decides when a new result counts as the same as the cached
  /// one (readers are then not notified); default `==`:
  /// `Derived(() => [...items.state], equals: listEquals)`.
  Derived(this._compute, {bool Function(T previous, T next)? equals}) {
    _tracker
      .._derived = this
      .._onAbort = _aborted;
    if (equals != null) _useEquals(this, equals);
    assert(_debugTrack(this));
  }

  // Debug-only registry of live derived values, for hot reload. Filled only
  // inside an `assert`, so profile and release builds never touch it.
  static final List<WeakReference<Derived<Object?>>> _debugLive = [];
  static int _debugPruneAt = 64;

  static bool _debugTrack(Derived<Object?> derived) {
    _debugLive.add(WeakReference(derived));
    if (_debugLive.length >= _debugPruneAt) {
      _debugPrune();
      final next = _debugLive.length * 2;
      _debugPruneAt = next < 64 ? 64 : next;
    }
    return true;
  }

  static void _debugPrune() => _debugLive.removeWhere((ref) {
    final derived = ref.target;
    return derived == null || derived._disposed;
  });

  /// After a hot reload: recompute every live derived value, so a compute
  /// that calls changed code (a method, getter or named function) shows the
  /// new result at once. An inline closure keeps the code it was created
  /// with (a Dart VM rule), so its edited text is then compiled again
  /// through the VM service and swapped in (`hot/inline_reload_io.dart`).
  static void _debugReassembleAll() {
    _debugPrune();
    for (final ref in List.of(_debugLive)) {
      ref.target?._debugReassemble();
    }
    assert(_debugReloadInline());
  }

  // The live derived values handed to the inline formula reload, indexed
  // by `_debugHotGet` and `_debugHotSwap`, which the reload calls through
  // the VM service (see `hot/inline_reload_io.dart`).
  static List<Derived<Object?>> _debugHot = const [];

  static bool _debugReloadInline() {
    reloadInlineFormulas(_debugHotList, _debugUseHot);
    return true;
  }

  // The live derived values, taken when a reload starts (a reload asked
  // for while one runs waits, and then takes its own list).
  static List<Object> _debugHotList() => [
    for (final ref in _debugLive)
      if (ref.target case final derived? when !derived._disposed) derived,
  ];

  // Set by the reload for as long as it runs, then emptied, so the list
  // keeps no Derived alive after it.
  static void _debugUseHot(List<Object> deriveds) =>
      _debugHot = [for (final d in deriveds) d as Derived<Object?>];

  // ignore: unused_element
  static Object? _debugHotGet(int index) =>
      index < _debugHot.length ? _debugHot[index]._compute : null;

  // ignore: unused_element
  static bool _debugHotSwap(int index, Object compute) =>
      index < _debugHot.length && _debugHot[index]._debugSwap(compute);

  /// Takes the new code of an inline formula after a hot reload; the
  /// cached value and the readers stay.
  bool _debugSwap(Object compute) {
    if (_disposed || compute is! Object? Function()) return false;
    _compute = compute is T Function() ? compute : () => compute() as T;
    _debugReassemble();
    return true;
  }

  void _debugReassemble() {
    if (_disposed || _computing) return;
    // A followed Derived in its error state: the new code may fix it, and
    // the followers hear the recovery (see [_store]).
    if (!_hasValue && !(_verifiedAt == _failedMark && _hasListeners)) return;
    if (!_hasListeners) {
      // Unwatched: recompute on the next read.
      _hasValue = false;
      _verifiedAt = -1;
      return;
    }
    try {
      _recompute();
    } catch (_) {
      // The new code throws: let the readers hit the error on their rebuild.
      // A new version, so tracking readers (Effect, Derived, Watch) run
      // again, not only plain listeners.
      _failed();
      _bits += _versionStep;
      _tick();
      _notify();
    }
  }

  // Not final: a hot reload may give an inline formula its new code.
  T Function() _compute;
  final Tracker _tracker = Tracker(_noop);

  // A computation that threw, ended by `_unwindTo` (see [_onSourceChanged]);
  // [error] is what it threw.
  void _aborted(Object? error, StackTrace? stackTrace) {
    _computing = false;
    _failed();
    final tracker = _tracker;
    if (tracker._holds) _releaseHeld(tracker, tracker._outer);
    // A new version, and the tracking readers (a Derived that catches this
    // error, an Effect, a Watch) run again and meet the error themselves.
    // The error itself is still reported by the caller; plain listeners
    // are not called (they hear the recovery, see [_store]).
    if (_disposed) return;
    final link = _link;
    final many = link is _Many ? link : null;
    final observer = link is _Dep ? link : many?.observer;
    final list = many?.observers;
    if (observer == null && list == null) return;
    _bits += _versionStep;
    _tick();
    if (error == null || stackTrace == null) {
      if (observer != null) {
        _callObserver(observer);
      } else if (list != null) {
        for (final dep in List.of(list)) {
          _callObserver(dep);
        }
      }
      return;
    }
    // While the readers run, a read of this Derived rethrows [error] (its
    // sources are unchanged, so computing again would only throw again),
    // and a reader that fails with that same error is not reported: the
    // caller reports it once. A Derived reader is then aborted with it in
    // turn, so a chain reports one error once and computes it once.
    _echoes.add((this, error, stackTrace));
    try {
      if (observer != null) {
        _callEchoing(observer, error);
      } else if (list != null) {
        for (final dep in List.of(list)) {
          _callEchoing(dep, error);
        }
      }
    } finally {
      _echoes.removeLast();
    }
  }

  /// The failures being handed to the readers of aborted Derived values
  /// (see [_aborted]): the Derived, its error and its trace.
  static final List<(Derived<Object?>, Object, StackTrace)> _echoes = [];

  /// [_callObserver] that does not report [error] again.
  static void _callEchoing(_Dep dep, Object error) {
    final saved = _current;
    try {
      dep._sourceChanged();
    } catch (thrown, stackTrace) {
      _unwindTo(saved, thrown, stackTrace);
      if (!identical(thrown, error)) {
        Zone.current.handleUncaughtError(thrown, stackTrace);
      }
    }
  }

  /// Rethrows the error this Derived is handing to its readers (see
  /// [_aborted]), when none of its sources changed since it threw.
  void _rethrowEcho() {
    for (final (derived, error, stackTrace) in _echoes) {
      if (identical(derived, this)) {
        bool stale;
        try {
          stale = _tracker.isStale;
        } catch (_) {
          stale = true;
        }
        if (!stale) Error.throwWithStackTrace(error, stackTrace);
        return;
      }
    }
  }

  /// After a computation threw: the cached value is out of date (its
  /// sources were already recorded at their new versions), so the next
  /// read computes again, and throws again while the error lasts.
  /// Marked with [_failedMark], so the value computed after it is a change
  /// that the followers hear (see [_store]).
  void _failed() {
    _hasValue = false;
    _verifiedAt = _failedMark;
  }

  /// [_verifiedAt] after a computation threw (the clock is never negative).
  static const int _failedMark = -2;

  late T _cache;

  /// When [_cache] is a collection cell's live view: that cell's version
  /// when it was cached, so an in-place change is seen although the view
  /// object stays the same.
  int _cacheVersion = 0;
  bool _hasValue = false;
  bool _computing = false;
  int _verifiedAt = -1;

  @override
  @pragma('vm:prefer-inline')
  T get state {
    assert(_current != null || _debugReadUntracked(this));
    _current?._read(this);
    // Fast path: verified since the last change anywhere. While computing
    // it is always behind, so a self-read still reaches the check in [peek].
    if (_verifiedAt == _clockNow) return _cache;
    return peek;
  }

  @override
  T get peek {
    if (_computing) {
      throw StateError('Derived<$T> reads itself while computing.');
    }
    _ensureFresh();
    return _cache;
  }

  @override
  void _ensureFresh() {
    if (_disposed) {
      if (_hasValue) return;
      throw StateError('Derived<$T> was disposed before it was read.');
    }
    if (_computing) return;
    final now = _clockNow;
    if (_hasValue && _verifiedAt == now) return;
    if (_echoes.isNotEmpty && !_hasValue) _rethrowEcho();
    if (!_hasValue || _sourcesStale()) {
      _recompute();
    } else {
      _verifiedAt = now;
    }
  }

  /// [Tracker.isStale], where a source that throws while it is checked (a
  /// [Derived] whose own compute fails) counts as a change: the compute
  /// then meets the error itself, and may catch it.
  bool _sourcesStale() {
    try {
      return _tracker.isStale;
    } catch (_) {
      return true;
    }
  }

  @override
  void _onFirstListener() {
    // A compute that throws is not rethrown here: the reader saw (or will
    // see) the error on its own read, and the follower stays subscribed to
    // what the computation read, so it hears the recovery. Rethrowing
    // would end, say, an Effect whose body caught the error.
    // The first follower comes after the error: what it reads now is a
    // catch-up, not a recovery it hears (F1).
    if (_verifiedAt == _failedMark) _verifiedAt = -1;
    try {
      if (!_hasValue) {
        _recompute();
      } else if (_tracker.isStale) {
        final link = _link;
        if (link is _Dep || link is _Many && link.observer != null) {
          _recompute();
        } else {
          // The first follower is a listener: it hears only changes made
          // after it was added, not this catching up (F1). Without a value
          // the recompute stores the new one without notifying.
          _hasValue = false;
          _recompute();
        }
      } else {
        _tracker.subscribe();
      }
    } catch (_) {
      // [_recompute] marked the value out of date and subscribed; when the
      // throw came from a deeper Derived in the staleness check, nothing
      // did yet: do it here, so the follower hears the recovery.
      _failed();
      _tracker.subscribe();
    }
  }

  @override
  void _onNoListeners() => _tracker.unsubscribe();

  @override
  void dispose() {
    _tracker.unsubscribe();
    super.dispose();
    if (_anyDisposeHook) _runDisposeHooks(this); // closes its `stream`
  }

  // Called only by the tracker's listener, so always inside `_notifyNow`,
  // which cleans up if the computation throws.
  @pragma('vm:prefer-inline')
  void _onSourceChanged() {
    if (_computing || _disposed) return;
    final startedAt = _clockNow;
    _computing = true;
    final tracker = _tracker;
    final value = tracker._trackUnguarded(_compute);
    _computing = false;
    _store(value, startedAt, null);
    if (tracker._holds) _releaseHeld(tracker, tracker._outer);
  }

  /// Brings the value up to date because it was read (a pull). Inside
  /// another run (a [Derived] computing, an `Effect`, a `Watch` build) a
  /// change is not notified at once: see [Tracker._holds].
  void _recompute() {
    final startedAt = _clockNow;
    final outer = _current ?? _untrackedOuter;
    final tracker = _tracker;
    final T value;
    _computing = true;
    try {
      value = tracker.track(_compute, subscribe: _hasListeners);
    } catch (_) {
      _computing = false;
      _failed();
      if (tracker._holds) _releaseHeld(tracker, outer);
      rethrow;
    }
    _computing = false;
    _store(value, startedAt, outer);
    if (tracker._holds) _releaseHeld(tracker, outer);
  }

  /// Stores a computed [value]. When it changed, notifies now, or, with an
  /// [outer] run open, queues the notification for that run's end.
  @pragma('vm:prefer-inline')
  void _store(T value, int startedAt, Tracker? outer) {
    final hadValue = _hasValue;
    // A value again after an error is a change the followers hear, also
    // when a read brings it before the push does (only the F1 catch-up of
    // a first follower stays silent, see [_onFirstListener]).
    final notifies = hadValue || _verifiedAt == _failedMark;
    _verifiedAt = startedAt;
    if (hadValue &&
        (_bits & _hookFlag != 0 && _customEquals != null
            ? (_customEquals![this]! as bool Function(T, T))(_cache, value)
            : value == _cache)) {
      // A live view is the same object before and after its cell changes.
      if (value is! _LiveView || value._ownerVersion == _cacheVersion) {
        return;
      }
    }
    if (value is _LiveView) _cacheVersion = value._ownerVersion;
    _cache = value;
    _hasValue = true;
    _bits += _versionStep;
    assert(hadValue || _debugDerivedReadSomething(this));
    if (notifies) {
      // Notified now, or queued again for a later round, with the latest
      // value: a notification still queued in the round being sent is the
      // same change (FR-20).
      _unqueueFlushing(this);
      if (outer == null) {
        _notify();
      } else {
        _pendingNotify.add(this);
        outer._holds = true;
        _releaseHeldHook = _releaseHeld;
        // The reader recorded this read (`state`) before the catch-up: give
        // it the new version, so the held notification does not rerun it.
        final deps = outer._deps;
        final last = outer._touched - 1;
        if (last >= 0 && last < deps.length) {
          final dep = deps[last];
          if (identical(dep.source, this)) dep.version = _version;
        }
      }
    }
  }
}

/// [_releaseHeld], set by the only code that starts a hold, so that
/// `Tracker._end` keeps no path to it in an app that never holds.
void Function(Tracker tracker, Tracker? outer)? _releaseHeldHook;

/// Ends [tracker]'s hold (see [Tracker._holds]) once its run is over and,
/// for a [Derived], its value stored: hands the queued notifications to
/// [outer], the run it was called from, or sends them when none is open
/// (inside a batch they stay queued for the batch's end).
void _releaseHeld(Tracker tracker, Tracker? outer) {
  tracker._holds = false;
  outer ??= _untrackedOuter;
  if (outer != null) {
    outer._holds = true;
    return;
  }
  if (_batchDepth > 0) return;
  _flushPendingNotify();
}

void _noop() {}
