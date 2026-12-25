<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_lint-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_lint-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.11.2

- Formatting only: `lib/` now matches `dart format` (pub.dev static analysis).

## 0.11.1

- "Wrap in Watch" and "Change to WatchText" fixes in a `part of` file now see the library's imports: with `import 'package:flutter_lucia/flutter_lucia.dart' as fl;` in the library they write `fl.Watch` / `fl.WatchText` instead of adding a second, unprefixed flutter_lucia import (or offering no fix).
- "Wrap in Watch" and "Change to WatchText" fixes pick the import from the package's own pubspec: `flutter_lucia` when it is a direct dependency, else `lucia_prime` (an app that depends only on lucia_prime no longer gets an undeclared `flutter_lucia` import and a `depend_on_referenced_packages` warning). When neither is a direct dependency the fix is not offered.
- "Wrap in Watch" and "Change to WatchText" fixes keep the file compiling: they use the import prefix (`fl.Watch`) when flutter_lucia is imported `as fl`, add the `flutter_lucia` import when it is missing, and are not offered when the package cannot import flutter_lucia.
- `lucia_read_outside_watch` now reports a read inside a `Builder` / `itemBuilder` closure nested in a `Watch` (`Watch((c) => Builder(builder: (c) => Text('${x.value}')))`): that closure runs after the Watch builder returns, so the read was never tracked. A read in a closure handed to a method inside a `Watch` (`items.mapIndexed(...)`, an app's own extension) is still left alone: that closure runs inside the Watch builder.
- "Wrap in Watch" fix no longer wraps a widget outside the `itemBuilder` / `Builder` closure that holds the read (that read stayed untracked); it wraps the widget inside the closure.
- "Convert to WatchWidget" assist drops an import prefix (`extends w.StatelessWidget` now becomes `extends WatchWidget`, not the undefined `w.WatchWidget`).
- `lucia_change_outside_action`: a doc comment that names a torn-off method (`/// Runs [_save].`) no longer cancels its exemption.
- "Wrap in Watch" fix and "Wrap with Watch" assist are offered again for a widget in a switch-expression arm, on the right of `??`, or assigned to a variable; a place of unknown type is offered as before.
- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.
- README: the `lucia_read_outside_watch` row lists the `WatchWidget` / `WatchStatefulWidget` build exemption and its builder exception.
- README: the `lucia_read_outside_watch` row says which closures inside a `Watch` are reported (those kept by a constructor: `Builder`, `ListView.builder`) and which are left alone (closures handed to methods such as `mapIndexed`).
- Example README: the sample imports `package:flutter/widgets.dart`, so it compiles, and shows the count with `WatchText`, so it raises only the two promised diagnostics (no `lucia_read_outside_watch`).
- README: the Quick start points to the Rules table for the full list of rules; example/README.md shows only two of them.
- `lucia_read_outside_watch` no longer reports reads in the `build` of a
  `WatchWidget`, or of the `State` of a `WatchStatefulWidget`, where every
  read is tracked. A read there is still reported when it sits in a builder
  handed to anything but a `dart:core` collection helper (a
  `SliverChildBuilderDelegate`, a route), which runs outside the tracked
  build.
- `lucia_change_outside_action` no longer reports changes in a private
  method whose every use in the file is a tear-off into `action`, `effect`
  or `once` (`action('save', _save)`). A public method, or one that is also
  called directly, handed to `listen` or stored in a variable, is still
  reported.
- `lucia_prefer_watch_text` no longer offers to move a `Text` argument that
  calls a store's own getter or method (`looks.style`) or passes a store
  out of the tracked builder.
- `lucia_storage_after_run_app` also reports `Lucia.storage = ...` set in a
  nested block after `runApp`.
- The README, example and guide show the plugin in its map form
  (`version: ^0.11.0`), so the commented `diagnostics:` block that turns on
  `lucia_change_outside_action` is valid YAML when uncommented; the example
  no longer pins the old `^0.8.0`.
- "Wrap in Watch" quick fix: wraps the nearest widget whose place takes any
  `Widget` (not an `AppBar` in `Scaffold.appBar`).
- "Wrap in action" quick fix: an `async` body gets an `async` closure, and
  a `$` in the method name is escaped in the action name.
- "Replace with set" quick fix is no longer offered for a cascade
  (`state..add(x)`), where it produced broken code.
- "Wrap with Watch" assist is no longer offered inside a `const` creation.
- "Wrap with Watch" assist is no longer offered in a slot that needs a
  subtype of `Widget` (`AppBar` in `Scaffold.appBar`).
- "Wrap with Watch" and "Convert to WatchWidget" assists are offered when
  `Watch` comes through a re-export such as `package:lucia_prime`.

## 0.11.0

- New hint `lucia_prefer_lean_int_cell`: a `final` local or private
  `Cell(0)` with no label or `equals`, whose every use is a member
  `LeanIntCell` also has (`value`, `state`, `peek`, `select`, `set`,
  `update`, `notify`, `addListener`, `removeListener`, `dispose`,
  `isDisposed`), can be a `LeanIntCell`, which is smaller and changes
  faster. The message says what a `LeanIntCell` leaves out. Quick fix:
  change to `LeanIntCell`.

## 0.10.0

- New hint `lucia_prefer_watch_text`: a `Watch` whose builder only returns
  a `Text` can be a `WatchText`, which updates the shown string in place
  instead of rebuilding the widget. Quick fix: change to `WatchText`.

## 0.9.0

Beginner-mistake rules, with plain-word messages (none fire in test files):

- `lucia_read_outside_watch` (quick fix: wrap the widget in `Watch`);
- `lucia_change_during_build`;
- `lucia_created_in_build`;
- `lucia_context_beside_scope`;
- `lucia_storage_after_run_app`.

`lucia_protected_member` now also checks Lucia's `@protected` extension
members on a class type (such as `StoreFields.cell`): allowed inside
subclasses of that type, reported elsewhere.

## 0.8.0

First release.

- Analyzer plugin with IDE diagnostics and quick fixes for Lucia:
  - `lucia_state_mutated` (quick fix: replace with `set(...)`);
  - `lucia_store_ref_not_top_level`;
  - `lucia_scope_read_outside_factory`;
  - `lucia_store_not_disposed`;
  - `lucia_protected_member` (Lucia's own `@protected`, checked like the
    analyzer's `invalid_use_of_protected_member`, so core Lucia needs no
    `meta`);
  - `lucia_derived_returns_view` (quick fix: return a copy);
  - `lucia_collection_self_alias` (pass `items.toList()`);
  - `lucia_async_cell_unawaited_in_test` (info);
  - `lucia_scope_create_instance` (use `Scope.value`);
  - `lucia_debounce_without_dispose` (info);
  - `lucia_change_outside_action` (off by default; quick fix: wrap in
    `action(...)`).
- Uses only the Dart team's plugin API (`analysis_server_plugin`,
  `analyzer`, `analyzer_plugin`).
