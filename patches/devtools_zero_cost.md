# DevTools at zero cost per store (FR-33)

Patch: `devtools_zero_cost.patch` (unified diff, 25 files, `a/` `b/` paths).
Apply from the repo root: `patch -p1 < patches/devtools_zero_cost.patch`.
Rebased onto the live tree after `web_traces_retry_when.patch` (Safari /
Firefox traces, `RetryPolicy.when`). The new private names are registered
in `naming.dart` `_luciaNames`.
`patch -p1 --dry-run` on the live tree is clean. Applied to a fresh copy of
the live tree, the result matches the work copy byte for byte. No
dependencies added: Dart and Flutter SDK only. No `pubspec.lock` changes.

## What changed

### 1. No store registry (the ~40 B per store is gone)

Before: every store, in debug and profile, added a `WeakReference` to a
global list (`_trackStore`), so `ext.lucia.stores` could list stores.

Now stores hold nothing for DevTools. The panel finds them on the heap
through the VM service:

1. `getIsolate` lists the libraries; `getObject` on
   `package:lucia/src/core.dart` gives the class `_StoreCore`. This is
   looked up once per isolate, and again after a hot restart.
2. `getInstancesAsList(_StoreCore, includeSubclasses: true)` lists every
   live store, including stores made before DevTools connected.
3. `invoke(_StoreCore, 'devToolsStores', [list])` runs Lucia's own reader
   in the app and returns the stores JSON (`id`, `type`, `state`, `label`).
   A reply the VM cuts at 128 characters is fetched whole with `getObject`.

| File | Member | What |
|---|---|---|
| `packages/lucia/lib/src/core/devtools.dart` | `_trackStore`, `_liveStores` removed. New: `_devToolsHook`, `_devToolsOnCreate`, `_storesJson(instances)`, `_devToolsStoresJson`, `_labels` (Expando), `ext.lucia.track` | The store constructor reads one global bool. The first store registers the extensions, then the flag goes off. `ext.lucia.stores` is replaced by `ext.lucia.track` (see 4). The stores JSON is sorted by type, then label, then id, because heap order is unstable. |
| `packages/lucia/lib/src/core/store.dart` | `_StoreCore` constructor | `if (!_isProduct && _devToolsHook) _devToolsOnCreate(this)` replaces `_trackStore(this)`. |
| `store.dart` | `static String devToolsStores(List<Object?>)` on `_StoreCore` | What the panel invokes. It is on a private class, so app code cannot reach it. `@pragma('vm:entry-point', !_isProduct)`: kept in debug and profile AOT, tree-shaken from release. |
| `devtools_extension/lib/src/vm/store_finder.dart` (new) | `StoreFinder`, `HeapNotListable` | The three steps above, with caching, expired-id/hot-restart retry, and error mapping. |
| `devtools_extension/lib/src/vm/vm_client.dart` | `waitForMainIsolate`, `callOnMainIsolate` | Isolate RPCs on the main isolate. `callServiceExtension` now delegates to them. |
| `devtools_extension/lib/src/service_connection.dart` | `stores()` | Uses `StoreFinder`. If the VM service answers `getInstancesAsList` with method-not-found (DWDS), it switches to `ext.lucia.track` for that connection. |
| `devtools_extension/lib/src/model.dart`, `connection.dart`, `panel.dart` | `StoreList { stores, complete }` | `LuciaConnection.stores()` returns it. The panel notes "made since DevTools connected" when `complete` is false. The section note now ellipsizes instead of overflowing. |

### 2. Cell changed from app code: `set` / `update`, not `<unknown>`

| File | Member | What |
|---|---|---|
| `store.dart` | `_set`, `_setSlow`, `_report`, `_crumb`, `_reportError`, `_methodName` | New optional `fallback` (default `'<unknown>'`). Name order is unchanged: action > given name > store method on the stack > task name > fallback. The fast path is untouched. `_checkAction`'s message still uses no fallback. |
| `packages/lucia/lib/src/core/extras.dart` | `Cell.set`, `Cell.update` | `set` / `value=` fall back to `set`, `update` falls back to `update`. An error thrown in `update` is reported under `update`. `Store._updateCell` (new) holds the update body. |

`Lucia.captureMethodNames = false` still gives `<off>`. A plain `Store`
changed from outside its methods still gives `<unknown>`. A store method
that sets a cell is still reported under that method's name.

### 3. Optional `label`, shown in DevTools

- `_StoreCore.label` getter and setter, kept in an `Expando`. A store
  without a label holds nothing for it.
- Constructor `label:` on `Store`, `Cell`, `AsyncStore` / `.data`,
  `AsyncCell` / `.data` and `Mutation`.
- `ListCell`, `SetCell` and `MapCell` already take an optional positional
  `initial`, and Dart does not allow named and optional positional
  parameters together. They use the setter instead: `ListCell<int>()..label = 'ids'`.
- A store class can also override the getter.
- The label is in the stores JSON as `label`. The panel already showed
  `StoreInfo.label` in place of the type, and for log entries via `storeId`.
- Possible break: an app store that declares its own `label` member with a
  type other than `String?` (for example `int label`) no longer compiles.
  `String label` / `final String label` still compile, as a valid override.

### 4. Web apps (honest limitation)

DWDS (the VM service of Flutter web debug apps) does not implement
`getInstances` / `getInstancesAsList` (checked in dwds 27.2.1 source). Heap
discovery is impossible there. The panel then calls `ext.lucia.track`:
from that call on, and only then, Lucia keeps weak references to stores
made afterwards, and the panel says so above the list. Stores a web app
made before the panel connected are not listed on web. Before this patch
they were. This is the one trade-off of "zero bytes per store". On the
Dart VM (mobile, desktop, `dart run`) and in profile builds nothing is
tracked, ever.

`naming.dart`: `_luciaNames` / `_storeMembers` updated for the new and
removed names (the web naming test checks them against the sources).

## Verification (on a fresh copy of the live tree with this patch applied)

| Check | Result |
|---|---|
| `flutter analyze`: lucia, flutter_lucia, lucia_test, lucia_router, lucia_net, lucia_paths, devtools_extension; `dart analyze` lucia_lint | No issues |
| `flutter test`: lucia | 424 passed (live tree without this patch: 410; +11 in new `devtools_label_test.dart`, `fr33_devtools_test.dart` rewritten 6 → 9) |
| flutter_lucia / lucia_test / lucia_router / lucia_net / lucia_paths | 98 / 37 / 76 / 75 / 34 passed |
| `dart test` lucia_lint | 23 passed (`dart analyze` reports 713 issues if run before lucia_lint's first `pub get`, because lucia_lint is outside the workspace; once resolved: no issues) |
| lucia `flutter test --platform chrome` | 407 passed (live without patch: 396) |
| devtools_extension `flutter test` | 67 passed (incl. new `live_app_test.dart`, 4 tests against a real running app) |
| devtools_extension `flutter build web --release --no-tree-shake-icons` | Built `build/web` (in the copy; not copied into `packages/lucia/extension/devtools/build`: that is for the owner) |

New and changed tests:

- `packages/lucia/test/fr33_devtools_test.dart` (real VM service; every
  store made before connecting). The panel's heap path lists `Cell<int>`
  (label `count`), `CounterStore`, `ListCell<int>` (label `ids`) and
  `NameStore` (label `name`) with their states. It covers stores made
  later and disposed. After 1000 more stores, the `_WeakReference` count
  grows by fewer than 10 (it was +1000 before). It checks the Cell `set` /
  `set` / `update` log names, and that `ext.lucia.track` lists only stores
  made after the call.
- `packages/lucia/test/devtools_label_test.dart`: label via constructor,
  setter and override; per-store labels; Cell name fallback for set,
  `value=` and update; caller method name wins; action name wins; update
  error named `update`; `<off>` when names are off; plain store still
  `<unknown>`.
- `devtools_extension/test/live_app_test.dart`: the panel's real
  `ServiceConnection` and `StoreFinder` over the real `dart:io` WebSocket,
  against `packages/lucia/test/fixtures/devtools_app.dart`. It covers
  pre-connect stores, later and disposed stores, 1001 cells (truncated
  reply read in full), and timeline names plus `storeId`s matching the
  store ids.
- `service_connection_test.dart`, `app_test.dart`, `panel_test.dart` and
  `support/fake_vm.dart`: the fake VM serves the heap RPCs the way the
  real VM does. New tests: class lookup cached per isolate, truncated
  reply, Lucia not loaded, web fallback (`complete: false`), invoke error,
  hot restart lookup.
- Both live tests now buffer the app's output. A line printed before
  anyone waits for it (READY right after the VM service line) was lost
  sometimes. That was a pre-existing race that showed up under load.

### End-to-end on a real Flutter desktop app (macOS)

A scratch app (`flutter create --platforms=macos`, flutter_lucia from the
copy) makes `CounterStore`, `CartStore(label: 'cart')`,
`Cell(41, label: 'count')` and `Cell(7)` in `main()`, before `runApp`. A
driver using the extension's `ServiceConnection` then connected to the URI
`flutter run` printed (through DDS):

- `flutter run -d macos --debug`: `complete: true`, stores
  `CartStore/cart ["milk"]`, `Cell<int> 7`, `Cell<int>/count 41`,
  `CounterStore 0`.
- Both runs repeated on the rebased code: same stores.
- `flutter run -d macos --profile` (AOT): same result, so
  `getInstancesAsList` plus `invoke` of the entry-point method works in
  profile builds too. Checked again after making the entry point
  conditional.

### Memory per store, before / after

Method: `~/Desktop/Lucia/benchmarks/comparison` scale bench, unchanged
(`flutter test --enable-vmservice test/scale_bench_test.dart --plain-name
'<lib>: scale memory'`). It forces a full GC, reads `heapUsage` before and
after 100,000 holders (one listener each) and subtracts the harness list
slots. Two copies of the comparison project differ only in their path deps:
the pristine tree versus the patched copy. 3 processes each.

| | run 1 | run 2 | run 3 | median |
|---|---|---|---|---|
| Lucia before | 120.72 | 120.66 | 121.03 | **120.7 B** |
| Lucia after | 80.25 | 80.90 | 80.37 | **80.4 B** |
| Provider (same runs, reference) | 96.44 | 96.38 | 96.43 | 96.4 B |

Again on the current live tree (after `web_traces_retry_when`) against the rebased patch, 3 processes: before 133.07 / 121.10 / 121.33 (median **121.3 B**; run 1 is an outlier), after 81.03 / 80.31 / 80.34 (median **80.3 B**). That is 41.0 B saved per store.

The first 3 runs measured the patch before one late change: the entry-point pragma was made conditional. A 4th run on the final code gave 80.29 B.

- Saved: **40.3 B per store**.
- Classes that grew by more than 1 B per holder, before: `Cell` 80 B,
  `_WeakReference` 31.7 B, `_OneByteString` 7.7 B, `_Record` 4.7 B. After:
  `Cell` 80 B, `_OneByteString` 7.8 B, `_Record` 4.7 B; `_WeakReference`
  is gone.
- The other ~8.6 B was the registry list's slot, which the class table
  does not show as a single class.
- In this bench Lucia now uses less memory per store than Provider (80.4
  vs 96.4 B).

## Notes

- `fr31_protected_test.dart` (runs `dart analyze` with the lint plugin)
  failed once in a parallel full-suite run and passed alone and in every
  later full run. It also passes on the unpatched tree. It is
  load-sensitive and unrelated to this patch.
- Not covered by this patch: `Derived` keeps a debug-only weak reference
  per instance for hot reload (`_debugLive`). That is per derived value,
  not per store.
