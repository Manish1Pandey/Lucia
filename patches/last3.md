# last3.patch

Apply from the repo root: `patch -p1 < patches/last3.patch`. Made against
~/Desktop/Lucia as of 2026-12-19 07:15; a dry run on the live tree applies cleanly
with no fuzz, and the patched tree matches the tested copy file for file. No
dependency or pubspec change; zero third-party dependencies still.

The three study rows Lucia still lost, each fixed by a change to Lucia (API and docs),
then re-measured with the study projects pointed at a patched copy.

## 1. Testability: per-test `dispose()` lines (lucia_test)

New in `package:lucia_test`:

- `disposeStoresAfterEachTest()`: call once at the top of `main` or a `group`. After
  each test:
  - every `StoreRef` / `StoreRef.family` app-wide instance **made during the test** is
    reset (disposed and forgotten), so the next test reads a fresh one, as
    `StoreRef.resetAll` (or `Get.reset`) would;
  - every store made from the test's `setUp` to its end that is still undisposed is
    disposed, newest first;
  - stores and `StoreRef` instances that existed before the test (made in `main` or
    `setUpAll`) are kept, so shared fixtures stay shared;
  - stores a `Scope` or `pumpWithStores` already disposed are left alone (each store is
    disposed once);
  - every disposal runs even when one throws; the first error fails the test.
  Stores are found with `Lucia.addObserver` (`onCreate` / `onDispose`), only while a test
  runs.
- `StoreTracker.start()` / `stop()`: the same cleanup around any block (custom runners,
  one test).
- Core (not exported from `lucia.dart`, for lucia_test): `storeRefInstances()` and
  `resetStoreRefsExcept(keep)` in `store_ref.dart`.

Docs: guide §9 (runnable snippet), lucia_test README.
Tests: `packages/lucia_test/test/dispose_stores_test.dart` (10), and the core helpers
in `packages/lucia/test/v10_persisted_cell_own_test.dart`.

## 2. Learnability: app types (lucia core + flutter_lucia)

- `PersistedCell<T>(key, initial, {toJson, fromJson, label})` (core, exported): a `Cell`
  saved under a key, with `Persist`'s timing and error handling, so one saved value can
  sit in a store next to state that is not saved. `bool/int/double/num/String`
  (nullable too) need no converters; other types must pass `fromJson` (ArgumentError
  otherwise, so a `List` never silently fails to restore). An `int` read back for a
  `double` cell (JSON written on the web) becomes a `double`.
- `Store.own(resource)` (protected): disposes a field's cell, mutation or other
  `Disposable` with its store (newest first; at once if the store is already
  disposed). Before this, cells kept in store fields were never disposed, so an
  `AsyncCell` field's debounce timer outlived its screen.
- `TextCell` (flutter_lucia): a text field's text as a store, plus the
  `TextEditingController` and `FocusNode` the field needs, made on first use and
  disposed with the cell. Typing changes the state as the action `edit` (passes
  `ActionRule.required`); `set`/`clear`/`update`, test helpers and time travel reach the
  field; selection-only changes are not state changes.
- Docs: guide §1 (`own`), §7 (`PersistedCell` section), §11 (the complete app now keeps
  the field's text in the store via `TextCell`; its screen is a `StatelessWidget`),
  lucia and flutter_lucia READMEs.
- Tests: `packages/lucia/test/v10_persisted_cell_own_test.dart` (14 incl. the
  StoreRef helpers), `packages/flutter_lucia/test/v10_text_cell_test.dart` (7).

## 3. Observability: setup lines (core + docs)

- `CrashReporter.callback(record, {breadcrumb, user})`: `breadcrumb:` turns
  `liveBreadcrumbs` on and receives each breadcrumb as text, so a vendor adapter that
  keeps its own trail (Crashlytics, for native crashes) is one function, no class.
- `doc/services.md`: Analytics and Crash reporting now lead with `Analytics.callback` /
  `CrashReporter.callback` (subclasses kept for reusable adapters), and the "Firebase,
  Sentry" section shows the adapter shape.
- Tests: `packages/lucia/test/v10_crash_callback_test.dart` (3).

## Results (before -> after, measured in a patched scratch copy)

| Row | Lucia before | Lucia after | Others |
|---|---|---|---|
| Testability: test file code lines | 78 | **75** | GetX 76, Provider 80, MobX 81, Redux 85, BLoC 87, signals 87, Riverpod 97 |
| Testability: setup lines (side effect) | 8 | 9 | BLoC/Provider/MobX/signals 8, GetX 9, Redux 13, Riverpod 20 |
| Testability: seed test lines | 11 | 11 | GetX 12 ... |
| Learnability: app types | 7 | **5 (tie)** | GetX 5, Riverpod 8 + 7 providers, BLoC 19 |
| Learnability: app code lines | 151 | **132** | GetX 152, Riverpod 172, BLoC 219 |
| Learnability: test code lines | 77 | **74** | GetX 95, Riverpod 95, BLoC 101 |
| Learnability: concepts learned | 12 | 13 | GetX 13, Riverpod 13, BLoC 14 |
| Observability: setup lines / classes | 54 / 3 | **25 / 0** | bloc+crashlytics 50 / 2, getx 56 / 3, riverpod+logging 70 / 3, bloc+logger 90, bloc+sentry 102, bloc+talker 108, riverpod+talker 121 |
| Observability: Crashlytics adapter (extra) | 27 / 1 | **11 / 0** | – |

Honest notes:
- Testability is won (75 vs 76), but setup lines go 8 -> 9: the one call is a setup
  line. Lucia was tied best there and is now one behind four libraries.
- App types cannot be won, only tied: the five types left are the ones GetX has too.
  Concepts went up by one (`TextCell`, `own` in; `Scope.read()` out; `Persist` swapped
  for `PersistedCell`).
- Observability main row: almost all of 54 -> 25 comes from rewriting the study's
  three service subclasses with callback forms that **already existed**. The Lucia
  change there is the docs (they led with subclasses). The only code change that
  shrinks lines is `CrashReporter.callback(breadcrumb:)`, which counts in the adapter
  row (27 -> 11). If doc-led rewrites do not count, this row is not won by code.

## Acceptance (in the copy)

- `flutter test`: lucia VM 451 pass, chrome 434 pass, `--wasm` 434 pass;
  flutter_lucia 105 (docs_test included); lucia_test 47; lucia_router 76; lucia_net 82;
  lucia_paths 34; devtools_extension 67. `dart test` lucia_lint 23.
- `flutter analyze`: no issues in every package and at the root.
- Set/notify path not touched (new code: a `Store` method, a new class, a
  `CrashReporter.callback` option, test-only StoreRef helpers). AOT microbench, live
  tree vs patched, 5 interleaved rounds, ns/op best (median): Store.set + listener
  4.58 (4.70) vs 4.62 (4.71); Cell.set + listener 4.61 (4.76) vs 4.63 (4.82); Store.set
  no listener 2.90 (2.94) vs 2.91 (3.01); create + dispose Cell 4.99 (5.15) vs 4.90
  (4.99); ListCell.add 6.99 (7.06) vs 6.98 (7.07). All within noise (load 6.1-6.7).

## Study files changed (old copies kept as `*.pre_last3`)

- `~/Desktop/Lucia/benchmarks/comparison/test/testability/lucia_test.dart`, `RESULTS_DRAFT.md`
- `~/Desktop/Lucia/benchmarks/learnability/lucia_todo_rerun/lib/{todo,main}.dart`,
  `test/todo_store_test.dart`, `RESULTS.md`
- `~/Desktop/Lucia/benchmarks/observe/lib/stacks/{lucia_stack,lucia_crashlytics_adapter}.dart`,
  `test/lucia_crashlytics_test.dart`, `results/setup_lines.md`, `RESULTS.md`

These study files use the new API, so they compile against `~/Desktop/Lucia` only after
this patch is applied.
