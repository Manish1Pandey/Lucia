<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_lint-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/masks/lucia_lint-light.png" alt="Lucia" width="160">
  </picture>
</p>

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
