part of '../core.dart';

/// An [AsyncStore] whose loaded data is saved for offline use (FR-26,
/// FEATURE_PARITY row 94): the next start shows the saved data at once,
/// marked [AsyncData.fromCache], while your `load` fetches fresh data.
///
/// ```dart
/// class ProductsStore extends PersistedAsyncStore<List<Product>> {
///   ProductsStore(this.api);
///   final Api api;
///   @override String get persistKey => 'products';
///   @override Object? dataToJson(List<Product> data) => [for (final p in data) p.toJson()];
///   @override List<Product> dataFromJson(Object? json) =>
///       [for (final j in json! as List) Product.fromJson(j! as Map<String, Object?>)];
///   Future<void> refresh() => load(api.products);
/// }
/// ```
///
/// What happens:
///
/// * On first use the saved data, if any, becomes `AsyncData(saved,
///   fromCache: true)`. Nothing saved: the store starts in `AsyncLoading`.
/// * `load` then shows `AsyncLoading(previousData: saved)`, so a screen
///   keeps showing the saved data. If it succeeds, `AsyncData(fresh)`
///   (`fromCache: false`) is shown and saved. If it fails, the state is
///   `AsyncError(previousData: saved)`: offline, the saved data is still
///   there ([isFromCache] stays true).
/// * Only fresh data is saved, never loading, error or cached states, so
///   an offline start does not renew the saved data's age.
///
/// Versions, [migrate] and expiry ([persistMaxAge], [persistExpiresAt])
/// work as for [Persist]: expired saved data is deleted and ignored.
abstract class PersistedAsyncStore<T> extends AsyncStore<T>
    with Persist<Async<T>> {
  /// Starts in [AsyncLoading], or with saved data when there is any.
  PersistedAsyncStore({super.label});

  T? _cached;
  bool _hasCached = false;

  /// Converts loaded [data] to a JSON value (maps, lists, strings,
  /// numbers, bools, null).
  Object? dataToJson(T data);

  /// Converts saved JSON back to the data.
  T dataFromJson(Object? json);

  @override
  Object? toJson(Async<T> state) => dataToJson((state as AsyncData<T>).value);

  @override
  Async<T> fromJson(Object? json) {
    final value = dataFromJson(json);
    _cached = value;
    _hasCached = true;
    return AsyncData<T>(value, fromCache: true);
  }

  /// [data] as JSON for the transition log, `(false, null)` when it does
  /// not convert.
  (bool, Object?) _dataJson(T data) {
    try {
      final json = dataToJson(data);
      jsonEncode(json);
      return (true, json);
    } catch (_) {
      return (false, null);
    }
  }

  /// The kind of [state] for a `TransitionLog` export, so an import can
  /// rebuild loading and error states and tell exported text from data:
  /// `{'kind': 'data', 'fromCache': ...}` (the data itself is the entry's
  /// value), `{'kind': 'loading', 'previousData': ..., ...}`,
  /// `{'kind': 'error', 'error': text, ...}` or `{'kind': 'text'}` when
  /// the data did not convert.
  Map<String, Object?> _logState(Object? state) {
    const text = {'kind': 'text'};
    Map<String, Object?>? previous(T? data) {
      if (data == null) return const {};
      final (ok, json) = _dataJson(data);
      return ok ? {'previousData': json} : null;
    }

    switch (state) {
      case AsyncData<T>(:final value, :final fromCache):
        return _dataJson(value).$1
            ? {'kind': 'data', 'fromCache': fromCache}
            : text;
      case AsyncLoading<T>(
        :final previousData,
        :final progress,
        :final attempt,
      ):
        final data = previous(previousData);
        if (data == null) return text;
        return {
          'kind': 'loading',
          ...data,
          if (progress != null) 'progress': progress,
          if (attempt != 0) 'attempt': attempt,
        };
      case AsyncError<T>(:final error, :final previousData):
        final data = previous(previousData);
        if (data == null) return text;
        return {'kind': 'error', 'error': '$error', ...data};
      default:
        return text;
    }
  }

  /// A state rebuilt from a `TransitionLog` export ([json] is the entry's
  /// value, [kind] its [_logState]), with no effect on this store (unlike
  /// [fromJson], which marks the saved copy). Throws when it is not one.
  Async<T> _logImport(Object? json, Object? kind) {
    if (kind is! Map) {
      // An export without kinds: the value is data or text.
      return AsyncData<T>(dataFromJson(json), fromCache: true);
    }
    T? previous() => kind.containsKey('previousData')
        ? dataFromJson(kind['previousData'])
        : null;
    switch (kind['kind']) {
      case 'data':
        return AsyncData<T>(
          dataFromJson(json),
          fromCache: kind['fromCache'] == true,
        );
      case 'loading':
        final progress = kind['progress'];
        final attempt = kind['attempt'];
        return AsyncLoading<T>(
          previousData: previous(),
          progress: progress is num ? progress.toDouble() : null,
          attempt: attempt is int ? attempt : 0,
        );
      case 'error':
        return AsyncError<T>(
          '${kind['error']}',
          StackTrace.empty,
          previousData: previous(),
        );
    }
    throw const FormatException('not a state');
  }

  @override
  bool _persistable(Async<T> state) =>
      state is AsyncData<T> && !state.fromCache;

  // Fresh data ends the cached copy at once, not when [isFromCache] is next
  // read: a fresh value identical to the cached one (a small int, a bool)
  // would otherwise count as cached in the next `AsyncLoading`.
  @override
  void _scheduleSave() {
    final current = _value;
    if (current is AsyncData<T> && !current.fromCache) {
      _cached = null;
      _hasCached = false;
    }
    super._scheduleSave();
  }

  /// Whether the data the state shows is still the saved copy: true from
  /// the restored `AsyncData`, through `AsyncLoading` and `AsyncError`
  /// while it is the newest data, until fresh data arrives. Subscribes
  /// like `state` inside a `Watch`.
  ///
  /// ```dart
  /// if (store.isFromCache) const Banner('Showing saved data'),
  /// ```
  bool get isFromCache {
    final current = state;
    if (current is AsyncData<T> && !current.fromCache) {
      _cached = null;
      _hasCached = false;
      return false;
    }
    return current is AsyncData<T>
        ? current.fromCache
        : _hasCached && identical(current.data, _cached);
  }
}

/// A ready-made [PersistedAsyncStore] that anyone may load, as [AsyncCell]
/// is for [AsyncStore]: no store class needed for one saved async value.
///
/// ```dart
/// final products = PersistedAsyncCell<List<Product>>('products',
///     toJson: (list) => [for (final p in list) p.toJson()],
///     fromJson: (json) => [for (final j in json! as List) Product.fromJson(j! as Map<String, Object?>)]);
/// products.load(api.products);
/// ```
///
/// `bool`, `int`, `double`, `num` and `String` data need no [toJson] or
/// [fromJson].
final class PersistedAsyncCell<T> extends PersistedAsyncStore<T> {
  /// Creates a cell saved under [persistKey]. Throws an [ArgumentError]
  /// when [fromJson] is missing for data that is not a JSON scalar.
  PersistedAsyncCell(
    this.persistKey, {
    Object? Function(T data)? toJson,
    T Function(Object? json)? fromJson,
    int persistVersion = 1,
    Object? Function(int fromVersion, Object? json)? migrate,
    Duration? persistMaxAge,
    DateTime? Function(T data)? persistExpiresAt,
    super.label,
  }) : _toJson = toJson,
       _fromJson = fromJson,
       _saveVersion = persistVersion,
       _migrate = migrate,
       _maxAge = persistMaxAge,
       _expiresAt = persistExpiresAt {
    if (fromJson == null && !_isJsonScalar<T>()) {
      throw ArgumentError(
        'PersistedAsyncCell<$T> needs fromJson: (and toJson: unless the '
        'data is already JSON); only bool, int, double, num and String '
        'values are read back without it.',
      );
    }
    if (persistVersion < 1) {
      throw ArgumentError.value(
        persistVersion,
        'persistVersion',
        'must be 1 or more',
      );
    }
  }

  @override
  final String persistKey;

  final Object? Function(T data)? _toJson;
  final T Function(Object? json)? _fromJson;
  final int _saveVersion;
  final Object? Function(int fromVersion, Object? json)? _migrate;
  final Duration? _maxAge;
  final DateTime? Function(T data)? _expiresAt;
  FutureOr<T> Function()? _lastFetch;
  RetryPolicy? _lastRetry;

  @override
  int get persistVersion => _saveVersion;

  @override
  Object? migrate(int fromVersion, Object? json) =>
      _migrate?.call(fromVersion, json);

  @override
  Duration? get persistMaxAge => _maxAge;

  @override
  DateTime? persistExpiresAt(Async<T> state) {
    final convert = _expiresAt;
    return convert == null || state is! AsyncData<T>
        ? null
        : convert(state.value);
  }

  @override
  Object? dataToJson(T data) {
    final convert = _toJson;
    return convert == null ? data : convert(data);
  }

  @override
  T dataFromJson(Object? json) {
    final convert = _fromJson;
    return convert != null ? convert(json) : _scalarFromJson<T>(json);
  }

  /// Sets loading (keeping saved data), runs [fetch], then sets data or
  /// error; only the newest call's result is applied. Public, unlike
  /// [AsyncStore.load].
  @override
  Future<void> load(FutureOr<T> Function() fetch, {RetryPolicy? retry}) {
    // From a cancelled run nothing changes, not even what [reload] repeats.
    if (_cancelledLive > 0 && _inCancelledRun()) return Future<void>.value();
    _lastFetch = fetch;
    _lastRetry = retry;
    return super.load(fetch, retry: retry);
  }

  /// Runs the last fetch again (a Retry button). Does nothing before the
  /// first load.
  Future<void> reload() {
    final fetch = _lastFetch;
    if (fetch == null) return Future<void>.value();
    return load(fetch, retry: _lastRetry);
  }
}
