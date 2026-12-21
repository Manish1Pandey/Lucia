/// What every `Cell(...)` makes on dart2wasm. Two reasons:
///
/// * One class: with no other `Cell` class made by the factory, the
///   compiler sees a single target for `cell.set(v)` and calls it
///   directly (inlined) instead of through the dispatch table. App code
///   that also makes a [PersistedCell] gets the table call back.
/// * An unboxed int slot: dart2wasm keeps a value of a generic type `T`
///   as a heap object, so every `set` of an int allocated a box (about
///   3 ns, plus GC). While the value is an int it is kept in [_iv]
///   ([_ivValid]), and `_value` is brought up to date (boxed) only when
///   someone reads it (`state`, `peek`, a change callback, a report):
///   [_stale] says it is behind. Anything that reads `_value` calls
///   [_sync] first; anything that writes it clears [_ivValid] first.
///
/// Behaviour is the same as [Cell]: the int fast path is [_set]'s fast
/// path, and every other case (other types, hooks, interceptors,
/// batching, undo, reports, action rules, disposed, traveling) goes
/// through [_set] / [_setSlow] after [_sync].
final class _IntCell<T> extends Cell<T> {
  _IntCell(super.initial, {super.label, super.equals})
    : _intOk = initial is int,
      _ivValid = initial is int,
      _iv = initial is int ? initial : 0,
      super._();

  /// The value, while [_ivValid].
  int _iv;

  /// Whether [_iv] holds the current value.
  bool _ivValid;

  /// Whether `_value` is behind [_iv] (only while [_ivValid]).
  bool _stale = false;

  /// Whether `T` accepts an int, known because the initial value was one.
  /// Lets [set] skip the `value is T` check for ints.
  final bool _intOk;

  /// Shows as `Cell<T>`, as the user wrote it.
  @override
  Type get runtimeType => Cell<T>;

  @pragma('wasm:prefer-inline')
  void _sync() {
    if (_stale) {
      _value = _iv as T;
      _stale = false;
    }
  }

  /// [_sync], then `_value` is the only truth (it is about to be written).
  @pragma('wasm:prefer-inline')
  void _syncForWrite() {
    _sync();
    _ivValid = false;
  }

  @override
  T get peek {
    _sync();
    return _value;
  }

  @override
  T get state {
    _sync();
    return super.state;
  }

  // Inlined: at a `Cell<int>` call site the int argument is boxed only to
  // be passed in; inlined, `value is int` and the unboxing fold away and
  // the box is never made. The parameter is `Object?` (a private override
  // may widen it) so no implicit `value is T` check is compiled in front
  // of the inlined body; the check is made explicitly instead: skipped for
  // an int when `T` is known to accept ints ([_intOk]), else `value as T`
  // throws the same TypeError a wrong value always throws.
  @override
  @pragma('wasm:prefer-inline')
  void set(Object? value) {
    if (value is int && _intOk) {
      _setInt(value);
    } else {
      _setOther(value as T);
    }
  }

  @pragma('wasm:never-inline')
  void _setOther(T value) {
    _syncForWrite();
    _set(value, null, 'set');
  }

  @pragma('wasm:prefer-inline')
  void _setInt(int value) {
    if (_slowSet || _bits & _flagMask != 0) {
      _setIntSlow(value);
      return;
    }
    // Out of line when the int slot is not in use, so the common case
    // reads this object only (no load through the boxed `_value`).
    if (_ivValid ? _iv == value : _sameBoxed(value)) return;
    _iv = value;
    _ivValid = true;
    _stale = true;
    _bits += _versionStep;
    _wasmClockNow++; // `_clock.now++` without reading `_changeClock`
    _notifyUnbatched();
  }

  @pragma('wasm:never-inline')
  bool _sameBoxed(int value) => _value == value;

  @pragma('wasm:never-inline')
  void _setIntSlow(int value) {
    _syncForWrite();
    _setSlow(value as T, null, 'set');
  }

  @override
  void update(T Function(T state) change) {
    _prepare();
    _sync();
    final T next;
    try {
      next = change(_value);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace, null, 'update');
      rethrow;
    }
    _syncForWrite(); // `change` may have set this cell
    _set(next, null, 'update');
  }

  @override
  void _replaceForTest(T value) {
    _syncForWrite();
    super._replaceForTest(value);
  }

  @override
  void _travelTo(Object? value) {
    _syncForWrite();
    super._travelTo(value);
  }
}

