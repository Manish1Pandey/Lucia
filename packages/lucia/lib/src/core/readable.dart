part of '../core.dart';

/// Something that holds resources and must be disposed. A `Scope` (from
/// `flutter_lucia`) disposes every [Disposable] it created. Implement it on
/// your own services too.
abstract interface class Disposable {
  /// Releases resources.
  void dispose();
}

/// Something holding a value that can be read and listened to:
/// a [Store] or a [Derived].
abstract interface class Readable<T> implements Disposable {
  /// The current value. Reading it inside a `Watch`, `React` or [Derived]
  /// subscribes the reader to changes.
  T get state;

  /// The current value, without subscribing the reader.
  T get peek;

  /// Reads one slice of [state]. Inside a `Watch`, `React` or [Derived] the
  /// reader is notified only when this slice changes (FR-10).
  R select<R>(R Function(T state) selector);

  /// Calls [listener] after every change.
  void addListener(void Function() listener);

  /// Stops calling [listener].
  void removeListener(void Function() listener);

  /// Whether [dispose] has been called.
  bool get isDisposed;

  /// Releases resources. Further changes are ignored.
  @override
  void dispose();
}

int _batchDepth = 0;
Set<_Base<Object?>> _pendingNotify = {};

/// The rounds of [_pendingNotify] being sent by [_flushPendingNotify],
/// innermost last. A listener can open a nested batch whose end sends its
/// own round while outer rounds are still being sent, so a [Derived] that
/// notifies on its own meanwhile (its push path) is taken out of every one
/// of them and is not notified a second time (FR-20).
final List<Set<_Base<Object?>>> _flushingRounds = [];

/// Takes [source] out of every round still being sent (see
/// [_flushingRounds]).
void _unqueueFlushing(_Base<Object?> source) {
  for (final round in _flushingRounds) {
    round.remove(source);
  }
}

/// Sends the queued notifications, in rounds, until none are left.
void _flushPendingNotify() {
  while (_pendingNotify.isNotEmpty) {
    final round = _pendingNotify;
    _pendingNotify = {};
    final sources = round.toList();
    _flushingRounds.add(round);
    try {
      for (final source in sources) {
        if (round.remove(source)) source._notifyNow();
      }
    } finally {
      _flushingRounds.removeLast();
    }
  }
}

/// Runs [body] and notifies listeners once per changed store when it ends,
/// instead of once per change (FR-20). Nested batches flush at the
/// outermost end. Values read inside [body] are always current.
R batch<R>(R Function() body) {
  // Inside a batch, changes leave the stores' fast path (which notifies
  // at once) so they can be queued.
  if (_batchDepth++ == 0) _refreshSlowSet();
  try {
    return body();
  } finally {
    _batchDepth--;
    if (_batchDepth == 0) {
      _refreshSlowSet();
      _flushPendingNotify();
    }
  }
}

/// Called when the last listener or observer of a source leaves
/// (`StoreRef` auto-dispose, FR-74). Rare, so kept out of every source's
/// fields.
final Expando<void Function()> _whenUnwatched = Expando('lucia.unwatched');
bool _anyWhenUnwatched = false;

// [_Base._bits]: the low [_flagBits] bits are flags, the rest counts
// changes (the version). Flags are set once each, by adding them. One field instead of two keeps a store at 64
// bytes, the size of a bare `ChangeNotifier`.
const int _disposedFlag = 1;
const int _persistFlag = 2;
const int _undoFlag = 4;

/// Set on a store that needs its change hooks run (`StoreHooks`, custom
/// `equals`, collection change listeners, see `hooks.dart`) and on a
/// [Derived] with custom `equals`. Clear on plain stores, so their change
/// path never looks for hooks.
const int _hookFlag = 8;

/// Set, once, on a source the first time a tracker reads it. On dart2wasm
/// and dart2js a plain change on a store's fast path bumps the shared
/// [_ChangeClock] only on such a source, and so does [ListCell.add]
/// everywhere: a [Derived] can depend only on sources some tracker has
/// read, so a change to any other store cannot make a verified Derived
/// stale. (Other VM fast paths still bump on every change.)
const int _readFlag = 16;

/// Set on a wasm `Cell` while its int value is in `_IntCell._iv` and its
/// `_value` is stale (see `_IntCell._sync`). Kept here rather than in a
/// field of its own: the cell object stays one field smaller.
const int _dirtyFlag = 32;
const int _flagBits = 6;
const int _flagMask = (1 << _flagBits) - 1;

/// The flags that send a store change to its slow path.
const int _slowMask = _disposedFlag | _persistFlag | _undoFlag | _hookFlag;

/// What one change adds to [_Base._bits].
const int _versionStep = 1 << _flagBits;

/// Everything of a source beyond its one listener and its one observer:
/// lists once a kind has two or more, the observer while it shares the
/// source with a listener or with store extras, and the store extras.
/// Allocated then, so a source with one listener or one observer is one
/// 48-byte object.
final class _Many {
  /// Two or more listeners, in the order they were added; else null.
  List<void Function()>? listeners;

  /// The one observer, while there is exactly one; else null.
  _Dep? observer;

  /// Two or more observers, in the order they were added; else null.
  List<_Dep>? observers;

  /// A store's task bookkeeping, owned resources and cached logger.
  _StoreExtras? extras;

  /// Whether this holder carries nothing but [observer] (or nothing).
  bool get _onlyObserver =>
      listeners == null && observers == null && extras == null;
}

/// Shared listener, version and tracking plumbing.
///
/// Kept small: a store with one listener or one observer is one 48-byte
/// object (three fields here and the value; a bare `ChangeNotifier` is 64
/// bytes). The one listener lives in [_listener]; [_link] holds the one
/// observer when there is nothing else, or a [_Many] for everything rarer.
abstract class _Base<T> implements Readable<T> {
  /// The version (bits from [_flagBits] up) and the flags: [_disposedFlag],
  /// and for stores [_persistFlag] / [_undoFlag]. Flags all clear means a
  /// store change can take the fast path.
  int _bits = 0;

  /// The one listener, while there is one; with two or more they are in
  /// [_Many.listeners] and this is null.
  void Function()? _listener;

  /// Null; or the one observer (Derived, Watch, React, Effect) when the
  /// source has nothing else besides [_listener]; or a [_Many]. Observers
  /// are called directly instead of through a closure, which keeps the
  /// change path short enough for the VM to optimize. `_Dep` and `_Many`
  /// are final classes, so telling them apart is one class-id compare.
  Object? _link;

  /// Counts accepted changes (in steps of [_versionStep]); trackers only
  /// compare it for equality. Arithmetic rather than a shift: web numbers
  /// keep all 53 bits that way, where bit operations keep only 32.
  @pragma('vm:prefer-inline')
  int get _version => _bits - (_bits & _flagMask);

  bool get _disposed => _bits & _disposedFlag != 0;

  /// Brings the value up to date before it is compared (no-op for stores).
  void _ensureFresh() {}

  /// Called when the first listener or observer is added.
  void _onFirstListener() {}

  /// Called when the last listener or observer is removed.
  void _onNoListeners() {}

  @override
  T get state {
    assert(_current != null || _debugReadUntracked(this));
    _current?._read(this);
    return peek;
  }

  @override
  R select<R>(R Function(T state) selector) {
    final tracker = _current;
    assert(tracker != null || _debugReadUntracked(this));
    final R value;
    try {
      value = _untracked(() => selector(peek));
    } catch (_) {
      // Still follow this source, as `state` does, so the reader runs
      // again once it recovers (a failing Source, Derived or DerivedStore,
      // or a selector that throws on the current value).
      tracker?._read(this);
      rethrow;
    }
    tracker?._select(this, () => selector(peek), value);
    return value;
  }

  @override
  bool get isDisposed => _disposed;

  bool get _hasListeners {
    if (_listener != null) return true;
    final link = _link;
    if (link is _Many) {
      return link.listeners != null ||
          link.observer != null ||
          link.observers != null;
    }
    return link != null;
  }

  /// How many listeners and observers follow this source.
  int get _listenerCount {
    final link = _link;
    final many = link is _Many ? link : null;
    final listeners = _listener != null ? 1 : (many?.listeners?.length ?? 0);
    final observers = link is _Dep
        ? 1
        : many?.observer != null
        ? 1
        : (many?.observers?.length ?? 0);
    return listeners + observers;
  }

  /// The [_Many] holder, created (keeping a lone observer) if absent.
  _Many get _holder {
    final link = _link;
    if (link is _Many) return link;
    final many = _Many()..observer = link as _Dep?;
    _link = many;
    return many;
  }

  /// Puts a holder that only keeps a lone observer (or nothing) back
  /// into [_link], so the change path stays the short one.
  void _compact(_Many many) {
    if (many._onlyObserver) _link = many.observer;
  }

  @override
  void addListener(void Function() listener) {
    if (_disposed) return;
    final first = !_hasListeners;
    final link = _link;
    final list = link is _Many ? link.listeners : null;
    if (list != null) {
      list.add(listener);
    } else {
      final only = _listener;
      if (only == null) {
        _listener = listener;
      } else {
        _listener = null;
        _holder.listeners = [only, listener];
      }
    }
    if (first) _onFirstListener();
  }

  @override
  void removeListener(void Function() listener) {
    final link = _link;
    final list = link is _Many ? link.listeners : null;
    if (list != null) {
      if (!list.remove(listener)) return;
      if (list.length == 1) {
        _listener = list[0];
        final many = link! as _Many;
        many.listeners = null;
        _compact(many);
      }
    } else if (_listener == listener) {
      _listener = null;
    } else {
      return;
    }
    if (!_hasListeners) _unwatched();
  }

  void _addObserver(_Dep dep) {
    if (_disposed) return;
    final first = !_hasListeners;
    final link = _link;
    if (link == null) {
      _link = dep;
    } else {
      final many = _holder;
      final list = many.observers;
      if (list != null) {
        list.add(dep);
      } else {
        final only = many.observer;
        if (only == null) {
          many.observer = dep;
        } else {
          many.observer = null;
          many.observers = [only, dep];
        }
      }
    }
    if (first) _onFirstListener();
  }

  void _removeObserver(_Dep dep) {
    final link = _link;
    if (identical(link, dep)) {
      _link = null;
    } else if (link is _Many) {
      final list = link.observers;
      if (list != null) {
        if (!list.remove(dep)) return;
        if (list.length == 1) {
          link.observer = list[0];
          link.observers = null;
        }
      } else if (identical(link.observer, dep)) {
        link.observer = null;
      } else {
        return;
      }
      _compact(link);
    } else {
      return;
    }
    if (!_hasListeners) _unwatched();
  }

  void _unwatched() {
    _onNoListeners();
    if (_anyWhenUnwatched) _whenUnwatched[this]?.call();
  }

  @pragma('vm:prefer-inline')
  void _notify() {
    if (_batchDepth > 0) {
      assert(_debugChanged(this));
      _pendingNotify.add(this);
      return;
    }
    _notifyUnbatched();
  }

  /// [_notify] for callers that already know no batch is open: the store
  /// fast paths, taken only while `_slowSet` is false. One listener or one
  /// observer alone (the usual case) is called directly.
  @pragma('vm:prefer-inline')
  @pragma('wasm:prefer-inline') // measured: wasm change one 8.9 -> 8.2 ns
  void _notifyUnbatched() {
    assert(_debugChanged(this));
    final link = _link;
    final listener = _listener;
    if (link == null) {
      if (listener != null) _callListener(listener);
    } else if (listener == null && link is _Dep) {
      _callObserver(link);
    } else {
      _notifyNow();
    }
  }

  /// Notifies everyone that follows this source now: observers first, then
  /// listeners, each in the order they were added. Each kind is a
  /// snapshot taken just before it is called: one added meanwhile is
  /// called from the next change, one removed meanwhile still gets this one.
  void _notifyNow() {
    // Each call is guarded by [_callObserver] / [_callListener]: a throwing
    // follower is reported and the others still run.
    final link = _link;
    final many = link is _Many ? link : null;
    final observer = link is _Dep ? link : many?.observer;
    if (observer != null) {
      _callObserver(observer);
    } else {
      final list = many?.observers;
      if (list != null) {
        for (final dep in List.of(list)) {
          _callObserver(dep);
        }
      }
    }
    final listener = _listener;
    if (listener != null) {
      _callListener(listener);
    } else {
      final after = _link;
      final list = after is _Many ? after.listeners : null;
      if (list != null) {
        for (final listener in List.of(list)) {
          _callListener(listener);
        }
      }
    }
  }

  @override
  @pragma('vm:prefer-inline')
  void dispose() {
    // Added, not or-ed in: on the web `|` would drop the count's high bits.
    if (_bits & _disposedFlag == 0) _bits += _disposedFlag;
    _listener = null;
    final link = _link;
    if (link is _Many && link.extras != null) {
      // A store's extras outlive it: its tasks may still finish.
      link
        ..listeners = null
        ..observer = null
        ..observers = null;
    } else {
      _link = null;
    }
  }
}

@pragma('vm:prefer-inline')
void _callObserver(_Dep dep) {
  final saved = _current;
  try {
    dep._sourceChanged();
  } catch (error, stackTrace) {
    if (_isJs) {
      _followerFailed(saved, error, stackTrace);
    } else {
      _unwindTo(saved, error, stackTrace);
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}

@pragma('vm:prefer-inline')
void _callListener(void Function() listener) {
  final saved = _current;
  try {
    listener();
  } catch (error, stackTrace) {
    if (_isJs) {
      _followerFailed(saved, error, stackTrace);
    } else {
      _unwindTo(saved, error, stackTrace);
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}

/// What [_callObserver] and [_callListener] do on dart2js when the
/// follower threw: ends the runs it left open and reports the error. Out
/// of line there, so the inlined call stays small (V8 inlines by code
/// size); the VM and dart2wasm keep it inline (same AOT code as before).
@pragma('vm:never-inline')
@pragma('dart2js:never-inline')
@pragma('wasm:never-inline')
void _followerFailed(Tracker? saved, Object error, StackTrace stackTrace) {
  _unwindTo(saved, error, stackTrace);
  Zone.current.handleUncaughtError(error, stackTrace);
}
