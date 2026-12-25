<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/flutter_lucia-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/flutter_lucia-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.8.3

- Formatting only: `lib/` now matches `dart format` (pub.dev static analysis).

## 0.8.2

- `disposeStoresAfterEachTest` / `StoreTracker`: no longer disposes the
  stores that a store made before the test creates lazily during it with
  `own(...)` (`late final results = own(AsyncCell...)`,
  `late final input = textCell()`), nor those children's inner cells;
  later tests no longer see a disposed child of a long-lived store.
- `LuciaRouteObserver`: a page swapped in below the top one
  (`replaceRouteBelow`) is no longer reported as a screen view, and
  closing a dialog over the top page afterwards no longer reports that
  page again; the swapped-in page is reported when a pop shows it.
- `disposeStoresAfterEachTest` / `StoreTracker`: no longer disposes the
  app-wide `LuciaScreen.size`, `LuciaScreen.pixelRatio` and `Lucia.locale`
  cells when a test first touches them, so later tests still see them update.
- `disposeStoresAfterEachTest` / `StoreTracker`: no longer disposes the
  `error`, `isValid` and `isDirty` cells that a `TextCell` or `FormCells` made
  before the test creates on first use, so later tests still see them work.
- `LuciaRouteObserver`: closing a dialog, bottom sheet or popup menu no
  longer reports the page under it as a new screen view.
- `LuciaRouteObserver`: closing a dialog after returning from a page opened
  from it reports the page underneath again, so the current screen is right.
- DevTools panel: an older refresh that fails after a newer one has already
  shown current data no longer shows the error bar over that data.
- `React`: when its `watch` function changes (for example a new id on a
  parent rebuild), later changes are compared with what the new `watch`
  returns, so a real change is no longer missed and `when` gets the right
  previous value.
- DevTools panel: changes arriving faster than one round trip to the app no
  longer starve the panel (the list refreshes and the spinner stops), and a
  failed query or sync action still shows its error when a refresh overlaps.
- Web `FileStorage.clear()` on the default storage now keeps the items of
  any other `WebStorage` whose prefix starts with `lucia:` (such as
  `WebStorage(prefix: 'lucia:admin:')`), as `WebStorage().clear()` does.
- `FormCells.validate()` / `submit()` return false again, instead of
  throwing 'Binding has not yet been initialized', when a field fails in a
  plain unit test or store test with no Flutter binding.
- `CellsState.dispose` disposes every owned object even when one throws,
  still runs `super.dispose()`, and rethrows the first error at the end.
- `FormCells.validate()` / `submit()` now focus the first bad `TextField`
  even when it is not given `focusNode: cell.focusNode` (it finds the field
  showing the cell's `controller`).
- DevTools panel: calls still running when the app disconnects no longer
  show their late result or error on the disconnected panel.
- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.
- `storeTest` / `runStoreTest` put `Lucia.observer` and the temporary
  `Lucia.storage` back even when `store.dispose()` throws, and report the
  failed check rather than the dispose error.
- A `Scope(lazy: false)` whose store creation throws now detaches its
  `ScopeLink`, so `Scope.linked` no longer hands out its disposed stores.
- A paused `LuciaLogView` keeps counting new lines ("Resume +N") after the
  buffer is full.
- Web `FileStorage`: `clear()` on the default storage no longer removes the
  items of storages opened with another `fileName`.
- `RestoreStores` now removes its store listeners when it is unmounted.
- A `Scope` rebuilt with a different `link:` attaches the new `ScopeLink`
  and detaches the old one.
- Swapping a `Scope` and a `Scope.override` at the same spot no longer
  makes later overrides (or eager creation) silently stop working.
- `StoreRef.of` no longer throws under a dead `Scope.linked` when a nested
  `Scope` sits in between; it falls back as documented.
- `storeTest` / `runStoreTest` now pass `onCreate`, `onAction` and
  `onDispose` on to the app's own `Lucia.observer`, not only transitions
  and errors.
- `isAsyncData(null)` and `isAsyncError(null)` now check for a null
  value instead of matching any data or error.

## 0.8.1

- The logo in the README shows on pub.dev.
- Code formatted with the current Dart formatter; no behaviour change.

## 0.8.0

First public release. Versions 0.1 to 0.7 were internal; their features are
listed below.

- New opt-in `WatchText(() => '...')`: a `Text` that follows the stores
  its function reads and, on a change, sets the new string on its
  `RenderParagraph` without rebuilding a widget (style inheritance, text
  scaling, bold text, `SelectionArea`, semantics and hot reload as with
  `Text`). Work Mac 3.50.1: Lucia's own work per change 0.13 µs against
  3.3 µs for a rebuilt `Text` (`rebuild_only_bench_test.dart`). Apps that
  do not use it are byte-identical.
- New `StoreTextFields` extension: `late final input = textCell();` in a
  store is `own(TextCell())` (same arguments as `TextCell`). The README's
  first steps now teach four ideas (cell, `Watch`, `Store`, `Scope.watch`)
  and mark the rest optional.
- Docs: the README says that `Scope.watch` follows every read in its
  builder, so a screen built in it needs no `Watch` inside (no code
  change; this was already the behaviour).
- Smaller release code for `Watch` (no behaviour or API change): the
  "built without reading" check is assert-only (its flag included),
  `TrackedCore.run` is no longer generic, the tracker and `Watch`'s core
  are built eagerly instead of through lazy initializers, and web builds
  read `SchedulerBinding.instance` directly instead of caching it. Minimal
  app, work Mac 3.50.1: web gzip +2,792 -> +2,655 B, web JS +7,983 ->
  +7,867, AOT +18,944 -> +18,640, wasm +2,876 -> +2,785.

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
