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

  @override
  bool _persistable(Async<T> state) =>
      state is AsyncData<T> && !state.fromCache;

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
