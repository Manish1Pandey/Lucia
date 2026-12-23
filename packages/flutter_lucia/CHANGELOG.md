<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/flutter_lucia-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/flutter_lucia-light.png" alt="Lucia" width="160">
  </picture>
</p>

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
