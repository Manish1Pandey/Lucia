part of '../core.dart';

/// The state of async work: loading, data or error (FR-05).
///
/// ```dart
/// switch (store.state) {
///   AsyncLoading() => const Spinner(),
///   AsyncData(:final value) => UserView(value),
///   AsyncError(:final error) => ErrorView(error),
/// }
/// ```
sealed class Async<T> {
  const Async();

  /// The newest data available: the value when loaded, otherwise the data
  /// from before the current load or error.
  T? get data;

  /// Data from before the current load or error, or null.
  T? get previousData;

  /// Whether work is in progress.
  bool get isLoading => this is AsyncLoading<T>;

  /// Whether the last load failed.
  bool get hasError => this is AsyncError<T>;

  /// Whether there is data to show: loaded, or kept from before the
  /// current load or error. A kept value of null counts as none.
  bool get hasData => this is AsyncData<T> || previousData != null;

  /// The data, for code that knows it is there ([hasData]). Before any
  /// data: rethrows the error of an [AsyncError], or throws a [StateError]
  /// while loading.
  T get requireData => switch (this) {
    AsyncData(:final value) => value,
    _ when previousData != null => previousData as T,
    AsyncError(:final error, :final stackTrace) => Error.throwWithStackTrace(
      error,
      stackTrace,
    ),
    _ => throw StateError(
      'Async<$T>.requireData: no data yet (still loading). Check hasData '
      'first, or use when(...).',
    ),
  };

  /// What the last load threw, or null unless this is an [AsyncError].
  Object? get error => null;

  /// Where [error] was thrown, or null unless this is an [AsyncError].
  StackTrace? get stackTrace => null;

  /// Whether this is a reload: loading while earlier data is kept.
  bool get isRefreshing => this is AsyncLoading<T> && previousData != null;

  /// How far the current load is, usually from 0 to 1, when the load
  /// reports it (`loadWithProgress`); null otherwise and when not loading.
  double? get progress => null;

  /// Whether a failed fetch is being tried again (`RetryPolicy`): loading
  /// with [AsyncLoading.attempt] above 0.
  bool get isRetrying {
    final self = this;
    return self is AsyncLoading<T> && self.attempt > 0;
  }

  /// Runs `fetch` and returns its result as [AsyncData], or what it threw
  /// as [AsyncError]; never throws (Riverpod's `AsyncValue.guard`). For
  /// code outside a store; inside one, `load` does this and more.
  ///
  /// ```dart
  /// final result = await Async.guard(() => api.fetchUser());
  /// ```
  static Future<Async<T>> guard<T>(FutureOr<T> Function() fetch) async {
    try {
      return AsyncData<T>(await fetch());
    } catch (error, stackTrace) {
      return AsyncError<T>(error, stackTrace);
    }
  }

  /// [when] with every builder optional: null for a state without one.
  /// Loading with kept data counts as loading.
  ///
  /// ```dart
  /// final message = store.state.whenOrNull(error: (e) => 'Failed: $e');
  /// ```
  R? whenOrNull<R>({
    R Function()? loading,
    R Function(Object error)? error,
    R Function(T data)? data,
  }) => switch (this) {
    AsyncLoading() => loading?.call(),
    AsyncError(error: final e) => error?.call(e),
    AsyncData(:final value) => data?.call(value),
  };

  /// [when] with every builder optional: [orElse] for a state without one.
  ///
  /// ```dart
  /// store.state.maybeWhen(data: (user) => Text(user), orElse: () => Spinner())
  /// ```
  R maybeWhen<R>({
    R Function()? loading,
    R Function(Object error)? error,
    R Function(T data)? data,
    required R Function() orElse,
  }) => switch (this) {
    AsyncLoading() when loading != null => loading(),
    AsyncError(error: final e) when error != null => error(e),
    AsyncData(:final value) when data != null => data(value),
    _ => orElse(),
  };

  /// Picks a builder by state class, each getting the whole state (with
  /// [AsyncLoading.progress], [AsyncError.stackTrace], kept data, ...).
  /// The same as a `switch` on the sealed class, as a method.
  R map<R>({
    required R Function(AsyncLoading<T> loading) loading,
    required R Function(AsyncError<T> error) error,
    required R Function(AsyncData<T> data) data,
  }) {
    final self = this;
    return switch (self) {
      AsyncLoading<T>() => loading(self),
      AsyncError<T>() => error(self),
      AsyncData<T>() => data(self),
    };
  }

  /// [map] with every builder optional: [orElse] for a state without one.
  R maybeMap<R>({
    R Function(AsyncLoading<T> loading)? loading,
    R Function(AsyncError<T> error)? error,
    R Function(AsyncData<T> data)? data,
    required R Function() orElse,
  }) {
    final self = this;
    return switch (self) {
      AsyncLoading<T>() when loading != null => loading(self),
      AsyncError<T>() when error != null => error(self),
      AsyncData<T>() when data != null => data(self),
      _ => orElse(),
    };
  }

  /// The same state with its data (loaded or kept) changed by [convert]:
  /// loading stays loading and an error stays an error (Riverpod's
  /// `whenData`). If [convert] throws on loaded data, the result is an
  /// [AsyncError] with that error.
  ///
  /// ```dart
  /// final count = Derived(() => orders.state.mapData((list) => list.length));
  /// ```
  Async<R> mapData<R>(R Function(T data) convert) {
    R? kept() {
      final previous = previousData;
      return previous == null ? null : convert(previous);
    }

    return switch (this) {
      AsyncLoading(:final progress, :final attempt) => AsyncLoading<R>(
        previousData: kept(),
        progress: progress,
        attempt: attempt,
      ),
      AsyncError(:final error, :final stackTrace) => AsyncError<R>(
        error,
        stackTrace,
        previousData: kept(),
      ),
      AsyncData(:final value, :final fromCache) => _mapValue(
        value,
        convert,
        fromCache,
      ),
    };
  }

  /// Picks a builder for the current state (FR-41). [empty], when given,
  /// is used for loaded data that is null or an empty `Iterable`, `Map` or
  /// `String`; without it [data] gets that value too.
  ///
  /// While reloading with earlier data kept ([isRefreshing]),
  /// [refreshing] gets that data, when given; else with [keepData] the
  /// [data] (or [empty]) builder gets it, so a pull-to-refresh list stays
  /// on screen instead of turning into a spinner. Otherwise, and on the
  /// first load, [loading] is used. Errors always go to [error] (the kept
  /// data is still in [data]).
  ///
  /// ```dart
  /// store.state.when(
  ///   loading: () => const Spinner(),
  ///   error: (e) => Text('$e'),
  ///   empty: () => const Text('No orders yet'),
  ///   data: (orders) => OrderList(orders),
  ///   keepData: true,
  /// )
  /// ```
  R when<R>({
    required R Function() loading,
    required R Function(Object error) error,
    required R Function(T data) data,
    R Function()? empty,
    bool keepData = false,
    R Function(T data)? refreshing,
  }) {
    R loaded(T value) =>
        empty != null && _isEmpty(value) ? empty() : data(value);
    return switch (this) {
      AsyncLoading(:final previousData?) when refreshing != null => refreshing(
        previousData,
      ),
      AsyncLoading(:final previousData?) when keepData => loaded(previousData),
      AsyncLoading() => loading(),
      AsyncError(error: final e) => error(e),
      AsyncData(:final value) => loaded(value),
    };
  }
}

/// [Async.mapData] for loaded data: [convert] errors become [AsyncError].
Async<R> _mapValue<T, R>(T value, R Function(T) convert, bool fromCache) {
  try {
    return AsyncData<R>(convert(value), fromCache: fromCache);
  } catch (error, stackTrace) {
    return AsyncError<R>(error, stackTrace);
  }
}

bool _isEmpty(Object? value) => switch (value) {
  null => true,
  Iterable() => value.isEmpty,
  Map() => value.isEmpty,
  String() => value.isEmpty,
  _ => false,
};

/// Work in progress. [previousData] is kept while reloading.
final class AsyncLoading<T> extends Async<T> {
  /// Creates a loading state, with [progress] when the work reports how
  /// far it is, and [attempt] above 0 while a failed fetch is retried.
  const AsyncLoading({this.previousData, this.progress, this.attempt = 0});

  @override
  final T? previousData;

  /// How far the work is, usually from 0 to 1; null when not reported.
  @override
  final double? progress;

  /// Which retry this is: 0 for the first try, 1 for the first retry, and
  /// so on (`RetryPolicy`). Lets the UI show "Retrying (2 of 3)…".
  final int attempt;

  @override
  T? get data => previousData;

  @override
  bool operator ==(Object other) =>
      other is AsyncLoading<T> &&
      other.previousData == previousData &&
      other.progress == progress &&
      other.attempt == attempt;

  @override
  int get hashCode =>
      Object.hash(AsyncLoading, previousData, progress, attempt);

  @override
  String toString() => [
    'AsyncLoading(previousData: $previousData',
    if (progress != null) ', progress: $progress',
    if (attempt != 0) ', attempt: $attempt',
    ')',
  ].join();
}

/// Loaded [value].
final class AsyncData<T> extends Async<T> {
  /// Creates a data state. [fromCache] marks [value] as read from saved
  /// data (`PersistedAsyncStore`), not yet refreshed.
  const AsyncData(this.value, {this.fromCache = false});

  /// The loaded value.
  final T value;

  /// Whether [value] was read from data saved for offline use and not
  /// loaded since (see `PersistedAsyncStore`). Always false otherwise.
  final bool fromCache;

  @override
  T? get data => value;

  @override
  T? get previousData => null;

  @override
  bool operator ==(Object other) =>
      other is AsyncData<T> &&
      other.value == value &&
      other.fromCache == fromCache;

  @override
  int get hashCode => Object.hash(AsyncData, value, fromCache);

  @override
  String toString() => 'AsyncData($value)';
}

/// The last load failed with [error]. [previousData] is kept.
final class AsyncError<T> extends Async<T> {
  /// Creates an error state.
  const AsyncError(this.error, this.stackTrace, {this.previousData});

  /// What was thrown.
  @override
  final Object error;

  /// Where it was thrown.
  @override
  final StackTrace stackTrace;

  @override
  final T? previousData;

  @override
  T? get data => previousData;

  @override
  bool operator ==(Object other) =>
      other is AsyncError<T> &&
      other.error == error &&
      other.stackTrace == stackTrace &&
      other.previousData == previousData;

  @override
  int get hashCode => Object.hash(AsyncError, error, stackTrace, previousData);

  @override
  String toString() => 'AsyncError($error, previousData: $previousData)';
}

/// A [Store] whose state is an [Async] (FR-05).
///
/// ```dart
/// class UserStore extends AsyncStore<User> {
///   UserStore(this.api);
///   final Api api;
///   Future<void> refresh() => load(api.fetchUser);
/// }
/// ```
abstract class AsyncStore<T> extends Store<Async<T>> {
  /// Starts in [AsyncLoading]; [label] names the store in DevTools (see
  /// [label]).
  AsyncStore({String? label}) : super(AsyncLoading<T>(), label: label);

  /// Starts with [value] already loaded.
  AsyncStore.data(T value, {String? label})
    : super(AsyncData<T>(value), label: label);

  int _loadToken = 0;

  /// The stale check and setter of the load whose fetch is being called,
  /// set only while that call starts: [loadWithProgress] reads it there, so
  /// a progress report follows the same rules as that load's result (not
  /// those of a newer load started meanwhile).
  (bool Function(), void Function(Async<T>, String?))? _fetchGate;

  /// Sets loading (keeping earlier data), runs [fetch], then sets data or
  /// error. Errors become [AsyncError] and go to the observer; they are not
  /// rethrown. If [load] is called again before [fetch] finishes, only the
  /// newest call's result is applied.
  ///
  /// With [retry], a failed [fetch] is tried again after a delay that
  /// doubles each time; the state stays loading meanwhile (FR-24); with
  /// `retry.showAttempts`, [AsyncLoading.attempt] counts the retries. Only
  /// errors that `retry.when` accepts are retried, when it is given.
  @protected
  Future<void> load(FutureOr<T> Function() fetch, {RetryPolicy? retry}) async {
    if (_disposed) {
      assert(_debugChangedAfterDispose(this));
      return;
    }
    // From a cancelled run nothing changes, so nothing is dropped either:
    // a load or stream already running stays the newest.
    if (_cancelledLive > 0 && _inCancelledRun()) return;
    final token = ++_loadToken;
    if (_extras != null) _stopListening(this); // the newest source wins
    final name = _nameNow();
    final trace = _traceNow();
    // Set when the caller's run is cancelled while the state from before
    // this load was itself loading: putting that back would leave the cell
    // loading for good, so this load's own result lands instead (outside
    // the cancelled run).
    var landAfterCancel = false;
    final before = peek;
    bool stale() {
      final run = Zone.current[_runKey];
      if (_disposed || token != _loadToken) return true;
      if (run is! _Run || !run.cancelled) return false;
      // Landing after a cancel only replaces the loading state this load
      // left behind: once a newer change (a plain set from the next run)
      // replaced it, the cancelled run's result is stale (FR-06).
      if (landAfterCancel) return peek is! AsyncLoading<T>;
      // The run was cancelled but the onCancel microtask has not run yet
      // (the result arrived in the same event as the cancel). Decide here,
      // the same way it would: if the state from before was loading, this
      // result lands outside the run instead of being dropped for good.
      // Not when a newer call of the same task replaced the run: only the
      // latest call's result is kept (FR-06).
      if (before is AsyncLoading<T> &&
          peek is AsyncLoading<T> &&
          !run.superseded) {
        landAfterCancel = true;
        return false;
      }
      return true;
    }

    void setAs(Async<T> state, String? name) => landAfterCancel
        ? runZoned(() => _set(state, name), zoneValues: {_runKey: null})
        : _set(state, name);
    void put(Async<T> state) => setAs(state, name);
    final gate = (stale, setAs);

    final caller = Zone.current[_runKey];
    void Function()? onCancel;
    if (caller is _Run) {
      // The caller's run is cancelled before the result arrives: the
      // result will be refused, so put back the state from before this
      // load instead of leaving it loading for good. After a microtask, so
      // a newer load started at once (a restartable) simply takes over.
      // In the load's own zone (its action, if any), minus the run, and
      // guarded: a refused change (ActionRule) is reported, not uncaught.
      final zone = Zone.current;
      onCancel = () => scheduleMicrotask(() {
        if (_disposed || token != _loadToken || peek is! AsyncLoading<T>) {
          return;
        }
        // Superseded by a newer call of the same task: put back the state
        // from before, as for any cancelled load; the newer call decides.
        if (before is AsyncLoading<T> && !caller.superseded) {
          landAfterCancel = true;
          return;
        }
        _loadToken++;
        try {
          zone.run(
            () =>
                runZoned(() => _set(before, name), zoneValues: {_runKey: null}),
          );
        } catch (error, stackTrace) {
          _reportError(error, stackTrace, _nameFrom(name, trace));
        }
      });
      (caller._onCancel ??= []).add(onCancel);
    }
    try {
      await _loadAttempts(fetch, retry, name, trace, gate, put);
    } finally {
      if (onCancel != null) (caller as _Run)._onCancel?.remove(onCancel);
    }
  }

  Future<void> _loadAttempts(
    FutureOr<T> Function() fetch,
    RetryPolicy? retry,
    String? name,
    StackTrace? trace,
    (bool Function(), void Function(Async<T>, String?)) gate,
    void Function(Async<T> state) put,
  ) async {
    final (stale, _) = gate;
    _set(AsyncLoading<T>(previousData: peek.data), name);
    // A listener told of the loading state started a newer load (or
    // disposed the store): this fetch would be wasted.
    if (stale()) return;
    for (var attempt = 0; ; attempt++) {
      try {
        final FutureOr<T> pending;
        final outer = _fetchGate;
        _fetchGate = gate;
        try {
          pending = fetch();
        } finally {
          // Not kept past the call: it holds the state from before.
          _fetchGate = outer;
        }
        final value = await pending;
        if (!stale()) put(AsyncData<T>(value));
        return;
      } catch (error, stackTrace) {
        if (stale()) return;
        if (retry != null &&
            attempt < retry.times &&
            _retries(retry, error, stackTrace, _nameFrom(name, trace))) {
          if (retry.showAttempts) {
            put(AsyncLoading<T>(previousData: peek.data, attempt: attempt + 1));
          }
          await Future<void>.delayed(retry.delay * (1 << attempt));
          if (stale()) return;
          continue;
        }
        put(AsyncError<T>(error, stackTrace, previousData: peek.data));
        _reportError(error, stackTrace, _nameFrom(name, trace));
        return;
      }
    }
  }

  /// Whether `retry.when` accepts [error] (no `when`: every error). If
  /// `when` throws, that error is reported and [error] is not retried.
  bool _retries(
    RetryPolicy retry,
    Object error,
    StackTrace stackTrace,
    String? name,
  ) {
    final when = retry.when;
    if (when == null) return true;
    try {
      return when(error);
    } catch (whenError, whenStack) {
      _reportError(whenError, whenStack, name);
      return false;
    }
  }

  /// [load] for work that reports how far it is (an upload, a download, a
  /// multi-step import): [fetch] gets a `report` function; each call sets
  /// [AsyncLoading.progress] (usually 0 to 1) while this load is still the
  /// newest. Calls after the result, or from a superseded load, are
  /// ignored. Everything else is as in [load].
  ///
  /// ```dart
  /// Future<void> upload(File file) => loadWithProgress(
  ///   (report) => api.upload(file, onProgress: report),
  /// );
  /// ```
  @protected
  Future<void> loadWithProgress(
    FutureOr<T> Function(void Function(double progress) report) fetch, {
    RetryPolicy? retry,
  }) {
    final name = _nameNow();
    return load(() {
      // Read when the fetch starts (also on a retry or a reload): this
      // load's own stale check and setter, so a report lands exactly when
      // this load's result would.
      final gate = _fetchGate;
      return fetch((progress) => _reportProgress(gate, progress, name));
    }, retry: retry);
  }

  void _reportProgress(
    (bool Function(), void Function(Async<T>, String?))? gate,
    double progress,
    String? name,
  ) {
    if (gate == null || _disposed) return;
    final (stale, put) = gate;
    // Stale also covers a superseded load (newer token) and a cancelled
    // run whose result would not land.
    if (stale()) return;
    final now = peek;
    if (now is! AsyncLoading<T>) return;
    put(
      AsyncLoading<T>(
        previousData: now.previousData,
        progress: progress,
        attempt: now.attempt,
      ),
      name,
    );
  }

  /// Follows [stream]: loading (keeping earlier data) until its first
  /// event, then each event as [AsyncData] and each error as [AsyncError]
  /// (reported to the observer; the stream goes on). For Firestore,
  /// sockets, database watchers, connectivity (FEATURE_PARITY row 44).
  ///
  /// The newest source wins: a second [listenTo] cancels the first
  /// stream, and so does [load]; a load still running when [listenTo] is
  /// called is dropped. The stream is cancelled when the store is
  /// disposed. Changes are named after the calling method.
  ///
  /// ```dart
  /// class OrdersStore extends AsyncStore<List<Order>> {
  ///   OrdersStore(Repo repo) {
  ///     listenTo(repo.watchOrders());
  ///   }
  /// }
  /// ```
  @protected
  void listenTo(Stream<T> stream) =>
      _listenToStream(this, stream, _nameNow(), _traceNow());
}

/// The stream each [AsyncCell.stream] opens, for [AsyncCell.reload].
/// Outside the cell, so other cells carry no field for it.
final Expando<Function> _streamOpeners = Expando('lucia.streamOpener');
bool _anyStreamOpener = false;

/// A ready-made [AsyncStore] that anyone may load (FR-77), as [Cell] is
/// for plain values: no store class needed for one async value.
///
/// ```dart
/// final results = AsyncCell<List<Product>>.data(const []);
/// onChanged: (q) => results.loadDebounced(
///   const Duration(milliseconds: 300), () => api.search(q)),
/// Button('Retry', onTap: results.reload);
/// ```
final class AsyncCell<T> extends AsyncStore<T> {
  /// Starts in [AsyncLoading]; [label] names the cell in DevTools (see
  /// [label]).
  AsyncCell({super.label});

  /// Starts with [value] already loaded.
  AsyncCell.data(super.value, {super.label}) : super.data();

  /// Follows the stream [open] returns, at once: loading until the first
  /// event, then each event as data and each error as an error (the
  /// stream goes on). [reload] calls [open] again. Cancelled on dispose.
  ///
  /// ```dart
  /// late final orders = own(AsyncCell.stream(() => repo.watchOrders()));
  /// ```
  AsyncCell.stream(Stream<T> Function() open, {super.label}) {
    _anyStreamOpener = true;
    _streamOpeners[this] = open;
    _open(open);
  }

  void _open(Stream<T> Function() open) {
    final Stream<T> stream;
    try {
      stream = open();
    } catch (error, stackTrace) {
      _stopListening(this);
      _loadToken++;
      _set(AsyncError<T>(error, stackTrace, previousData: peek.data), null);
      _reportError(error, stackTrace, null);
      return;
    }
    super.listenTo(stream);
  }

  FutureOr<T> Function()? _lastFetch;
  RetryPolicy? _lastRetry;

  /// Sets loading, runs [fetch], then sets data or error; only the newest
  /// call's result is applied. Public, unlike [AsyncStore.load].
  ///
  /// A direct call is newer than a [loadDebounced] call still waiting for
  /// its quiet time, so that one is dropped (its future completes).
  @override
  Future<void> load(FutureOr<T> Function() fetch, {RetryPolicy? retry}) {
    // From a cancelled run nothing changes: see [set].
    if (_cancelledLive > 0 && _inCancelledRun()) return Future<void>.value();
    _extras?.tasks[loadDebounced]?.stop();
    return _load(fetch, retry);
  }

  Future<void> _load(FutureOr<T> Function() fetch, RetryPolicy? retry) {
    _lastFetch = fetch;
    _lastRetry = retry;
    if (_anyStreamOpener) _streamOpeners[this] = null;
    return super.load(fetch, retry: retry);
  }

  /// [load] with progress reports: see [AsyncStore.loadWithProgress].
  /// Public, unlike there; [reload] repeats it, progress included.
  @override
  Future<void> loadWithProgress(
    FutureOr<T> Function(void Function(double progress) report) fetch, {
    RetryPolicy? retry,
  }) => super.loadWithProgress(fetch, retry: retry);

  /// Follows [stream]: see [AsyncStore.listenTo]. Public, unlike there.
  /// A one-off stream cannot be reopened, so after this [reload] does
  /// nothing; use [AsyncCell.stream] for a stream it can reopen.
  @override
  void listenTo(Stream<T> stream) {
    if (_cancelledLive > 0 && _inCancelledRun()) return; // see [set]
    _extras?.tasks[loadDebounced]?.stop();
    _lastFetch = null;
    if (_anyStreamOpener) _streamOpeners[this] = null;
    super.listenTo(stream);
  }

  /// Loads [fetch] once no further call came for [wait]; a load still
  /// running from an earlier call is cancelled, so the latest call wins
  /// (a search box).
  Future<void> loadDebounced(
    Duration wait,
    FutureOr<T> Function() fetch, {
    RetryPolicy? retry,
  }) {
    if (_cancelledLive > 0 && _inCancelledRun()) {
      return Future<void>.value(); // see [set]
    }
    _debounceGen++;
    return debounced(loadDebounced, wait, () => _load(fetch, retry));
  }

  /// Counts accepted [loadDebounced] calls, so [set] can tell whether one
  /// of its own listeners started one while it notified.
  int _debounceGen = 0;

  /// Runs the last fetch again (a Retry button), or reopens the stream of
  /// an [AsyncCell.stream]. Does nothing before the first load.
  Future<void> reload() {
    final fetch = _lastFetch;
    if (fetch == null) {
      final open = _anyStreamOpener ? _streamOpeners[this] : null;
      if (open is Stream<T> Function()) {
        if (_cancelledLive > 0 && _inCancelledRun()) return Future.value();
        _extras?.tasks[loadDebounced]?.stop();
        _open(open);
      }
      return Future<void>.value();
    }
    return load(fetch, retry: _lastRetry);
  }

  /// Replaces the state. Public, unlike [Store.set]. A load still running
  /// is older than this call, so its result is dropped, and a
  /// [loadDebounced] call still waiting for its quiet time is dropped (its
  /// future completes). A stream it follows goes on: its next event is
  /// newer than this call. From a cancelled run nothing changes.
  @override
  void set(Async<T> value) {
    // A load or loadDebounced that a listener starts while this call
    // notifies is newer than this call, so it must stay: only what was
    // running before is dropped.
    final token = _loadToken;
    final debounceGen = _debounceGen;
    super.set(value); // may throw under ActionRule.required: no change
    // Refused there, so it must not drop anything either.
    if (_cancelledLive > 0 && _inCancelledRun()) return;
    if (_loadToken == token) _loadToken++;
    if (_debounceGen == debounceGen) _extras?.tasks[loadDebounced]?.stop();
  }
}

/// How `AsyncStore.load` retries a failed fetch (FR-24): up to [times]
/// more attempts, waiting [delay], then twice that, and so on; only the
/// errors [when] accepts, if it is given.
///
/// ```dart
/// load(api.quote, retry: RetryPolicy(when: (e) => e is TimeoutException));
/// ```
final class RetryPolicy {
  /// Creates a retry policy.
  const RetryPolicy({
    this.times = 3,
    this.delay = const Duration(milliseconds: 200),
    this.when,
    this.showAttempts = false,
  });

  /// Extra attempts after the first failure.
  final int times;

  /// Wait before the first retry; doubles for each next one.
  final Duration delay;

  /// Which errors are retried: those for which it returns true. Null (the
  /// default) retries every error. An error it rejects fails at once,
  /// whatever attempts are left. If it throws, that error is reported and
  /// the failure is not retried.
  final bool Function(Object error)? when;

  /// Whether each retry is shown in the state: the store changes to
  /// `AsyncLoading(attempt: 1)`, then 2, and so on, so the UI can say
  /// "Retrying (2 of 3)…". Off by default: the state then stays one
  /// unchanged `AsyncLoading` until the result, with no extra rebuilds.
  final bool showAttempts;
}
