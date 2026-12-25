part of '../core.dart';

/// The tracker currently collecting reads, or null.
Tracker? _current;

/// Counts every accepted store change anywhere. A reader that verified
/// itself at the current count knows nothing has changed since, without
/// checking its sources one by one.
final class _ChangeClock {
  /// The count. An instance field, so AOT code keeps it unboxed (a
  /// top-level `int` would be boxed and cost a tag check on every change).
  int _nowField = 0;

  /// On dart2wasm and dart2js the count lives in [_wasmClockNow], a plain
  /// global (see [_tick]). On the VM `_isWasm` and `_isJs` are constant
  /// false and this compiles to the field (same AOT code).
  @pragma('vm:prefer-inline')
  int get now => _isWasm || _isJs ? _wasmClockNow : _nowField;

  @pragma('vm:prefer-inline')
  set now(int value) {
    if (_isWasm || _isJs) {
      _wasmClockNow = value;
    } else {
      _nowField = value;
    }
  }
}

/// [_ChangeClock.now] on dart2wasm and dart2js (unused on the VM).
int _wasmClockNow = 0;

final _ChangeClock _changeClock = _ChangeClock();

/// Counts one accepted change on the shared clock. On dart2js it bumps
/// the plain global [_wasmClockNow] without touching [_changeClock] (whose
/// lazy initialisation is a call per change there); elsewhere it is
/// `_changeClock.now++`, as before (same VM and dart2wasm code).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
void _tick() {
  if (_isJs) {
    _wasmClockNow++;
  } else {
    _changeClock.now++;
  }
}

/// The shared clock's count; see [_tick].
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
int get _clockNow => _isJs ? _wasmClockNow : _changeClock.now;

/// Ends the unguarded runs a throwing listener left open, back to
/// [saved], the tracker that was current when the listener was called.
/// [error] is what the listener threw, handed to each aborted run.
void _unwindTo(Tracker? saved, [Object? error, StackTrace? stackTrace]) {
  while (true) {
    final tracker = _current;
    if (identical(tracker, saved) || tracker == null || !tracker._unguarded) {
      break;
    }
    tracker._abort(error, stackTrace);
  }
  _current = saved;
}

/// The run that an [_untracked] call hides, so that a [Derived] brought up
/// to date inside it still holds its notification for that run.
Tracker? _untrackedOuter;

R _untracked<R>(R Function() fn) {
  final previous = _current;
  final hidden = _untrackedOuter;
  if (previous != null) _untrackedOuter = previous;
  _current = null;
  try {
    return fn();
  } finally {
    _current = previous;
    _untrackedOuter = hidden;
  }
}

final class _Selection {
  _Selection(this.read, this.value);
  final Object? Function() read;
  final Object? value;
}

/// What a tracker read from one source during its last run.
final class _Dep {
  _Dep(this.tracker, this.source, this.version);
  final Tracker tracker;
  final _Base<Object?> source;
  int version;
  bool whole = false;
  List<_Selection>? selections;

  /// Whether this record is in [source]'s observers.
  bool listening = false;

  /// Called by [source] after it changed.
  @pragma('vm:prefer-inline')
  void _sourceChanged() {
    if (!listening) return;
    if (whole) {
      // A source that notifies is already up to date.
      if (source._version != version) tracker._fireStale();
    } else {
      // A source or selector that now throws counts as stale: the reader
      // runs again and meets the error itself, as it would reading `.state`.
      bool stale;
      try {
        stale = isStale();
      } catch (_) {
        stale = true;
      }
      if (stale) tracker._fireStale();
    }
  }

  /// Starts recording a new run: forget what the previous run read.
  void restart() {
    version = source._version;
    whole = false;
    selections = null;
  }

  /// Whether the reader must run again because of [source].
  bool isStale() {
    final source = this.source;
    source._ensureFresh();
    if (source._version == version) return false;
    if (whole) return true;
    final selections = this.selections;
    if (selections != null) {
      for (var i = 0; i < selections.length; i++) {
        final selection = selections[i];
        if (_untracked(selection.read) != selection.value) return true;
      }
    }
    // Only unrelated slices changed.
    version = source._version;
    return false;
  }
}

/// Records which sources a piece of code reads and calls [onStale] when one
/// of them changes in a way that matters. Used by `Watch`, `React` and
/// [Derived]. Internal: not exported from `package:lucia/lucia.dart`.
final class Tracker {
  /// Creates a tracker that calls [onStale] when a dependency changes.
  Tracker(this.onStale);

  /// Called when a dependency changed in a way that matters.
  final void Function() onStale;

  // Dependencies in read order. Code usually reads its sources in the same
  // order every run, so the next expected source is checked first and a
  // run that reads the same sources allocates nothing. During a run,
  // entries before [_touched] were read in this run.
  final List<_Dep> _deps = [];
  int _touched = 0;
  bool _shapeChanged = false;
  bool _subscribed = false;

  /// Whether a [Derived] read during this run changed and waits in
  /// `_pendingNotify`. It is notified when the outermost run ends
  /// (`_releaseHeld`), not at once: its followers would otherwise run in
  /// the middle of this run, read a [Derived] that is still computing, or
  /// mix new and old values (a glitch).
  bool _holds = false;

  // State of an unguarded run (see [_trackUnguarded]).
  bool _unguarded = false;
  Tracker? _outer;
  void Function(Object? error, StackTrace? stackTrace)? _onAbort;

  /// Runs [fn], recording what it reads. When [subscribe] is true the
  /// tracker listens to exactly those sources afterwards.
  R track<R>(R Function() fn, {bool subscribe = true}) {
    final previous = _current;
    final outerTouched = _touched;
    _touched = 0;
    _shapeChanged = false;
    _current = this;
    final R result;
    // try/catch + rethrow instead of finally: the normal path stays free of
    // the finally block's overhead.
    try {
      result = fn();
    } catch (_) {
      _end(previous, outerTouched, listen: subscribe);
      rethrow;
    }
    _end(previous, outerTouched, listen: subscribe);
    return result;
  }

  /// Like [track] for a function of one argument, called as
  /// `fn(argument)`: saves allocating a closure on every run (a `Watch`
  /// rebuild passes its builder and context).
  R trackWith<A, R>(R Function(A argument) fn, A argument) {
    final previous = _current;
    final outerTouched = _touched;
    _touched = 0;
    _shapeChanged = false;
    _current = this;
    final R result;
    try {
      result = fn(argument);
    } catch (_) {
      _end(previous, outerTouched, listen: true);
      rethrow;
    }
    _end(previous, outerTouched, listen: true);
    return result;
  }

  /// Like [track] (with `subscribe: true`) but without an exception
  /// handler, which would slow this path down. Only for a [Derived]
  /// recomputing because a source notified it, so always inside
  /// `_notifyNow`: if [fn] throws, `_notifyNow` catches the error and calls
  /// [_unwindTo], which ends this run the same way.
  @pragma('vm:prefer-inline')
  R _trackUnguarded<R>(R Function() fn) {
    _outer = _current;
    _unguarded = true;
    _touched = 0;
    _shapeChanged = false;
    _current = this;
    final result = fn();
    _unguarded = false;
    _current = _outer;
    // Same sources as last run and already subscribed: nothing to do.
    if (_shapeChanged || _touched != _deps.length || !_subscribed) {
      _finish(listen: true);
    }
    return result;
  }

  void _abort(Object? error, StackTrace? stackTrace) {
    _unguarded = false;
    _current = _outer;
    _finish(listen: true);
    _onAbort?.call(error, stackTrace);
  }

  void _end(Tracker? previous, int outerTouched, {required bool listen}) {
    _current = previous;
    _finish(listen: listen);
    _touched = outerTouched;
    // A Derived releases after storing its value (see `Derived._recompute`).
    // Through [_releaseHeldHook]: only code that can hold sets it, so an
    // app without [Derived] compiles this to nothing.
    if (_holds && _derived == null) {
      final release = _releaseHeldHook;
      if (release != null) release(this, previous);
    }
  }

  void _finish({required bool listen}) {
    final deps = _deps;
    if (deps.length > _touched) {
      for (var i = _touched; i < deps.length; i++) {
        _drop(deps[i]);
      }
      deps.length = _touched;
      _shapeChanged = true;
    }
    if (!listen) {
      unsubscribe();
    } else if (_shapeChanged || !_subscribed) {
      subscribe();
    }
  }

  _Dep _touch(_Base<Object?> source) {
    final deps = _deps;
    final next = _touched;
    if (next < deps.length) {
      final dep = deps[next];
      if (identical(dep.source, source)) {
        dep.restart();
        _touched = next + 1;
        return dep;
      }
    }
    return _touchSlow(source);
  }

  _Dep _touchSlow(_Base<Object?> source) {
    final deps = _deps;
    final next = _touched;
    // Read again in this run?
    for (var i = next - 1; i >= 0; i--) {
      final dep = deps[i];
      if (identical(dep.source, source)) return dep;
    }
    // Read in the previous run, in another order?
    for (var i = next + 1; i < deps.length; i++) {
      final dep = deps[i];
      if (identical(dep.source, source)) {
        dep.restart();
        deps[i] = deps[next];
        deps[next] = dep;
        _touched = next + 1;
        return dep;
      }
    }
    if (source._bits & _readFlag == 0) {
      source._bits += _readFlag;
    }
    final dep = _Dep(this, source, source._version);
    if (next < deps.length) {
      deps.add(deps[next]);
      deps[next] = dep;
    } else {
      deps.add(dep);
    }
    _touched = next + 1;
    _shapeChanged = true;
    return dep;
  }

  /// Whether any dependency changed since the last [track].
  bool get isStale {
    final deps = _deps;
    for (var i = 0; i < deps.length; i++) {
      if (deps[i].isStale()) return true;
    }
    return false;
  }

  /// Starts listening to the sources from the last [track].
  void subscribe() {
    final deps = _deps;
    for (var i = 0; i < deps.length; i++) {
      final dep = deps[i];
      if (dep.listening) continue;
      dep.listening = true;
      dep.source._addObserver(dep);
    }
    _subscribed = true;
  }

  /// Stops listening to every source.
  void unsubscribe() {
    if (!_subscribed) return;
    final deps = _deps;
    for (var i = 0; i < deps.length; i++) {
      _drop(deps[i]);
    }
    _subscribed = false;
  }

  void _drop(_Dep dep) {
    if (!dep.listening) return;
    dep.listening = false;
    dep.source._removeObserver(dep);
  }

  // A Derived is called directly; other owners through [onStale].
  Derived<Object?>? _derived;

  @pragma('vm:prefer-inline')
  void _fireStale() {
    final derived = _derived;
    if (derived != null) {
      derived._onSourceChanged();
    } else {
      onStale();
    }
  }

  @pragma('vm:prefer-inline')
  void _read(_Base<Object?> source) {
    final deps = _deps;
    final next = _touched;
    if (next < deps.length) {
      final dep = deps[next];
      if (identical(dep.source, source)) {
        dep.version = source._version;
        dep.whole = true;
        dep.selections = null;
        _touched = next + 1;
        return;
      }
    }
    _touchSlow(source).whole = true;
  }

  void _select(_Base<Object?> source, Object? Function() read, Object? value) {
    (_touch(source).selections ??= []).add(_Selection(read, value));
  }
}
