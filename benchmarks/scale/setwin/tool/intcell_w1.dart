/// What every `Cell(...)` makes on dart2wasm. Two reasons:
///
/// * One class: with no other `Cell` class made by the factory, the
///   compiler sees a single target for `cell.set(v)` and calls it
///   directly (inlined) instead of through the dispatch table. App code
///   that also makes a [PersistedCell] gets the table call back.
/// * An unboxed int slot: dart2wasm keeps a value of a generic type `T`
///   as a heap object, so every `set` of an int allocated a box (about
///   3 ns, plus GC). An int is kept in [_iv] and boxed only when someone
///   reads it (`state`, `peek`, a change callback, a report): `_value` is
///   the truth while `_dirty` is false and [_iv] is the truth while it is
///   true. Anything that reads `_value` calls [_sync] first.
///
/// Behaviour is the same as [Cell]: the int fast path is [_set]'s fast
/// path, and every other case (other types, hooks, interceptors,
/// batching, undo, reports, action rules, disposed, traveling) goes
/// through [_set] / [_setSlow] after [_sync].
final class _IntCell<T> extends Cell<T> {
  _IntCell(super.initial, {super.label, super.equals})
    : _intOk = initial is int,
      super._();

  int _iv = 0;
  bool _dirty = false;

  /// Whether `T` accepts an int, known because the initial value was one.
  /// Lets [set] skip the `value is T` check for ints.
  final bool _intOk;

  /// Shows as `Cell<T>`, as the user wrote it.
  @override
  Type get runtimeType => Cell<T>;

  @pragma('wasm:prefer-inline')
  void _sync() {
    if (_dirty) {
      _value = _iv as T;
      _dirty = false;
    }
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
    _sync();
    _set(value, null, 'set');
  }

  @pragma('wasm:prefer-inline')
  void _setInt(int value) {
    if (_slowSet || _bits & _flagMask != 0) {
      _setIntSlow(value);
      return;
    }
    if (_dirty) {
      if (_iv == value) return;
    } else {
      final previous = _value;
      if (previous is int) {
        if (previous == value) return;
      } else if (previous == value) {
        return;
      }
    }
    _iv = value;
    _dirty = true;
    _bits += _versionStep;
    _wasmClockNow++; // `_clock.now++` without reading `_changeClock`
    _notifyUnbatched();
  }

  @pragma('wasm:never-inline')
  void _setIntSlow(int value) {
    _sync();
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
    _sync(); // `change` may have set this cell
    _set(next, null, 'update');
  }

  @override
  void _replaceForTest(T value) {
    _sync();
    super._replaceForTest(value);
  }

  @override
  void _travelTo(Object? value) {
    _sync();
    super._travelTo(value);
  }
}

