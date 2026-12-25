// Server data cached by key: stale times, shared requests, invalidation,
// polling, refetch on resume, optimistic changes (TanStack Query,
// Riverpod's family + invalidate). Its own library: an app that never
// makes a `CachedQuery` links none of it.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import '../core.dart';

/// Release builds drop the DevTools support below (a constant).
const bool _isProduct = bool.fromEnvironment('dart.vm.product');

/// The key of a cell's fetch task (for `restartable`).
void _fetchTask() {}

/// Data fetched from a server, cached per key and shared by every screen
/// that shows it (TanStack Query's `useQuery`, Riverpod's `FutureProvider`
/// family with `ref.invalidate`).
///
/// `query[key]` is an [AsyncStore] ([QueryCell]) for that key, made and
/// fetched on first use. Every reader of the same key gets the same cell,
/// so one request serves them all, and a fetch already running is shared
/// instead of starting another.
///
/// ```dart
/// final user = CachedQuery<int, String>((id) => api.userName(id));
///
/// Watch((_) => user[7].state.when(
///   loading: () => const Text('...'),
///   data: Text.new,
///   error: (e) => Text('$e'),
/// ));
/// ```
///
/// All options are optional:
///
/// - [staleAfter]: how long fetched data counts as fresh. While fresh, a
///   new reader, [fetch], [refetchStale] and resume do not fetch again.
///   `Duration.zero` (the default) means data is stale at once, so every
///   screen that starts showing it refetches in the background (with the
///   old data still on screen); `null` means never stale: only
///   [invalidate] and [QueryCell.refetch] fetch again.
/// - [keepFor]: how long a cell nobody follows stays cached before it is
///   disposed (default 5 minutes; `null` keeps it until [remove] or
///   [dispose]).
/// - [refetchEvery]: polls while at least one widget or effect follows
///   the cell.
/// - [retry]: as in [AsyncStore.load].
///
/// Errors become [AsyncError] and go to the observer, as with
/// [AsyncStore.load]; data from before stays in [Async.data].
///
/// A cell is disposed when [keepFor] runs out with no one following it:
/// read `query[key]` each time rather than keeping the cell in a field.
/// Make a [CachedQuery] once (a top-level `final`, or owned by a store) and
/// [dispose] it when done.
final class CachedQuery<K, T> implements Disposable {
  /// Creates a query that loads the data for a key with [fetch].
  CachedQuery(
    FutureOr<T> Function(K key) fetch, {
    this.staleAfter = Duration.zero,
    this.keepFor = const Duration(minutes: 5),
    this.refetchEvery,
    this.retry,
    this.label,
  }) : _fetch = fetch {
    _live.add(this);
    if (!_isProduct) _QueryDevTools.register();
  }

  /// Every query not yet disposed (for [refetchStale]); created by the
  /// first query.
  static final Set<CachedQuery<Object?, Object?>> _live = {};

  final FutureOr<T> Function(K key) _fetch;

  /// How long fetched data counts as fresh; null means until invalidated.
  final Duration? staleAfter;

  /// How long a cell nobody follows stays cached; null means forever.
  final Duration? keepFor;

  /// The polling interval while followed, or null for none.
  final Duration? refetchEvery;

  /// Retry policy for failed fetches, or null for none.
  final RetryPolicy? retry;

  /// Names the cells in DevTools and logs: `label[key]`.
  final String? label;

  final Map<K, QueryCell<K, T>> _cells = {};
  bool _disposed = false;

  /// Whether [dispose] was called.
  bool get isDisposed => _disposed;

  /// The cell for [key]: the cached one, or a new one that starts fetching
  /// at once.
  QueryCell<K, T> operator [](K key) {
    _checkOpen();
    final found = _cells[key];
    if (found != null) return found;
    final cell = _cells[key] = QueryCell<K, T>._(this, key);
    cell._scheduleRemoval();
    unawaited(cell._start(force: false));
    return cell;
  }

  /// The cached cell for [key], or null; never creates or fetches.
  QueryCell<K, T>? cached(K key) => _cells[key];

  /// The keys cached now.
  Iterable<K> get keys => List<K>.unmodifiable(_cells.keys);

  /// The data for [key]: the cached data while fresh, otherwise fetched
  /// (sharing a fetch already running). Fails with the fetch's error.
  /// Use it outside widgets, for example in a store method or a route
  /// guard.
  Future<T> fetch(K key) async {
    final cell = this[key];
    await cell.fetchIfStale();
    return cell.future;
  }

  /// Fetches [key] into the cache if it is missing or stale, so a screen
  /// opened later shows it at once. Never fails: errors stay in the cell.
  Future<void> prefetch(K key) => this[key].fetchIfStale();

  /// The cached data for [key], or null; never fetches.
  T? dataOf(K key) => _cells[key]?.peek.data;

  /// Puts [value] in the cache for [key] (after a save returned the new
  /// object, say). Creates the cell without fetching when it is missing.
  void setData(K key, T value) {
    _checkOpen();
    if (inCancelledRun) return; // a stale save: nothing changes
    final found = _cells[key];
    if (found != null) {
      found.setData(value);
      return;
    }
    final cell = _cells[key] = QueryCell<K, T>._data(this, key, value);
    cell._scheduleRemoval();
  }

  /// Changes the cached data of every key that has data; [change] gets the
  /// key and the data. Cells without data are left alone.
  void updateAll(T Function(K key, T data) change) {
    for (final cell in _cells.values.toList()) {
      if (!cell.peek.hasData || cell.isDisposed) continue;
      cell.setData(change(cell.key, cell.peek.data as T));
    }
  }

  /// Marks the data of the keys [where] accepts (all keys when null) as
  /// stale: cells followed now fetch again at once (keeping their data on
  /// screen meanwhile); the others fetch when next followed or fetched.
  /// The future completes when those fetches end.
  Future<void> invalidate([bool Function(K key)? where]) => Future.wait([
    for (final cell in _cells.values.toList())
      if (where == null || where(cell.key)) cell._invalidate(),
  ]);

  /// Forgets [key]: its cell is disposed.
  void remove(K key) => _cells.remove(key)?.dispose();

  /// Forgets every key.
  void clear() {
    final cells = _cells.values.toList();
    _cells.clear();
    for (final cell in cells) {
      cell.dispose();
    }
  }

  /// Fetches again every stale cell, of every query, that is followed
  /// now. Call it when the app comes back to the foreground or the
  /// network comes back (`RefetchOnResume` in `flutter_lucia` does both).
  static Future<void> refetchStale() => Future.wait([
    for (final query in _live.toList())
      for (final cell in query._cells.values.toList())
        if (cell._active) cell.fetchIfStale(),
  ]);

  /// Disposes every cell; later use throws a [StateError].
  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _live.remove(this);
    clear();
    if (!_isProduct) _QueryDevTools.changed();
  }

  void _checkOpen() {
    if (_disposed) {
      throw StateError(
        '${label ?? 'CachedQuery<$K, $T>'} was used after dispose.',
      );
    }
  }

  void _forget(QueryCell<K, T> cell) {
    if (identical(_cells[cell.key], cell)) _cells.remove(cell.key);
    cell.dispose();
  }
}

/// The cached data of one key of a [CachedQuery]: an [AsyncStore] that knows
/// whether its data is stale, shares running fetches, and can show a
/// change before the server confirms it ([optimistic]).
final class QueryCell<K, T> extends AsyncStore<T> with StoreHooks<Async<T>> {
  QueryCell._(this.query, this.key) : super(label: _labelOf(query, key)) {
    if (!_isProduct) _QueryDevTools.changed();
  }

  QueryCell._data(this.query, this.key, T value)
    : super.data(value, label: _labelOf(query, key)) {
    _markFresh();
    if (!_isProduct) _QueryDevTools.changed();
  }

  static String _labelOf(CachedQuery<Object?, Object?> query, Object? key) =>
      '${query.label ?? 'CachedQuery'}[$key]';

  /// The query this cell belongs to.
  final CachedQuery<K, T> query;

  /// The key this cell holds data for.
  final K key;

  Future<void>? _inFlight;
  Timer? _freshTimer;
  Timer? _removeTimer;
  Timer? _poll;

  /// [CachedQuery.keepFor] ran out while a fetch was running: start it
  /// again once the fetch ends.
  bool _removeAfterFetch = false;
  bool _stale = true;
  bool _active = false;

  /// Whether the data is missing, older than [CachedQuery.staleAfter], or
  /// invalidated.
  bool get isStale => _stale;

  /// Whether a fetch is running now (also while the old data is shown).
  bool get isFetching => _inFlight != null;

  /// Fetches now, even when the data is fresh, keeping the data on screen
  /// meanwhile (pull-to-refresh). A fetch already running is replaced.
  Future<void> refetch() => _start(force: true);

  /// Fetches when the data is stale or the last fetch failed; otherwise
  /// does nothing. A fetch already running is shared.
  Future<void> fetchIfStale() => _stale || peek is AsyncError<T>
      ? _start(force: false)
      : Future<void>.value();

  /// Replaces the data with [value] (marked fresh), cancelling a running
  /// fetch so its older result cannot overwrite it.
  void setData(T value) {
    if (isDisposed) return;
    // From a cancelled run the change is refused (see [Store.set]), so the
    // running fetch must not be cancelled either.
    if (inCancelledRun) return;
    _cancelFetch();
    final before = peek;
    final next = AsyncData<T>(value);
    set(next);
    // An equal value does not notify (FR-02), so onChange did not run:
    // the data is still confirmed, so mark it fresh without notifying.
    if (identical(peek, before) && before == next) {
      _markFresh();
      if (!_isProduct) _QueryDevTools.changed();
    }
  }

  /// Shows `change(data)` at once, then runs [commit] (the server call).
  /// When [commit] fails, the data from before is put back and the error
  /// is rethrown. With [refetch] (default), the key is fetched again
  /// afterwards either way, so the screen ends on the server's version.
  /// A running fetch is cancelled first, so it cannot overwrite the
  /// change. Throws a [StateError] when there is no data yet.
  ///
  /// ```dart
  /// await todos[listId].optimistic(
  ///   (items) => [...items, draft],
  ///   () => api.addTodo(listId, draft),
  /// );
  /// ```
  Future<R> optimistic<R>(
    T Function(T data) change,
    FutureOr<R> Function() commit, {
    bool refetch = true,
  }) async {
    final before = peek;
    if (!before.hasData) {
      throw StateError('$label has no data yet to change optimistically.');
    }
    final old = before.data as T;
    setData(change(old));
    final shown = peek;
    try {
      final result = await commit();
      if (refetch) unawaited(_invalidate());
      return result;
    } catch (_) {
      // Roll back only if nothing changed the data since.
      if (!isDisposed && identical(peek, shown)) setData(old);
      if (refetch) unawaited(_invalidate());
      rethrow;
    }
  }

  @override
  void onChange(Async<T> previous, Async<T> next) {
    if (next is AsyncData<T>) _markFresh();
    if (!_isProduct) _QueryDevTools.changed();
  }

  @override
  void onActive() {
    _active = true;
    _removeTimer?.cancel();
    _removeTimer = null;
    // A fetch running now (often the one that made this cell) gives the
    // new reader fresh data: no second request.
    if (_inFlight != null) {
      _startPolling();
      if (!_isProduct) _QueryDevTools.changed();
      return;
    }
    // The first reader often subscribes while a widget builds: start the
    // fetch (which shows loading) after the build.
    scheduleMicrotask(() {
      if (_active && !isDisposed) unawaited(fetchIfStale());
    });
    _startPolling();
    if (!_isProduct) _QueryDevTools.changed();
  }

  void _startPolling() {
    final every = query.refetchEvery;
    if (every != null) {
      _poll ??= Timer.periodic(every, (_) => unawaited(_start(force: false)));
    }
  }

  @override
  void onIdle() {
    _active = false;
    _poll?.cancel();
    _poll = null;
    _scheduleRemoval();
    if (!_isProduct) _QueryDevTools.changed();
  }

  @override
  void dispose() {
    _freshTimer?.cancel();
    _removeTimer?.cancel();
    _poll?.cancel();
    _freshTimer = _removeTimer = _poll = null;
    _inFlight = null;
    super.dispose();
    if (!_isProduct) _QueryDevTools.changed();
  }

  Future<void> _start({required bool force}) {
    if (isDisposed) return Future<void>.value();
    final running = _inFlight;
    if (running != null && !force) return running;
    if (!_isProduct) _QueryDevTools.fetchStarted(this);
    late final Future<void> run;
    run =
        restartable(
          _fetchTask,
          () => load(() => query._fetch(key), retry: query.retry),
        ).whenComplete(() {
          if (identical(_inFlight, run)) {
            _inFlight = null;
            if (!_isProduct) _QueryDevTools.fetchEnded(this);
            _removeLater();
          }
        });
    _inFlight = run;
    return run;
  }

  void _cancelFetch() {
    if (_inFlight == null) return;
    _inFlight = null;
    unawaited(restartable(_fetchTask, () {}));
    _removeLater();
  }

  Future<void> _invalidate() {
    if (isDisposed) return Future<void>.value();
    _freshTimer?.cancel();
    _freshTimer = null;
    _stale = true;
    if (!_isProduct) _QueryDevTools.changed();
    return _active ? _start(force: true) : Future<void>.value();
  }

  void _markFresh() {
    if (!_isProduct) _QueryDevTools.dataArrived(this);
    _freshTimer?.cancel();
    _freshTimer = null;
    final after = query.staleAfter;
    if (after == null) {
      _stale = false;
    } else if (after <= Duration.zero) {
      _stale = true;
    } else {
      _stale = false;
      _freshTimer = Timer(after, () {
        _freshTimer = null;
        _stale = true;
      });
    }
  }

  void _scheduleRemoval() {
    final keep = query.keepFor;
    if (keep == null || _active || isDisposed) return;
    _removeTimer?.cancel();
    _removeTimer = Timer(keep, () {
      _removeTimer = null;
      if (_active) return;
      // keepFor is how long an idle cell stays cached, not a limit on how
      // long a request may take: wait for the fetch to end.
      if (_inFlight != null) {
        _removeAfterFetch = true;
        return;
      }
      query._forget(this);
    });
  }

  void _removeLater() {
    if (!_removeAfterFetch) return;
    _removeAfterFetch = false;
    _scheduleRemoval();
  }
}

/// The fetch timings DevTools shows for one cell, kept aside in
/// [_QueryDevTools._stats] so a cell itself holds nothing for DevTools.
final class _QueryStats {
  /// When the data last arrived (fetched or set), in microseconds since
  /// the epoch.
  int? dataAt;

  /// When the running fetch started, or null.
  int? fetchStarted;

  /// How long the last finished fetch took, in microseconds.
  int? lastFetch;

  int fetches = 0;
  int failures = 0;
}

/// DevTools support for queries (debug and profile builds only: every call
/// site is guarded by [_isProduct], so release builds drop all of it).
///
/// The first [CachedQuery] registers two service extensions:
///
/// - `ext.lucia.queries`: every live query with its options and cached
///   keys: status (`fresh`, `stale`, `fetching`, `error`), data age,
///   listener count, last fetch duration, the data and the error.
/// - `ext.lucia.queryAction`: `action` = `refetch`, `invalidate` or
///   `remove` for one key (`query` and `cell` ids) or for a whole query
///   (no `cell`), or `refetchStale` for every query.
///
/// Once the panel has asked for the queries, changes are posted as
/// `lucia:queries` events (at most one per 50 ms). An app that makes no
/// query registers nothing and keeps nothing.
abstract final class _QueryDevTools {
  static bool _registered = false;
  static bool _watching = false;
  static Timer? _post;
  static final Expando<_QueryStats> _stats = Expando('lucia.queryStats');

  static int _now() => DateTime.now().microsecondsSinceEpoch;

  static _QueryStats _of(Object cell) => _stats[cell] ??= _QueryStats();

  static void register() {
    if (_registered) return;
    _registered = true;
    devToolsRegister('queries', (_) {
      _watching = true;
      return _json();
    });
    devToolsRegister('queryAction', _action);
  }

  /// Tells the panel (once it watches) that something changed.
  static void changed() {
    if (!_watching || _post != null) return;
    _post = Timer(const Duration(milliseconds: 50), () {
      _post = null;
      developer.postEvent('lucia:queries', const <String, Object?>{});
    });
  }

  static void dataArrived(Object cell) => _of(cell).dataAt = _now();

  static void fetchStarted(Object cell) {
    final stats = _of(cell);
    stats
      ..fetchStarted = _now()
      ..fetches += 1;
  }

  static void fetchEnded(QueryCell<Object?, Object?> cell) {
    final stats = _of(cell);
    final started = stats.fetchStarted;
    if (started != null) stats.lastFetch = _now() - started;
    stats.fetchStarted = null;
    if (cell.peek is AsyncError<Object?>) stats.failures += 1;
    changed();
  }

  static String _redact(String text) => Lucia.redact?.call(text) ?? text;

  static String _name(CachedQuery<Object?, Object?> query) =>
      query.label ?? '${query.runtimeType}';

  static Map<String, Object?> _json() {
    final now = _now();
    final queries = CachedQuery._live.toList()
      ..sort((a, b) {
        final byName = _name(a).compareTo(_name(b));
        if (byName != 0) return byName;
        return identityHashCode(a).compareTo(identityHashCode(b));
      });
    return {
      'queries': [for (final query in queries) _queryJson(query, now)],
    };
  }

  static Map<String, Object?> _queryJson(
    CachedQuery<Object?, Object?> query,
    int now,
  ) {
    final cells = query._cells.values.where((c) => !c.isDisposed).toList()
      ..sort((a, b) => '${a.key}'.compareTo('${b.key}'));
    return {
      'id': identityHashCode(query),
      'type': '${query.runtimeType}',
      'label': ?query.label,
      // null: never stale (only invalidate and refetch fetch again).
      'staleAfterMs': query.staleAfter?.inMilliseconds,
      // null: kept until removed.
      'keepForMs': query.keepFor?.inMilliseconds,
      'refetchEveryMs': ?query.refetchEvery?.inMilliseconds,
      'cells': [for (final cell in cells) _cellJson(cell, now)],
    };
  }

  static Map<String, Object?> _cellJson(
    QueryCell<Object?, Object?> cell,
    int now,
  ) {
    final state = cell.peek;
    final stats = _stats[cell];
    final dataAt = stats?.dataAt;
    final started = stats?.fetchStarted;
    final lastFetch = stats?.lastFetch;
    final status = cell.isFetching
        ? 'fetching'
        : state is AsyncError<Object?>
        ? 'error'
        : cell.isStale
        ? 'stale'
        : 'fresh';
    String? data;
    if (state.hasData) {
      final json = devToolsJsonValue(cell, state.data);
      data = json is String ? json : _encode(json);
    }
    return {
      // The id the store list and the change log use for this cell.
      'id': identityHashCode(cell),
      'key': '${cell.key}',
      'status': status,
      'hasData': state.hasData,
      'data': ?data,
      if (state is AsyncError<Object?>) 'error': _redact('${state.error}'),
      'ageMs': ?(dataAt == null ? null : (now - dataAt) ~/ 1000),
      'listeners': debugListenerCount(cell),
      'lastFetchMs': ?(lastFetch == null ? null : lastFetch / 1000),
      'fetchingMs': ?(cell.isFetching && started != null
          ? (now - started) ~/ 1000
          : null),
      'fetches': stats?.fetches ?? 0,
      'failures': stats?.failures ?? 0,
    };
  }

  static String _encode(Object? json) {
    try {
      return jsonEncode(json);
    } catch (_) {
      return '$json';
    }
  }

  static void _quiet(Future<void> future) =>
      unawaited(future.then((_) {}, onError: (Object _) {}));

  static Map<String, Object?> _action(Map<String, String> params) {
    final action = params['action'];
    if (action == 'refetchStale') {
      _quiet(CachedQuery.refetchStale());
      return _json();
    }
    final queryId = int.tryParse(params['query'] ?? '');
    final query =
        CachedQuery._live
            .where((q) => identityHashCode(q) == queryId)
            .firstOrNull ??
        (throw ArgumentError(
          'No live CachedQuery with id ${params['query']}: it was disposed. '
          'Refresh the panel.',
        ));
    final cellId = params['cell'];
    QueryCell<Object?, Object?>? cell;
    if (cellId != null) {
      final id = int.tryParse(cellId);
      cell =
          query._cells.values
              .where((c) => identityHashCode(c) == id && !c.isDisposed)
              .firstOrNull ??
          (throw ArgumentError(
            'That key of ${_name(query)} is no longer cached. '
            'Refresh the panel.',
          ));
    }
    switch (action) {
      case 'refetch':
        if (cell != null) {
          _quiet(cell.refetch());
        } else {
          for (final c in query._cells.values.toList()) {
            _quiet(c.refetch());
          }
        }
      case 'invalidate':
        _quiet(cell != null ? cell._invalidate() : query.invalidate());
      case 'remove':
        if (cell != null) {
          query.remove(cell.key);
        } else {
          query.clear();
        }
      default:
        throw ArgumentError(
          'Unknown query action "$action": use refetch, invalidate, remove '
          'or refetchStale.',
        );
    }
    return _json();
  }
}
