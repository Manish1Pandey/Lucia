<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_lint-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_lint-light.png" alt="Lucia" width="220">
  </picture>
</p>

<h1 align="center">lucia_lint</h1>

<p align="center">
  <b>Lucia mistakes, caught in your editor.</b><br>
  Warnings and quick fixes, on the Dart analyzer plugin API.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/version-0.11.0-2F6868" alt="version 0.11.0"> <img src="https://img.shields.io/badge/third--party%20dependencies-0-2F6868" alt="0 third-party dependencies"> <img src="https://img.shields.io/badge/tests-45%20passing-2F6868" alt="45 tests passing"> <img src="https://img.shields.io/badge/license-MIT-2F6868" alt="MIT license">
</p>

---

**Contents**

- [About](#about)
- [Install](#install)
- [Quick start](#quick-start)
- [Rules](#rules)
- [Part of Lucia](#part-of-lucia)

## About

- **WARNINGS AS YOU TYPE.** Lucia mistakes show up in the editor, before you run anything.
- **QUICK FIXES.** Several rules fix the code in one click.
- **THE DART TEAM'S PLUGIN API.** Runs inside the normal Dart analyzer.
- **DEV ONLY.** Nothing is added to your app.

lucia_lint shows Lucia mistakes as warnings and quick fixes in your editor,
using the Dart team's analyzer plugin API.

## Install

Add the package as a dev dependency and enable the plugin in
`analysis_options.yaml`:

```sh
dart pub add --dev lucia_lint
```

```yaml
# analysis_options.yaml
plugins:
  lucia_lint:
    version: ^0.11.0
    # Optional, the compile-time form of ActionRule.required:
    # diagnostics:
    #   lucia_change_outside_action: true
```

Restart the analysis server (or your IDE) after changing the file.

## Quick start

This store passes every rule. The rule `lucia_state_mutated` would flag
`state.add(title)`, which changes the list without telling listeners.

```dart
import 'package:lucia/lucia.dart';

class TodoStore extends Store<List<String>> {
  TodoStore() : super(const []);
  void add(String title) => set([...state, title]); // listeners are told
}
```

The full list of rules, with the code each one flags, is in the
[Rules](#rules) table below; [example/README.md](example/README.md) shows
the plugin set up and two of them at work. The guide is
[doc/start.md](https://github.com/Manish1Pandey/Lucia/blob/main/doc/start.md). Runnable code is in
[example/main.dart](example/main.dart).

## Rules

| Rule | Default | Catches |
|---|---|---|
| `lucia_state_mutated` | on | `state.add(x)`, `state[i] = v`, `state.field = v`, `state.n++`: nothing is notified. Quick fix: `set([...state, x])` |
| `lucia_store_ref_not_top_level` | on | `StoreRef(...)` / `StoreRef.family(...)` inside a function or as an instance field |
| `lucia_scope_read_outside_factory` | on | `Scope.read()` in a widget or `State` method, where it throws |
| `lucia_store_not_disposed` | on | a store a `State` creates (field or `initState`) and never disposes |
| `lucia_protected_member` | on | a member marked with Lucia's `@protected` used outside its library and outside classes and mixins that extend, implement or mix in its class (the same rules as the analyzer's `invalid_use_of_protected_member` for `package:meta`; extensions and test files get no exemption) |
| `lucia_derived_returns_view` | on | `Derived(() => items.state)` / `Derived(() => items)` on a `ListCell` / `SetCell` / `MapCell`: the same live object every time, so the `Derived` never looks changed. Quick fix: return a copy (`.toList()`, `.toSet()`, `Map.of(...)`) |
| `lucia_collection_self_alias` | on | `items.addAll(items)`, `items.insertAll(i, items.state)`, `setAll` / `setRange` / `replaceRange` with the same `ListCell` (or its view) as the source. Pass `items.toList()` |
| `lucia_async_cell_unawaited_in_test` | on (info) | in test files, `cell.load(...)` / `reload()` / `loadDebounced(...)` not awaited, pumped or elapsed before an `expect` on that cell (expects on the loading state are left alone) |
| `lucia_scope_create_instance` | on | `Scope(create: [() => ref.instance])`, `() => ref.read()` or `() => existingStore` (also in `Scope.watch`): the Scope disposes a store it does not own. Use `Scope.value(values: [...])` |
| `lucia_debounce_without_dispose` | on (info) | a `State` debouncing a store call by hand (`_t?.cancel(); _t = Timer(d, () => store.x())`). Use `AsyncCell.loadDebounced` or the store's `debounced(...)` |
| `lucia_read_outside_watch` | on | a store value read while building (`count.value`, `store.state`, `store.select(...)`, `context.of<T>().getter`) outside `Watch`, `Scope.watch`, `React`, the `build` of a `WatchWidget` or the `build` of a `WatchStatefulWidget`'s `State`: it is read once and the screen never updates. Quick fix: wrap the widget in `Watch((context) => ...)`. Reads in callbacks and in `initialValue:` are left alone. In a `WatchWidget` / `WatchStatefulWidget` build, a read inside a builder handed to anything but a `dart:core` collection helper (a `SliverChildBuilderDelegate`, a route) is still reported, because that builder runs outside the tracked build. Inside a `Watch`, only a read in a closure handed to a widget or other constructor that keeps it (`Builder(builder:)`, `ListView.builder(itemBuilder:)`, `SliverChildBuilderDelegate`) is reported: `Watch((c) => Builder(builder: (c) => Text('${x.value}')))` is reported. Closures handed to methods (`items.map(...)`, `items.mapIndexed(...)`, the app's own extensions) run inside the Watch builder and are left alone |
| `lucia_change_during_build` | on | `count.value = x`, `count.value++`, `set(...)`, `update(...)` or a `ListCell` change while a widget builds (not inside `onPressed` and other callbacks). Move it into a callback or `initState` |
| `lucia_created_in_build` | on | `Cell(0)`, `0.cell`, `MyStore()` inside `build`: a new, empty one is made on every rebuild. Create it in `Scope(create: [...])` or as a field (`_cell ??= Cell(0)` is fine) |
| `lucia_context_beside_scope` | on | `context.of<X>()` in the same `build` that makes `Scope(create: [X.new])` or `Scope.watch(X.new, ...)`: that `context` is above the Scope. Use `Scope.watch` or a `Builder` |
| `lucia_storage_after_run_app` | on | `Lucia.storage = ...` after `runApp(...)` in the same function: the first screen may read a saved value first, Lucia then opens its default storage, and setting another one throws. Move the line above `runApp`, or delete it to keep the default |
| `lucia_prefer_watch_text` | on (hint) | `Watch((context) => Text('${x.state}'))`: a `Watch` that only shows text. `WatchText(() => '${x.state}')` changes the shown string in place instead of rebuilding the widget, so each change costs less. Quick fix: change it to `WatchText`. Only reported when the change keeps behaviour: no other widget in the builder, only arguments `WatchText` takes, and no store read or builder `context` outside the string |
| `lucia_prefer_lean_int_cell` | on (hint) | `final count = Cell(0);` whose every use is a member `LeanIntCell` also has (`value`, `state`, `peek`, `select`, `set`, `update`, `notify`, listeners, `dispose`). `LeanIntCell(0)` is smaller and changes faster, but it is not a `Store`: no DevTools entry, log or observer reports, undo, time travel or saving. Quick fix: change it to `LeanIntCell`. Only reported for a `final` local or library-private variable with no written type, one `int` and no `label` or `equals`, that is never passed on or returned |
| `lucia_change_outside_action` | off | `set` / `update` / `load` / task calls in a store method outside `action(...)`, `effect` or `once`. Quick fix: wrap an `=>` body in `action('<method>', () => ...)` |

Tests: `dart test` (the Dart team's `analyzer_testing`, with stand-in
`lucia`, `flutter_lucia` and `flutter` packages).

## Part of Lucia

`lucia_lint` is one package of [Lucia](https://github.com/Manish1Pandey/Lucia),
state management for Flutter with its own routing, networking and gRPC,
and no third-party dependencies.

| Package | What |
|---|---|
| [`lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia) | The core, pure Dart. |
| [`flutter_lucia`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/flutter_lucia) | Widgets for Flutter. Includes `lucia`. |
| [`lucia_router`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_router) | Typed routes, deep links, guards. |
| [`lucia_net`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_net) | HTTP client: typed data, retries, cache, cancel. |
| [`lucia_grpc`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_grpc) | gRPC client with its own HTTP/2, and gRPC-Web. |
| [`lucia_paths`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_paths) | Folders to save files in, on each system. |
| [`lucia_test`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_test) | Store test helpers (now in `flutter_lucia`). |
| [`lucia_prime`](https://github.com/Manish1Pandey/Lucia/tree/main/packages/lucia_prime) | All of Lucia in one dependency. |
