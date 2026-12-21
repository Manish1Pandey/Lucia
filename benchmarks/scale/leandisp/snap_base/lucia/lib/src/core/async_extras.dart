part of '../core.dart';

// Awaiting async stores, and async values derived from other stores
// (FEATURE_PARITY rows 43, 52, 24). Kept outside the store classes: a
// store that never uses them carries nothing for them.

/// Awaiting the data of an [AsyncStore] (FEATURE_PARITY row 43).
extension AsyncStoreFuture<T> on AsyncStore<T> {
  /// The data, as a future (Riverpod's `provider.future`):
  ///
  /// - loaded now: completes with the value at once;
  /// - failed now: fails with that error;
  /// - loading: completes with the next data, or fails with the next
  ///   error, whichever comes first;
  /// - disposed before that: fails with a [StateError].
  ///
  /// ```dart
  /// Future<void> start(AsyncCell<String> user) async {
  ///   final name = await user.future;
  ///   print('Hello $name');
  /// }
  /// ```
  Future<T> get future {
    final now = peek;
    switch (now) {
      case AsyncData(:final value):
        return Future<T>.value(value);
      case AsyncError(:final error, :final stackTrace):
        return Future<T>.error(error, stackTrace);
      case AsyncLoading():
        if (isDisposed) return Future<T>.error(_disposedBeforeData(this));
        return _nextResult(this);
    }
  }
}

StateError _disposedBeforeData(Object store) => StateError(
  '${luciaShownType(store)} was disposed while loading, before its data arrived.',
);

/// The next [AsyncData] or [AsyncError] of [store].
Future<T> _nextResult<T>(AsyncStore<T> store) {
  final completer = Completer<T>();
  void Function()? unhook;
  late final void Function() listener;
  void finish() {
    store.removeListener(listener);
    unhook?.call();
    unhook = null;
  }

  listener = () {
    switch (store.peek) {
      case AsyncData(:final value):
        finish();
        completer.complete(value);
      case AsyncError(:final error, :final stackTrace):
        finish();
        completer.completeError(error, stackTrace);
      case AsyncLoading():
        break;
    }
  };
  store.addListener(listener);
  unhook = _onDisposeOf(store, () {
    unhook = null; // the store is clearing its own lists
    store.removeListener(listener);
    if (!completer.isCompleted) {
      completer.completeError(_disposedBeforeData(store));
    }
  });
  return completer.future;
}

/// Key of the fetch task in an [AsyncDerived]'s task map.
void _asyncDerivedKey() {}

/// An async value fetched for an input read from other stores, fetched
/// again whenever that input changes (FEATURE_PARITY row 24; Riverpod's
/// `FutureProvider` with `ref.watch`, signals' `computedAsync`).
///
/// [input] is tracked like a [Derived]: the stores it reads are watched.
/// When its result changes (`==`), [fetch] runs for the new input. The
/// newest input wins: a fetch still running for an older input is
/// cancelled (as with `restartable`), so its result is never shown.
/// Earlier data is kept while the next fetch runs ([Async.isRefreshing]),
/// and errors become [AsyncError], as with [AsyncStore.load]. Only
/// [input] is tracked; stores read inside [fetch] are not.
///
/// Starts fetching at once. Dispose it, or `own` it in a store.
///
/// ```dart
/// final selectedId = Cell(1);
/// final product = AsyncDerived(
///   () => selectedId.state,
///   (int id) async => 'product $id', // api.product(id)
/// );
/// ```
final class AsyncDerived<I, T> extends AsyncStore<T> {
  /// Fetches with [fetch] for each new value of [input]; [retry] as in
  /// [AsyncStore.load]; [label] names it in DevTools.
  AsyncDerived(
    I Function() input,
    FutureOr<T> Function(I input) fetch, {
    RetryPolicy? retry,
    super.label,
  }) : _input = input,
       _fetch = fetch,
       _retry = retry {
    effect(_track);
  }

  final I Function() _input;
  final FutureOr<T> Function(I input) _fetch;
  final RetryPolicy? _retry;
  late I _lastInput;
  bool _hasInput = false;

  void _track() {
    final I value;
    try {
      value = _input();
    } catch (error, stackTrace) {
      _hasInput = false;
      _untracked(() {
        _extras?.tasks[_asyncDerivedKey]?.current?.cancel();
        _loadToken++;
        _set(AsyncError<T>(error, stackTrace, previousData: peek.data), null);
        _reportError(error, stackTrace, null);
      });
      return;
    }
    if (_hasInput && value == _lastInput) return;
    _hasInput = true;
    _lastInput = value;
    _untracked(() => unawaited(_fetchFor(value)));
  }

  Future<void> _fetchFor(I value) => restartable(
    _asyncDerivedKey,
    () => load(() => _fetch(value), retry: _retry),
  );

  /// Fetches again for the current input (pull-to-refresh, a Retry
  /// button), keeping the data meanwhile. Does nothing while [input]
  /// throws.
  Future<void> reload() =>
      _hasInput ? _fetchFor(_lastInput) : Future<void>.value();
}
