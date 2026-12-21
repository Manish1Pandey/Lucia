## 0.8.0

First public release. Versions 0.1 to 0.7 were internal; their features are
listed below.

New in 0.8:

- Tests need no storage setup: `useMemoryStorage()` is no longer needed
  (it still works), and a saved value reads back at once, with no
  `await Future<void>.delayed(Duration.zero)` (see `lucia`).
- `package:flutter_lucia/testing.dart`: Lucia's test helpers (what
  `lucia_test` had: `storeTest`, `useMemoryStorage`, `pumpWithStores`,
  `timeTest`, matchers, tester steps) plus all of `flutter_test`, so apps
  need no test package. `flutter_test` (Flutter SDK) is now a dependency;
  `flutter_lucia.dart` does not import it, so release builds are unchanged.

- `StoreRef.family` and `autoDispose` work with `Scope` and `of(context)`:
  a `Scope` that registers a one-parameter factory provides the member for
  a key.
- `ListCell`, `SetCell`, `MapCell` and `AsyncCell` (from `lucia`) rebuild
  `Watch` widgets that read them.

Included from earlier versions:

- `Scope`: creates stores lazily and disposes them; `Scope.value` for
  existing instances; `Scope.read()` for store-to-store dependencies;
  families with tear-off factories; `Scope.watch` to create and watch in one
  place.
- `Watch`: rebuilds only when the state it read changes; `select` for
  slices; paused under `TickerMode(enabled: false)`.
- `React`: side effects on change without rebuilding.
- `store.listenable` as a `ValueListenable`.
- `StoreRef.of(context)`: the nearest `Scope`'s store, or one app-wide
  instance.
- `LuciaRouteObserver` for screen-view analytics.
- Re-exports the whole `lucia` core.
