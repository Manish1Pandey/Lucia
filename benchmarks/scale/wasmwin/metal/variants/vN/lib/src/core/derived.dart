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
  /// new result at once. Code inside an inline closure keeps running the
  /// code it was created with until a hot restart (a Dart VM rule).
  static void _debugReassembleAll() {
    _debugPrune();
    for (final ref in List.of(_debugLive)) {
      ref.target?._debugReassemble();
    }
  }

  void _debugReassemble() {
    if (_disposed || _computing || !_hasValue) return;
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
      _hasValue = false;
      _verifiedAt = -1;
      _notify();
    }
  }

  final T Function() _compute;
  final Tracker _tracker = Tracker(_noop);

  void _aborted() => _computing = false;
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
    if (_verifiedAt == _clock.now) return _cache;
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
    final now = _clock.now;
    if (_hasValue && _verifiedAt == now) return;
    if (!_hasValue || _tracker.isStale) {
      _recompute();
    } else {
      _verifiedAt = now;
    }
  }

  @override
  void _onFirstListener() {
    if (!_hasValue || _tracker.isStale) {
      _recompute();
    } else {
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
    final startedAt = _clock.now;
    _computing = true;
    final value = _tracker._trackUnguarded(_compute);
    _computing = false;
    _store(value, startedAt);
  }

  void _recompute() {
    final startedAt = _clock.now;
    final T value;
    _computing = true;
    try {
      value = _tracker.track(_compute, subscribe: _hasListeners);
    } catch (_) {
      _computing = false;
      rethrow;
    }
    _computing = false;
    _store(value, startedAt);
  }

  @pragma('vm:prefer-inline')
  void _store(T value, int startedAt) {
    final hadValue = _hasValue;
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
    if (hadValue) _notify();
  }
}

void _noop() {}
