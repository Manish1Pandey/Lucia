part of '../core.dart';

// Lean cells: opt-in holders for one value with the smallest possible
// object and change path. They keep what a widget needs (reads inside
// `Watch`, `React`, [Derived] and [Effect] subscribe, `select`, [batch],
// listener error isolation, same-value skip, dispose) and leave out
// everything a [Store] adds around a change (DevTools, labels, observer
// and log reports, breadcrumbs, interceptors, action rules, time travel,
// undo, persistence, tasks).
//
// Layout: no type-argument slot (the int, double, bool and String cells
// are not generic, so creating one is a plain allocation) and two fields
// besides the value: a 32-byte object where a `ChangeNotifier` with one
// `int` field takes 64 bytes. A cell with at most one plain listener and no
// tracking reader takes the fast path: compare, store, call the listener.
// Anything more (a second listener, a tracking reader, a change inside a
// batch) moves the cell's followers into a [_LeanLink], a regular source
// that the trackers, the batch queue and the multi-listener code already
// know, and the cell changes through it from then on.

/// A marker in [_LeanBase._rest] of a cell without a link.
final class _LeanMark {
  const _LeanMark(this.disposed);
  final bool disposed;
}

/// [_LeanBase._rest] of a disposed cell that never needed a link.
const Object _leanDisposed = _LeanMark(true);

/// [_LeanBase._rest] of an `alwaysNotify` cell without a link.
const Object _leanAlways = _LeanMark(false);

/// Followers, version and batching of a lean cell once it needs more than
/// one plain listener: trackers subscribe to this source.
final class _LeanLink extends _Base<Object?> {
  _LeanLink(this._cell);

  final _LeanBase _cell;

  /// Whether the cell was made with `alwaysNotify`.
  bool _always = false;

  @override
  Object? get peek => _cell._boxed;

  /// Records an accepted change of the cell (its value is already
  /// stored) and notifies, or queues the notification inside a [batch].
  void _accepted() {
    _bits += _versionStep;
    _tick();
    _notify();
  }
}

/// What every lean cell shares: the one listener, the link and dispose.
abstract class _LeanBase {
  _LeanBase(bool alwaysNotify) : _rest = alwaysNotify ? _leanAlways : null;

  /// The one plain listener while the cell has no link.
  void Function()? _listener;

  /// Null (a plain cell without a link), [_leanAlways] (an `alwaysNotify`
  /// cell without a link), the cell's [_LeanLink], or [_leanDisposed].
  /// One field for all four keeps the cell at two fields besides its value.
  Object? _rest;

  /// The value, for the link's `peek`.
  Object? get _boxed;

  /// Whether a change can take the fast path: no link, not disposed, no
  /// batch open.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  bool get _fast {
    final rest = _rest;
    return (rest == null || identical(rest, _leanAlways)) && _batchDepth == 0;
  }

  /// Whether setting the current value again notifies (`alwaysNotify`).
  /// Only asked when the value is unchanged.
  bool get _notifiesSame {
    final rest = _rest;
    return identical(rest, _leanAlways) || (rest is _LeanLink && rest._always);
  }

  /// The fast path's notification: the one listener, guarded.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _notifyFast() {
    final listener = _listener;
    if (listener != null) _callListener(listener);
  }

  /// The link, made on first need.
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  _LeanLink _linkUp() {
    final rest = _rest;
    return rest is _LeanLink ? rest : _makeLink();
  }

  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  _LeanLink _makeLink() {
    final link = _LeanLink(this);
    final rest = _rest;
    final only = _listener;
    if (only != null) {
      _listener = null;
      link.addListener(only);
    }
    if (identical(rest, _leanAlways)) link._always = true;
    if (identical(rest, _leanDisposed)) link.dispose(); // before any link
    _rest = link;
    return link;
  }

  /// The slow change path: the link to change through, or null when the
  /// cell is disposed (the change is then dropped).
  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  _LeanLink? _open() {
    final rest = _rest;
    if (rest is _LeanLink) {
      if (!rest._disposed) return rest;
    } else if (!identical(rest, _leanDisposed)) {
      return _makeLink();
    }
    assert(_leanChangedAfterDispose(this));
    return null;
  }

  /// Subscribes the running `Watch`, `React`, [Derived] or [Effect].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void _track() {
    final tracker = _current;
    if (tracker != null) {
      tracker._read(_linkUp());
    } else {
      assert(_leanReadUntracked(this));
    }
  }

  R _selectOf<R>(R Function() read) {
    final tracker = _current;
    assert(tracker != null || _leanReadUntracked(this));
    final R value;
    try {
      value = _untracked(read);
    } catch (_) {
      // Still follow the cell, so the reader runs again on a change.
      tracker?._read(_linkUp());
      rethrow;
    }
    tracker?._select(_linkUp(), read, value);
    return value;
  }

  /// Notifies everyone who follows this cell, whatever the value.
  void notify() {
    if (_fast) {
      _notifyFast();
    } else {
      _open()?._accepted();
    }
  }

  /// Calls [listener] after every change. Listeners are called in the
  /// order they were added; one that throws is reported to the current
  /// zone and the others still run.
  void addListener(void Function() listener) {
    final rest = _rest;
    if (rest == null || identical(rest, _leanAlways)) {
      if (_listener == null) {
        _listener = listener;
        return;
      }
    } else if (rest is! _LeanLink) {
      return; // disposed
    }
    _linkUp().addListener(listener);
  }

  /// Stops calling [listener].
  void removeListener(void Function() listener) {
    final rest = _rest;
    if (rest is _LeanLink) {
      rest.removeListener(listener);
    } else if (_listener == listener) {
      _listener = null;
    }
  }

  /// Whether [dispose] has been called.
  bool get isDisposed {
    final rest = _rest;
    return rest is _LeanLink ? rest._disposed : identical(rest, _leanDisposed);
  }

  /// Drops every listener and subscriber. Later changes are ignored;
  /// reading still returns the last value.
  void dispose() {
    // The common case first (no link): on dart2js an `is _LeanLink` test
    // costs more than the two identity checks, and disposing many cells
    // in a row is a hot loop.
    final rest = _rest;
    if (rest == null || identical(rest, _leanAlways)) {
      _rest = _leanDisposed;
      if (_listener != null) _listener = null;
    } else if (rest is _LeanLink) {
      if (rest._disposed) return;
      rest.dispose();
      _listener = null;
    } else {
      return; // already disposed
    }
    if (_anyDisposeHook) _runDisposeHooks(this);
  }

  /// How many listeners and subscribers follow this cell.
  int get _listenerCount {
    final rest = _rest;
    if (rest is _LeanLink) return rest._listenerCount;
    return _listener != null ? 1 : 0;
  }

  /// Whether a plain listener follows this cell (debug checks).
  bool get _listened {
    final rest = _rest;
    if (rest is _LeanLink) {
      final link = rest._link;
      return rest._listener != null ||
          (link is _Many && link.listeners != null);
    }
    return _listener != null;
  }
}

/// For `assert(... || _leanReadUntracked(this))`: the same untracked-read
/// check as a store's (see `_debugReadUntracked`).
bool _leanReadUntracked(_LeanBase cell) {
  final hook = debugUntrackedReadHook;
  if (hook != null && !cell._listened) hook(cell as Readable<Object?>);
  return true;
}

/// For `assert(_leanChangedAfterDispose(this))`: one warning per cell type
/// for a change dropped because the cell was disposed.
bool _leanChangedAfterDispose(_LeanBase cell) {
  final name = '${cell.runtimeType}';
  if (_warnedDisposed.add(name)) {
    Lucia.logger.w(
      'Lucia: $name was changed after it was disposed, so nothing happened. '
      'Stop the timer, stream or request that still changes it, or check '
      'the screen is still open before changing it.',
    );
  }
  return true;
}

/// An opt-in, minimal holder for one `int`: smaller and faster to create
/// and to change than a [Cell], for many small values (counters, ids,
/// indexes) or hot loops.
///
/// ```dart
/// final count = LeanIntCell(0);
/// count.value++;                       // notifies
/// Watch((context) => Text('${count.value}'));
/// ```
///
/// What it keeps from [Cell]: reading [value] (or [state]) inside a
/// `Watch`, `React`, [Derived] or [Effect] subscribes; [select]; [batch];
/// setting the same value again does not notify (pass
/// `alwaysNotify: true` to notify on every set); a throwing listener is
/// reported to the zone and the other listeners still run; after
/// [dispose] changes are ignored.
///
/// What it leaves out, to stay small: it is not a [Store], so it has no
/// label, is not listed in DevTools, is not reported to a
/// [LuciaObserver], the log or breadcrumbs, is not seen by interceptors
/// or [Lucia.actionRule], takes no part in time travel or undo, is not
/// persisted, has no custom `equals`, and a `StoreRef` does not
/// auto-dispose it. Use a [Cell] wherever you want any of those.
///
/// The value is kept unboxed and the class takes no type argument; a cell
/// with one plain listener and no tracking reader changes on its shortest
/// path (compare, store, call the listener).
final class LeanIntCell extends _LeanBase implements Readable<int> {
  /// Creates a cell holding [initial]. With [alwaysNotify] every set
  /// notifies, also when the value is unchanged.
  LeanIntCell(int initial, {bool alwaysNotify = false})
    : _value = initial,
      super(alwaysNotify);

  int _value;

  @override
  Object? get _boxed => _value;

  /// The value. Reading subscribes like [state]; writing notifies unless
  /// the value is the same (see [LeanIntCell.new]).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  int get value {
    _track();
    return _value;
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  set value(int next) {
    // Written so that the common case (a changed value, no link, no
    // batch) falls straight through in the generated code.
    if (_value != next) {
      final rest = _rest;
      if (rest == null) {
        if (_batchDepth == 0) {
          _value = next;
          _notifyFast();
          return;
        }
      } else if (identical(rest, _leanAlways) && _batchDepth == 0) {
        _value = next;
        _notifyFast();
        return;
      }
      _setSlow(next);
    } else if (_notifiesSame) {
      _setSlow(next);
    }
  }

  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _setSlow(int next) {
    if (identical(_rest, _leanAlways) && _batchDepth == 0) {
      _value = next;
      _notifyFast();
      return;
    }
    final link = _open();
    if (link == null) return;
    _value = next;
    link._accepted();
  }

  /// Same as setting [value].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void set(int next) {
    // A block body, not `=> value = next`: the arrow returns `next`, and
    // when a caller passes that on (`void f() => cell.set(v)` in a class
    // whose other overrides return nothing) dart2wasm boxes it, one
    // allocation per set.
    value = next;
  }

  /// Sets the value to `change(value)`.
  void update(int Function(int value) change) => value = change(_value);

  @override
  int get state => value;

  @override
  int get peek => _value;

  @override
  R select<R>(R Function(int state) selector) =>
      _selectOf(() => selector(_value));

  /// The value's text; reading it inside a `Watch` subscribes.
  @override
  String toString() => '$value';
}

/// [LeanIntCell] for a `double` (kept unboxed). Equality is `==`, as for
/// a [Cell]: setting `double.nan` again notifies.
final class LeanDoubleCell extends _LeanBase implements Readable<double> {
  /// Creates a cell holding [initial]. With [alwaysNotify] every set
  /// notifies, also when the value is unchanged.
  LeanDoubleCell(double initial, {bool alwaysNotify = false})
    : _value = initial,
      super(alwaysNotify);

  double _value;

  @override
  Object? get _boxed => _value;

  /// The value. Reading subscribes like [state]; writing notifies unless
  /// the value is the same (see [LeanDoubleCell.new]).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  double get value {
    _track();
    return _value;
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  set value(double next) {
    // Written so that the common case (a changed value, no link, no
    // batch) falls straight through in the generated code.
    if (_value != next) {
      final rest = _rest;
      if (rest == null) {
        if (_batchDepth == 0) {
          _value = next;
          _notifyFast();
          return;
        }
      } else if (identical(rest, _leanAlways) && _batchDepth == 0) {
        _value = next;
        _notifyFast();
        return;
      }
      _setSlow(next);
    } else if (_notifiesSame) {
      _setSlow(next);
    }
  }

  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _setSlow(double next) {
    if (identical(_rest, _leanAlways) && _batchDepth == 0) {
      _value = next;
      _notifyFast();
      return;
    }
    final link = _open();
    if (link == null) return;
    _value = next;
    link._accepted();
  }

  /// Same as setting [value].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void set(double next) {
    value = next;
  }

  /// Sets the value to `change(value)`.
  void update(double Function(double value) change) => value = change(_value);

  @override
  double get state => value;

  @override
  double get peek => _value;

  @override
  R select<R>(R Function(double state) selector) =>
      _selectOf(() => selector(_value));

  /// The value's text; reading it inside a `Watch` subscribes.
  @override
  String toString() => '$value';
}

/// [LeanIntCell] for a `bool`.
final class LeanBoolCell extends _LeanBase implements Readable<bool> {
  /// Creates a cell holding [initial]. With [alwaysNotify] every set
  /// notifies, also when the value is unchanged.
  LeanBoolCell(bool initial, {bool alwaysNotify = false})
    : _value = initial,
      super(alwaysNotify);

  bool _value;

  @override
  Object? get _boxed => _value;

  /// The value. Reading subscribes like [state]; writing notifies unless
  /// the value is the same (see [LeanBoolCell.new]).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  bool get value {
    _track();
    return _value;
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  set value(bool next) {
    // Written so that the common case (a changed value, no link, no
    // batch) falls straight through in the generated code.
    if (_value != next) {
      final rest = _rest;
      if (rest == null) {
        if (_batchDepth == 0) {
          _value = next;
          _notifyFast();
          return;
        }
      } else if (identical(rest, _leanAlways) && _batchDepth == 0) {
        _value = next;
        _notifyFast();
        return;
      }
      _setSlow(next);
    } else if (_notifiesSame) {
      _setSlow(next);
    }
  }

  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _setSlow(bool next) {
    if (identical(_rest, _leanAlways) && _batchDepth == 0) {
      _value = next;
      _notifyFast();
      return;
    }
    final link = _open();
    if (link == null) return;
    _value = next;
    link._accepted();
  }

  /// Same as setting [value].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void set(bool next) {
    value = next;
  }

  /// Flips the value.
  void toggle() => value = !_value;

  /// Sets the value to `change(value)`.
  void update(bool Function(bool value) change) => value = change(_value);

  @override
  bool get state => value;

  @override
  bool get peek => _value;

  @override
  R select<R>(R Function(bool state) selector) =>
      _selectOf(() => selector(_value));

  /// The value's text; reading it inside a `Watch` subscribes.
  @override
  String toString() => '$value';
}

/// [LeanIntCell] for a `String`.
final class LeanStringCell extends _LeanBase implements Readable<String> {
  /// Creates a cell holding [initial]. With [alwaysNotify] every set
  /// notifies, also when the value is unchanged.
  LeanStringCell(String initial, {bool alwaysNotify = false})
    : _value = initial,
      super(alwaysNotify);

  String _value;

  @override
  Object? get _boxed => _value;

  /// The value. Reading subscribes like [state]; writing notifies unless
  /// the value is the same (see [LeanStringCell.new]).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  String get value {
    _track();
    return _value;
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  set value(String next) {
    // Written so that the common case (a changed value, no link, no
    // batch) falls straight through in the generated code.
    if (_value != next) {
      final rest = _rest;
      if (rest == null) {
        if (_batchDepth == 0) {
          _value = next;
          _notifyFast();
          return;
        }
      } else if (identical(rest, _leanAlways) && _batchDepth == 0) {
        _value = next;
        _notifyFast();
        return;
      }
      _setSlow(next);
    } else if (_notifiesSame) {
      _setSlow(next);
    }
  }

  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _setSlow(String next) {
    if (identical(_rest, _leanAlways) && _batchDepth == 0) {
      _value = next;
      _notifyFast();
      return;
    }
    final link = _open();
    if (link == null) return;
    _value = next;
    link._accepted();
  }

  /// Same as setting [value].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void set(String next) {
    value = next;
  }

  /// Sets the value to `change(value)`.
  void update(String Function(String value) change) => value = change(_value);

  @override
  String get state => value;

  @override
  String get peek => _value;

  @override
  R select<R>(R Function(String state) selector) =>
      _selectOf(() => selector(_value));

  /// The value; reading it inside a `Watch` subscribes.
  @override
  String toString() => value;
}

/// [LeanIntCell] for a value of any type, compared with `==`. Generic, so
/// it carries a type argument like [Cell]; for `int`, `double`, `bool`
/// and `String` the dedicated lean cells are smaller and faster.
///
/// After changing a mutable value in place, call [notify].
final class LeanCell<T> extends _LeanBase implements Readable<T> {
  /// Creates a cell holding [initial]. With [alwaysNotify] every set
  /// notifies, also when the new value `==` the current one.
  LeanCell(T initial, {bool alwaysNotify = false})
    : _value = initial,
      super(alwaysNotify);

  T _value;

  @override
  Object? get _boxed => _value;

  /// The value. Reading subscribes like [state]; writing notifies unless
  /// the new value `==` the current one (see [LeanCell.new]).
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  T get value {
    _track();
    return _value;
  }

  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  set value(T next) {
    // Written so that the common case (a changed value, no link, no
    // batch) falls straight through in the generated code.
    if (_value != next) {
      final rest = _rest;
      if (rest == null) {
        if (_batchDepth == 0) {
          _value = next;
          _notifyFast();
          return;
        }
      } else if (identical(rest, _leanAlways) && _batchDepth == 0) {
        _value = next;
        _notifyFast();
        return;
      }
      _setSlow(next);
    } else if (_notifiesSame) {
      _setSlow(next);
    }
  }

  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _setSlow(T next) {
    if (identical(_rest, _leanAlways) && _batchDepth == 0) {
      _value = next;
      _notifyFast();
      return;
    }
    final link = _open();
    if (link == null) return;
    _value = next;
    link._accepted();
  }

  /// Same as setting [value].
  @pragma('vm:prefer-inline')
  @pragma('dart2js:prefer-inline')
  @pragma('wasm:prefer-inline')
  void set(T next) {
    value = next;
  }

  /// Sets the value to `change(value)`.
  void update(T Function(T value) change) => value = change(_value);

  @override
  T get state => value;

  @override
  T get peek => _value;

  @override
  R select<R>(R Function(T state) selector) =>
      _selectOf(() => selector(_value));

  /// The value's text; reading it inside a `Watch` subscribes.
  @override
  String toString() => '$value';
}
