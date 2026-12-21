# Lucia bug-fix patch v0.8.1

Patch: `bugfix_v081.patch` (same folder). Made with
`diff -ruN lucia_bugfix_base/packages lucia_bugfix/packages` against a copy of
`~/Desktop/Lucia` taken 2026-12-19 after the speed agent finished and after the
Scope.override / storeRefFamilyCreate changes (scope.dart, store_ref.dart 02:36). A
dry run against `~/Desktop/Lucia` applied cleanly when it was written. Apply from the repo root with `patch -p1 < patches/bugfix_v081.patch`.

Every former `BUG:` test in `packages/lucia/test/v08_adversarial_test.dart` and
`packages/flutter_lucia/test/v08_adversarial_widget_test.dart` is un-skipped and passes.

If the core moved meanwhile, re-apply by hand as below.

## packages/lucia/lib/src/core/collections.dart

New at the top of the file:
- `abstract interface class _LiveView { int get _ownerVersion; }` and three view classes
  `_ListView<E> extends UnmodifiableListView<E>`, `_SetView<E> extends UnmodifiableSetView<E>`,
  `_MapView<K, V> extends UnmodifiableMapView<K, V>`, each holding its owner cell and
  returning `_owner._version` (used by Derived, bug 3).
- `ListCell._view`, `SetCell._view`, `MapCell._view` now build `_ListView<E>(this)`,
  `_SetView<E>(this)`, `_MapView<K, V>(this)` instead of the plain unmodifiable views.

`_InPlace` mixin:
- New abstract `bool _sameContents(T other)`; implemented in ListCell (length + element-wise
  `==`), SetCell (length + contains), MapCell (length + per-key `==` and containsKey).
- `set(value)`: returns early also when `identical(value, this)` or `_sameContents(value)`
  (bug 7: set(itself) / set(equal contents) notify nothing). `update` goes through `set`,
  so it gets this too.

ListCell:
- New helpers `_items(iterable)` (a copy of `_value` when the argument is the cell itself
  or its `_view`, else the list / `toList()`), and `_equalAt(start, items)`.
- `addAll`, `insertAll`, `replaceRange`, `setAll` use `_items` (bug 1: aliasing).
- `setAll`: range checks first (`checkValueInInterval(index, 0, length)` and
  `checkValidRange(index, index + items.length, length)`) before `_open()` (bug 10:
  RangeError, not StateError, under ActionRule.required); no-op when `_equalAt` (bug 7).
- `setRange`: copies the source when aliased, takes `skip(skipCount).take(end - start)`
  (lazy, so infinite iterables still work), lets `_value.setRange` throw the native
  "too few elements" error, no-op when equal (bugs 1, 7).
- `fillRange`: no-op when every element of the range already equals `fill` (bug 7).
- `replaceRange`: no-op when same length and equal (bug 7).
- `removeAt`: when the index is out of range calls `_value.removeAt(index)` first so the
  platform list throws its own error (bug 14: RangeError on web, IndexError on VM).
- `removeWhere` / `retainWhere` -> `_removeWhere(test, removeMatches)`: one pass building
  the kept elements, compare length, then `setRange` + `length =` (bug 8).
- `sort` / `shuffle` -> work on a copy, then `_reorder(copy)`: no-op if equal, else
  `_open()`, `setRange(0, n, copy)`, one notification (bug 2: a throwing comparator
  leaves the list unchanged and silent; bug 7: sorting a sorted list is silent).

SetCell:
- `removeWhere` / `retainWhere` -> `_removeWhere`: one pass collecting elements to drop,
  then `removeAll` (bug 8).

MapCell:
- `addEntries` (and `addAll`, which calls it): collects the last value per key in a map,
  drops keys whose final value equals the current one, then `_value.addAll` (bug 9).
- `removeWhere`: one pass collecting keys, then removes them (bug 8).

## packages/lucia/lib/src/core/derived.dart

- New field `int _cacheVersion`.
- `_store`: when `value == _cache`, still treats it as a change if `value is _LiveView`
  and `value._ownerVersion != _cacheVersion`; sets `_cacheVersion` when caching a live
  view (bug 3: `Derived(() => cell.state)` now notifies). Only runs on recompute; the
  `state` fast path is untouched.

## packages/lucia/lib/src/core/observer.dart

- `Lucia.action` now calls new top-level `_runAction(name, body, data, null)`.
- `_runAction`: runs the body in the action zone (as before); a sync throw is reported
  and rethrown; a returned `Future` is wrapped with `catchError` (keeps the future's
  type) that reports and rethrows with the original stack trace (bug 4, FR-71).
- `_reportActionError(store, name, error, st)`: skips errors already reported; sends
  to `observer.onError(store, name, ...)` when a store is known and to
  `_serviceError` (log + crash reporter).
- Dedup: `Expando<bool> _reportedErrors` + `_lastReportedValue` fallback for values
  that cannot be Expando keys (strings, numbers, bools, records); `_markReported`,
  `_wasReported`.

## packages/lucia/lib/src/core/store.dart

- `Store.action` (in `_StoreCore`) calls `_runAction(name, body, data, this)` so the
  observer gets the store.
- `_reportError` calls `_markReported(error)` so errors already reported by
  `update` / `load` / tasks are not reported again by the enclosing action.
- `effect(...)` under a strict action rule wraps with
  `runZoned(body, zoneValues: {_actionKey: const _Action('effect', null)})` instead of
  `Lucia.action('effect', body)`, so effect error reporting does not depend on the
  action rule.

## packages/lucia/lib/src/core/services.dart

- `_serviceError` takes `Readable<Object?>? store`; a null store is tagged `action`
  (crash reason `action.<name> failed`).

## packages/lucia/lib/src/core/async.dart (AsyncCell)

- `load(...)`: first `_extras?.tasks[loadDebounced]?.stop()` (drops a waiting debounced
  call; its future completes), then `_load` (bug 12).
- New `_load(fetch, retry)`: records `_lastFetch` / `_lastRetry` and calls
  `super.load`. `loadDebounced` now calls `_load` (so it does not cancel itself).
- `set(value)`: `super.set(value); _loadToken++;`: a pending load's result is dropped
  (bug 5). The bump comes after `super.set`, so a set rejected by
  ActionRule.required (throws) leaves the load alone.

## packages/lucia/lib/src/core/store_ref.dart

- New `_isDisposed(Object)` (`instance is _Base && instance._disposed`).
- `StoreRef.instance`, `StoreFamilyRef._instanceFor`: a disposed cached instance counts
  as missing and a new one is created (bug 6).
- `hasInstance` and `StoreFamilyRef.keys` ignore disposed members too.

## packages/flutter_lucia/lib/src/scope.dart

- `_ScopeMarker.liveState` getter (`_state ?? _link?._state`); `state` uses it.
- `StoreRefOf.of(context)` uses `liveState?._findRef(this)`: a `Scope.linked` whose
  Scope is gone counts as no scope, so the app-wide instance is returned (bug 11).
- `LuciaContext.evict` uses `liveState?` (no-op on a dead link).

## Tests

- `v08_adversarial_test.dart`: all `skip: 'BUG: ...'` removed; `_selfBugs`/`_aliasBug`
  removed. Two tests were corrected because their expectations were wrong, not the code:
  - Self-referential cases: a plain growable `List` itself throws on `addAll(self)` /
    `insertAll(1, self)` on this SDK, so the reference result is now the same call on a
    plain list given a copy of itself; cases added for `setRange`/`setAll`/`replaceRange`
    with `self.state`.
  - "non-deterministic removeWhere": the predicate (true on the first call only) removes
    the first element in a single pass, so the test now expects `[2, 3, 4]` and one
    notification, and adds a never-true case expecting no notification.
  - New: FR-71 dedup (update inside an action, nested actions report once) and
    `Lucia.action` outside a store reaching the crash reporter (sync and async, string error).
- `v08_adversarial_widget_test.dart`: the two `skip: _bug(...)` removed, `_bug` removed.
