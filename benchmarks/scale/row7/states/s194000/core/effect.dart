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

  void _run() {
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
