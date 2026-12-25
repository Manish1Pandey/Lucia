// Infinite lists: pages loaded one after another into one list
// (TanStack's `useInfiniteQuery`, `infinite_scroll_pagination`). Its own
// library: an app without a `PagedCell` links none of it.
import 'dart:async';

import '../core.dart';

/// One page of a [PagedCell]: its [items] and the cursor of the page after
/// it ([next]), or null when this is the last page.
final class PageResult<C, T> {
  /// A page with [items], followed by the page at [next] (null: no more).
  const PageResult(this.items, {this.next});

  /// The items of this page, in order.
  final List<T> items;

  /// The cursor (page number, offset, token...) of the next page, or null
  /// when there are no more pages.
  final C? next;
}

/// A list loaded page by page, for infinite scrolling (TanStack Query's
/// `useInfiniteQuery`).
///
/// The state is an [Async] of all items loaded so far: loading until the
/// first page arrives, then data. [loadMore] appends the next page;
/// [refresh] starts again from the first page and keeps the old items on
/// screen until it arrives. [hasMore], [loadingMore] and [moreError] are
/// readable in a `Watch`, for the spinner or Retry row at the end of the
/// list. A `Watch` that reads [state] or [items] also rebuilds when they
/// change, so a list's item builder (which runs later, outside the
/// `Watch`) can read them too.
///
/// ```dart
/// final feed = PagedCell<int, String>(
///   (page) async {
///     final items = await api.posts(page: page);
///     return PageResult(items, next: items.isEmpty ? null : page + 1);
///   },
///   first: 1,
/// );
///
/// // In a ListView.builder's itemBuilder:
/// feed.loadMoreNear(index);
/// ```
///
/// A failed first page becomes [AsyncError]; a failed later page leaves
/// the items as they are and sets [moreError] ([retry] tries again). Both
/// go to the observer. Starts loading the first page at once; dispose it,
/// or `own` it in a store.
final class PagedCell<C, T> extends AsyncStore<List<T>> {
  /// Loads pages with [fetch], starting at the cursor [first].
  PagedCell(
    FutureOr<PageResult<C, T>> Function(C cursor) fetch, {
    required C first,
    RetryPolicy? retry,
    super.label,
  }) : _fetch = fetch,
       _first = first,
       _retry = retry {
    _more = _newMore();
    _hasMore = own(Cell<bool>(true, label: '${label ?? 'PagedCell'}.hasMore'));
    _ready = true;
    unawaited(refresh());
  }

  final FutureOr<PageResult<C, T>> Function(C cursor) _fetch;
  final C _first;
  final RetryPolicy? _retry;
  late Mutation<void> _more;
  late final Cell<bool> _hasMore;
  bool _ready = false;
  C? _next;
  int _pages = 0;
  int _generation = 0;
  Future<void>? _refreshing;

  Mutation<void> _newMore() =>
      Mutation<void>(label: '${label ?? 'PagedCell'}.more');

  /// The loaded items. Reading it in a `Watch` also follows [hasMore],
  /// [loadingMore] and [moreError]: item builders run outside the `Watch`,
  /// so the end-of-list row they build is redrawn when those change.
  @override
  Async<List<T>> get state {
    if (_ready) {
      _more.state;
      _hasMore.state;
    }
    return super.state;
  }

  /// Whether another page may follow (false after a page with no `next`).
  bool get hasMore => _hasMore.state;

  /// Whether [loadMore] is fetching a page now.
  bool get loadingMore => _more.isRunning;

  /// The error of the last [loadMore], or null.
  Object? get moreError => _more.state?.error;

  /// How many pages are loaded.
  int get pageCount => _pages;

  /// The items loaded so far (empty before the first page).
  List<T> get items => state.data ?? const [];

  /// Loads the first page again; the items stay on screen until it
  /// arrives, then replace everything. A [loadMore] still running is
  /// discarded.
  Future<void> refresh() {
    if (isDisposed) return Future<void>.value();
    // Outside the caller's store run: a run cancelled later (its screen
    // closed) would otherwise have the page refused and leave the cell
    // loading for good.
    return luciaOutsideRun(_refresh);
  }

  Future<void> _refresh() {
    final generation = ++_generation;
    if (_more.isRunning) {
      // Its run cannot be ended from here, and the next loadMore() would
      // get that run's future: start over with a new one.
      final old = _more;
      _more = _newMore();
      old
        ..reset() // readers of loadingMore see the change, then the new one
        ..dispose();
    } else {
      _more.reset();
    }
    late final Future<void> run;
    run =
        load(() async {
          final page = await _fetch(_first);
          if (generation == _generation) {
            _pages = 1;
            _next = page.next;
            _hasMore.set(page.next != null);
            // load() tells listeners of the data before whenComplete runs:
            // clear the mark now so a loadMore() from such a listener runs.
            if (identical(_refreshing, run)) _refreshing = null;
          }
          return List<T>.unmodifiable(page.items);
        }, retry: _retry).whenComplete(() {
          if (identical(_refreshing, run)) _refreshing = null;
        });
    return _refreshing = run;
  }

  /// Appends the next page. Does nothing while the first page or another
  /// page is loading, after the last page, or before the first page has
  /// loaded.
  Future<void> loadMore() {
    if (isDisposed ||
        _refreshing != null ||
        !_hasMore.peek ||
        _more.isRunning ||
        peek is! AsyncData<List<T>>) {
      return Future<void>.value();
    }
    final cursor = _next as C;
    final generation = _generation;
    return _more.run(() async {
      final page = await _fetch(cursor);
      if (generation != _generation || isDisposed) return; // refreshed
      _pages++;
      _next = page.next;
      final now = peek.data ?? const [];
      batch(() {
        set(AsyncData<List<T>>(List<T>.unmodifiable([...now, ...page.items])));
        _hasMore.set(page.next != null);
      });
    });
  }

  /// Calls [loadMore] when [index] is within [threshold] items of the end:
  /// call it from a list's item builder.
  void loadMoreNear(int index, {int threshold = 5}) {
    if (index >= items.length - threshold && moreError == null) {
      // Item builders run during a build: start after it.
      scheduleMicrotask(() => unawaited(loadMore()));
    }
  }

  /// Tries the failed step again: the next page after a [moreError], or
  /// the first page after an [AsyncError].
  Future<void> retry() {
    if (moreError != null) {
      _more.reset();
      return loadMore();
    }
    return peek is AsyncError<List<T>> ? refresh() : Future<void>.value();
  }

  @override
  void dispose() {
    _more.dispose();
    super.dispose();
  }
}
