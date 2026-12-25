part of '../core.dart';

/// Runs a function now and again whenever a store it read changes
/// (FR-19). Inside a store, prefer `effect(...)`, which disposes it with
/// the store.
///
/// ```dart
/// final logger = Effect(() => print('cart has ${cart.state.length} items'));
/// // later
/// logger.dispose();
/// ```
final class Effect implements Disposable {
  /// Creates an effect and runs the given function once right away.
  Effect(this._body) {
    try {
      _run();
    } catch (_) {
      // Nobody gets this effect to dispose: stop following now.
      dispose();
      rethrow;
    }
  }

  final void Function() _body;
  late final Tracker _tracker = Tracker(_onStale);
  bool _running = false;
  bool _disposed = false;

  /// Cleanups registered by the last run with `onCleanup`.
  List<void Function()>? _cleanups;

  /// Whether [dispose] has been called.
  bool get isDisposed => _disposed;

  void _onStale() {
    if (_running || _disposed) return;
    _run();
  }

  /// Runs the body; again while a run changed something the body read
  /// (FR-19): a change made during a run is not heard while it runs.
  void _run() {
    var again = 0;
    while (true) {
      final startedAt = _clockNow;
      _runOnce();
      // Nothing changed anywhere during the run: nothing to check.
      if (_disposed || _clockNow == startedAt || !_staleAfterRun()) return;
      if (++again > _maxReruns) {
        Lucia.logger.w(
          'Lucia: an Effect changed what it reads on each of $_maxReruns '
          'runs in a row, so it stopped running again. Change a store it '
          'reads only when needed.',
        );
        return;
      }
    }
  }

  static const int _maxReruns = 100;

  bool _staleAfterRun() {
    final deps = _tracker._deps;
    for (var i = 0; i < deps.length; i++) {
      final dep = deps[i];
      final source = dep.source;
      // The run met this Derived's error already (and caught it): still
      // failing is not a change, so no run again to meet it once more.
      // The same for a Source whose read failed (no value came since).
      final sawError =
          source._version == dep.version &&
          (source is Derived && source._verifiedAt == Derived._failedMark ||
              source is Source && source._readFailed);
      try {
        if (dep.isStale()) return true;
      } catch (_) {
        if (!sawError) return true; // a new error: run to meet it
      }
    }
    return false;
  }

  void _runOnce() {
    _running = true;
    if (_cleanups != null) _runCleanups(this);
    final outer = _runningEffect;
    _runningEffect = this;
    try {
      _tracker.track(_body);
    } finally {
      _runningEffect = outer;
      _running = false;
      // Disposed during its own run: the run subscribed again on the way
      // out, and may have registered cleanups after the dispose.
      if (_disposed) {
        _tracker.unsubscribe();
        if (_cleanups != null) _runCleanups(this);
      }
    }
  }

  /// Stops the effect.
  @override
  void dispose() {
    _disposed = true;
    _tracker.unsubscribe();
    if (_cleanups != null) _runCleanups(this);
  }
}
