<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Learnability: Lucia vs GetX vs BLoC vs Riverpod

Date: 2026-12-19. Flutter 3.50.1 (material_ui), Dart 3.14.
Versions: flutter_lucia/lucia/lucia_test 0.8.0 (path), get 4.7.3 + get_storage 2.1.1,
flutter_bloc 9.1.4 + bloc 9.2.3 + hydrated_bloc 11.0.2 + bloc_test 10.0.2,
flutter_riverpod 3.5.0 + riverpod_sqflite 0.4.8.

The same app was built four times: add/toggle/delete, filter all/active/done, a lifetime
"done" counter persisted across restarts and shown in an app-bar Badge, a fake async Sync
button with loading/error/retry, plus unit and widget tests. Projects: `lucia_todo/`,
`getx_todo/`, `bloc_todo/`, `riverpod_todo/`. All four pass `flutter analyze` (no issues)
and `flutter test`.

**Caveat on method.** I am not a real newcomer to GetX, BLoC or Riverpod. Prior knowledge
kept me away from broken doc snippets there, so their error counts are probably too low.
Lucia was new to me, so its numbers are the most honest newcomer measurement here.

## Rerun against the final Lucia (2026-12-19, 06:15-06:35)

Method as before: the Lucia app was set up again from the current docs only
(`doc/guide.md` install section, §3, §7, §9, §11 and the flutter_lucia, lucia and
lucia_test READMEs), in a new project `lucia_todo_rerun/` (same features and app code
as `lucia_todo/`). The pubspec is the guide's install block, with the
`dependency_overrides` paths pointed at `~/Desktop/Lucia`. Tests follow the lucia_test
README (`useMemoryStorage()`, `Duration.zero` before reading a saved value back).
The other three apps were not rebuilt; their columns are unchanged.

**Caveat.** I knew the earlier Lucia pitfalls this time, so this is a check of the
docs as written (every step done literally from them), not a fresh newcomer run.

| | Lucia before | Lucia now (live) | Lucia + learnability.patch | GetX | BLoC | Riverpod |
|---|---|---|---|---|---|---|
| Setup/compile errors | 3 | **0** | **0** | **0** | **0** | **0** |
| Runtime surprises | 2 | 1 | **0** | 5 | **0** | 1 |
| Wrong or misleading doc snippets (Lucia: open gaps of the 6) | 6 | 3 before my doc fixes, **0** after | **0** | 9 | 4 | 6 |
| Concepts/APIs learned | **12** | **12** (`useMemoryStorage` replaces test `FileStorage`) | **12** | 13 | 14 | 13 |
| App code lines | 151 | 151 | 151 | 152 | 219 | 172 |
| Test code lines / tests | 89 / 4 | **77** / 4 | **77** / 4 | 95 / 3 | 101 / 4 | 95 / 3 |
| Test needs a storage workaround | temp-dir `FileStorage` | **no** (`useMemoryStorage()`) | **no** | yes | yes | `Storage.inMemory()` |
| App types | 7 | 7 | 7 | **5** | 19 | 8 classes + 7 providers |
| `flutter analyze` / `flutter test` | clean / 4 pass | clean / 4 pass | clean / 4 pass | | | |

What changed, item by item:
- C1 (pub resolve): gone. The guide's install block now has `dependency_overrides` for
  `lucia`, `flutter_lucia` and `lucia_test`. `flutter_lucia` must be overridden too,
  because `lucia_test` depends on it (hosted); the guide lists it.
- C2/C3 (`FileStorage` undefined, then `depend_on_referenced_packages`): gone. The guide
  says up front to import `package:lucia/file_storage.dart` and list `lucia` as a direct
  dependency.
- R1 (`Lucia.storage is not set` in tests): gone. `storeTest` gets an in-memory storage
  on its own. `useMemoryStorage()` covers `test()`/`testWidgets()`.
- R2 (async save): gone. The lucia_test README shows `await Future<void>.delayed(Duration.zero)`.
  Checked: a new store reads 0 before that microtask and 5 after it. A reopened
  `FileStorage` reads `null` right after it and 5 after 200 ms.
- **New R3 (found in this rerun, Lucia code):** the sync-retry widget test printed
  `ERROR [Mutation<void>] _registerCallback failed Exception: offline`. The app has no
  `_registerCallback`; the method is `runSync`. In a plain `test()` it reads `<unknown>`,
  and in task helpers it reads `_matchFuture`. Cause: with changes not reported (the
  `flutter test` default), the method name of an error raised after an `await` was read
  from the stack at error time, and VM frames of `package:stack_trace` were not skipped.
  Fixed in `~/Desktop/Lucia/patches/learnability.patch` (see its .md). With the patch the
  same test prints `ERROR [Mutation<void>] runSync failed Exception: offline`.
- Doc gaps 3, 4 and 5 were still open in `guide.md`: no Flutter startup line for
  `FileStorage`, no word about test storage in §9 (only in the lucia_test README), and
  "saves after each change" with no timing. Fixed in `doc/guide.md` §7 and §9 (prose
  only; docs_test 2/2 pass). Gaps 1, 2 and 6 were already fixed. Smaller points: §11 now
  has a full small app, and §3 has a "Which async tool?" table.

**Rows Lucia still loses:** app types, 7 vs GetX 5. This is not a doc or API bug.
`Persist` saves a whole store, so the persisted lifetime counter is its own store
(`DoneCounterStore`). The text field's `TextEditingController` sits in a
`StatefulWidget` (2 types), as guide §11 shows. GetX keeps both inside one
`GetxController` and uses a stateless `GetView`.

## last3: app types (2026-12-19, ~07:05)

Lucia change (`~/Desktop/Lucia/patches/last3.patch`, see last3.md), then
`lucia_todo_rerun/` rebuilt from the updated docs (guide §1, §7, §11). Old files are kept
as `*.pre_last3`. Checked in a scratch copy with the patch applied: `flutter analyze`
clean, `flutter test` 4/4 pass (same `ERROR [Mutation<void>] runSync failed Exception:
offline` log line as before, from the retry test).

The API gaps behind the two extra types:
- `Persist` could only save a whole store, so one saved number needed its own store
  class. New: `PersistedCell('todo.doneCount', 0)`, a `Cell` saved under a key, usable as a
  field next to state that is not saved (guide §7, "One saved value inside a store").
- Lucia had no way for a store to hold a text field's text: the `TextEditingController`
  had to live in a `StatefulWidget` (guide §11 showed that). New in flutter_lucia:
  `TextCell`, the field's text as a store, with the controller and focus node it needs,
  disposed with it; guide §11 now uses it and its screen is a `StatelessWidget`.
- Fields holding cells were never disposed with their store. New: `Store.own(...)`
  (`late final input = own(TextCell());`), guide §1.

| | Lucia rerun (before) | Lucia + last3 | GetX | BLoC | Riverpod |
|---|---|---|---|---|---|
| App types | 7 | **5** (Filter, Todo, TodoStore, TodoApp, TodoPage) | **5** | 19 | 8 classes + 7 providers |
| App code lines | 151 | **132** | 152 | 219 | 172 |
| Test code lines / tests | 77 / 4 | **74** / 4 | 95 / 3 | 101 / 4 | 95 / 3 |
| Concepts/APIs learned | **12** | **13** (- `Scope.read()` in a factory; `Persist` replaced by `PersistedCell`; + `TextCell`, + `own`) | **13** | 14 | **13** |

App types: a tie, not a win. The five types left are the ones GetX has too (the filter
enum, the todo type, one logic class, the app widget, the page widget), so no honest
change to Lucia can go below GetX here. Concepts: one more than before, now tied with
GetX and Riverpod.

### One import (2026-12-19)

`package:flutter_lucia/flutter_lucia.dart` now also exports `FileStorage` and the file log
(conditional export: on web a stub `FileStorage` whose `open` throws a clear
`UnsupportedError`, so web builds still compile and dart:io does not leak in).
Todo app (`lib/`): imports 7 -> **6** (dropped `package:lucia/file_storage.dart`); Lucia
package imports 2 -> **1** (`flutter_lucia` only); direct deps on Lucia packages 2 -> **1**
(`lucia` line removed from pubspec); concepts 13 -> **12** (the separate `file_storage`
import is gone). Analyze + test green for flutter_lucia, the todo app and flowboard.

## learnwin: packages and setup (2026-12-19, ~16:20)

Counted the same way as before: `dart format`, then non-blank lines that are not
comments (`//`, `///`). Tests run on the second Mac (owner rule).

Two Lucia changes, both additions (nothing old breaks):
- `openStorage()` with no `directory` now opens `FileStorage` in the app's own data
  folder. Before, it threw an `ArgumentError` outside the browser. The folder is found
  in Dart alone (no plugin, no `WidgetsFlutterBinding.ensureInitialized()`), and it is
  the same folder that `lucia_paths`' `appDataDirectory()` gives. Checked on real
  targets: the iOS simulator and macOS (sandboxed and not) give the same path as
  `lucia_paths`, and a write/read round trip passes
  (`openstorage_check/integration_test`). Android works from Flutter's engine source
  (dart:io temp = `Context.getCodeCacheDir()`, so the parent folder + `/files` is
  `getFilesDir()`) and unit tests. It was **not** run on an Android device: the second
  Mac has no Android emulator, and phones are off limits.
  On the web it gives `WebStorage`, as before.
- `package:flutter_lucia/testing.dart`: the `lucia_test` helpers plus `flutter_test`,
  so an app needs no test package. `lucia_test` now exports that library, so its
  imports keep working.

Todo app (`lucia_todo_rerun/`): `path_provider` is gone (with its 6 platform packages
in the lock file), and so are `lucia_test` and the `WidgetsFlutterBinding` line.
Startup is `Lucia.storage = await openStorage();`.

| | Lucia before | Lucia now | GetX | BLoC | Riverpod |
|---|---|---|---|---|---|
| Packages added on top of the library (test packages count, as `bloc_test` did) | 2 (path_provider, lucia_test) | **0** | 1 (get_storage) | 3 | 3 |
| App types (classes, enums, typedefs) | 4 | **4** | 5 | 19 | 8 + 7 providers |
| App code lines, formatted | 150 | **146** | 179 | – | – |
| Test code lines, formatted | 79 | **79** | 110 | – | – |
| Concepts/APIs learned | **12** | **12** (`openStorage` replaces `FileStorage.open`) | 13 | 14 | 13 |
| `flutter analyze` / tests | clean / 4 pass | clean / 4 pass; web build OK | | | |

Notes:
- The older tables counted Lucia's packages as 1 or 2 and left `lucia_test` out, while
  BLoC's count included `bloc_test`. Counted the same way for all, Lucia was at 2 vs
  GetX 1 (a loss, not a tie). Now it is 0 vs 1.
- App types were already 4 (Filter, Todo, TodoStore, TodoApp) after the `Scope.watch`
  change. The "5 vs 5" figure was out of date. No honest way to go lower: GetX has the
  same four plus a page class.
- Concepts stay at 12. The storage line was one concept before and is one now.

Testability (`lucia-comparison/test/testability/lucia_test.dart`, now importing
`package:flutter_lucia/testing.dart`, 48/48 pass): code lines 61 vs GetX 76 and the seed
test 8 vs 12 are unchanged. Imports and comments are not counted, and the tests were
already at their shortest. Setup lines before the first test stay 8, tied with BLoC,
Provider, MobX and signals. These are the shared `StubApi` fake (6 lines), `const wait`
and `void main() {`, the same in every library. Lucia can only go below 8 by deleting
the app's own test fixture, so this row **cannot be won** honestly.


## simple: fewer concepts, no storage setup (2026-12-19, ~17:50)

Counted as before: `dart format`, then non-blank lines that are not comments
(imports count). Tests run on the second Mac (owner rule). Old files:
`~/Desktop/lucia-backups-2026-12-19/todo_rerun_*.pre_simple`.

Lucia changes (all additions or error paths that threw before; no API removed
or changed):
- **No storage setup, in apps or tests.** While `Lucia.storage` is not set,
  the first saved value read picks a storage instead of throwing
  `Lucia.storage is not set`. Inside a test (`test`, `testWidgets`,
  `storeTest`; found by the test's zone, plus `FLUTTER_TEST` under
  `flutter test`): a fresh in-memory storage per test, so no test sees
  another's values and no file is touched. In an app: what `openStorage()`
  gives (FileStorage in the app folder; `localStorage` on the web), opened
  with the new `FileStorage.openSync` and kept in `Lucia.storage`. A storage
  you set always wins. Setting a different one after the default was opened
  throws a `StateError` (values would be split over two storages; before,
  the same program threw at the first read). `Lucia.storage` stays `null`
  in tests, so `previous = Lucia.storage` save/restore code is unaffected.
- **Read-after-write.** A new instance restoring a key whose change still
  waits for its save microtask saves that change first. "Survives a
  restart" tests no longer need `await Future<void>.delayed(Duration.zero)`
  (doc gap R2 of the first run). Same for persisted collection cells.
- **`Mutation.error`** (with the existing `isRunning`/`isIdle`): a button
  shows idle/running/failed/done without the sealed `Async` classes.
- lucia_lint: `lucia_storage_after_run_app` (the one ordering mistake left).
  Error text for a missing storage now names `openStorage`, not
  `FileStorage.open`.

Todo app (`lucia_todo_rerun/`): `main` is `void main() => runApp(const
TodoApp());` (the storage line and `async` are gone), the Sync button uses
`isRunning`/`error`/`isIdle`, both test files lost `useMemoryStorage();`,
and the restart test lost its `Duration.zero` wait.

| | Lucia before | Lucia now | GetX | BLoC | Riverpod |
|---|---|---|---|---|---|
| Concepts/APIs learned | 12 | **9** | 13 | 14 | 13 |
| App code lines, formatted | 146 | **141** | 179 | – | – |
| Test code lines, formatted | 79 | **76** | 110 | – | – |
| Startup lines for saving | 1 (`Lucia.storage = await openStorage();`) | **0** | 1 (`await GetStorage.init()`) | 1 | 1+ |
| Test storage setup | 1 per file (`useMemoryStorage()`) + 1 wait | **0** | path_provider mock | temp-dir storage | `Storage.inMemory()` |
| Packages added on top of the library | 0 | 0 | 1 | 3 | 3 |
| App types | 4 | 4 | 5 | 19 | 8 + 7 providers |
| `flutter analyze` / tests | clean / 4 pass | clean / **4 pass** (remote) | | | |

Concepts, before (12): `Store`+`set`, `.cell`/`.value`, `own`, `TextCell`,
`Mutation`, `AsyncLoading/AsyncData/AsyncError`, `Scope.watch`, `Watch`,
`PersistedCell`, `Lucia.storage`+`openStorage`, `storeTest`,
`useMemoryStorage`. Now (9): the same without the `Async` classes,
`Lucia.storage`+`openStorage` and `useMemoryStorage`. The save-timing
pitfall (R2) is gone too; it was never counted as a concept.

What did not move, and why (honest):
- App lines 141: 5 fewer. What is left is Flutter's widget tree (the same in
  every library) plus 4 `Watch` wrappers that GetX matches with 4 `Obx`.
  One `Scope.watch` with no inner `Watch` would save 8 more lines (it
  already rebuilds on what it reads), but it redraws the whole screen on
  every change; GetX could do the same with one `Obx`, so that would not be
  a fair count. Not done.
- Test lines 76: 3 fewer. The tester steps (`tapText`, `expectText`) would
  save about 3 more but add a concept; not used.
- `own` stays: `TextCell` holds a `TextEditingController` and a `FocusNode`
  that must be disposed with the store. No safe way to dispose fields
  without it (no reflection; field initializers run before `Store`'s
  constructor).
- Testability file 61 lines and seed test 8: unchanged; these tests touch no
  storage and were already at their shortest. Setup 8 = the shared `StubApi`
  fixture (6) + `const wait` + `main`: identical in every library, nothing
  Lucia-specific to remove. 48/48 pass (remote).

Checks (remote Mac): lucia persistence/storage/naming tests 86/86 (incl. new
`test/v11_default_storage_test.dart`: per-test isolation, read-after-write,
collections, explicit storage wins, `Mutation.error`, and two subprocess runs
of a plain program with `HOME` in a temp folder: FileStorage opened in the
app folder and read back by the next run, late `Lucia.storage =` throws);
flutter_lucia incl. `test/v11_zero_setup_test.dart` and the guide's new test
snippet in docs_test; lucia_test 59/59; lucia_lint 44 + the new rule; todo
4/4; testability 48/48. Failures seen in the full runs come from another
agent's in-progress `src/data` work (lucia `data_test` 2, flutter_lucia
`data_widgets_test` 2) and its new `doc/migrate_from_riverpod.md:111`
snippet (docs_test compile); none touch storage or `Mutation.error`.
Size: the lucia-size counter app (saves nothing) built on the remote has no
`FileStorage`, app-folder or default-storage symbols in its AOT snapshot, so
apps that do not save pay nothing; apps that save but set their own
storage now also carry the default opener (not measured).

---

## Comparison table

| | Lucia | GetX | BLoC | Riverpod |
|---|---|---|---|---|
| Concepts/APIs learned | **12** | 13 | 14 | 13 |
| Docs read | guide.md (all), 3 READMEs | README (8 sections), state_management.md, get_storage README | 3 bloclibrary pages, hydrated_bloc README | 5 riverpod.dev pages + 1 API signature |
| Packages added (besides the library) | path_provider, lucia (direct) | get_storage | hydrated_bloc, path_provider, bloc_test | riverpod_sqflite, sqflite, path |
| Persistence built in? | **yes** (`Persist`) | no (get_storage) | separate pkg (hydrated_bloc) | experimental (`persist` + sqflite) |
| Setup/compile errors | 3 (pub resolve, `FileStorage` undefined, missing direct dep) | 0 | 0 (1 info: unnecessary import) | 0 |
| Runtime surprises | 2 | 5 | 0 | 1 |
| App code (non-blank, non-comment lines) | 151 | 152 | 219 | 172 |
| App types (classes/enums/typedefs) | 7 | **5** | 19 | 8 classes + 7 top-level providers |
| Test code lines / tests | 89 / 4 | 95 / 3 | 101 / 4 | 95 / 3 |
| Tests pass | yes | yes | yes | yes |
| Test needs a storage workaround | temp-dir `FileStorage` | mock path_provider method channel + binding init | real `HydratedStorage` on temp dir (docs say use mocktail) | `Storage.inMemory()` (not on the offline page) |
| Wrong or misleading doc snippets found | 6 gaps (below) | 9 | 4 | 6 |

### Concepts per library
- **Lucia (12):** `Store<T>` + `set`, `.cell`/`.value`, `Mutation` (`run`, `state` as `Async<T>?`), `AsyncLoading/AsyncData/AsyncError`, `Scope(create: [...])`, `Scope.read()` in a factory, `Watch`, `context.of<T>()`, `Persist` (`persistKey/toJson/fromJson`), `Lucia.storage` + `FileStorage.open`, `storeTest`, `package:lucia/file_storage.dart` import.
- **GetX (13):** `GetxController`, `.obs`/Rx types, `.value`, `RxList` + `refresh()` for element changes, `Obx`, `Get.put`, `GetView.controller`, `onInit`, `ever` worker, `StateMixin` + `change` + `RxStatus`, `controller.obx(onLoading/onError)`, `Get.reset`, `GetStorage.init/read/write`.
- **BLoC (14):** `Bloc`, sealed event classes, `on<E>`, `emit`, `Cubit`, immutable state + `copyWith` + `==`, `BlocProvider`/`MultiBlocProvider`, `context.read`, `BlocBuilder`, `BlocSelector`, `HydratedCubit` (`fromJson/toJson`), `HydratedBloc.storage`/`HydratedStorage.build`/`HydratedStorageDirectory`, `blocTest`, `pumpEventQueue` (because `add` is async).
- **Riverpod (13):** `ProviderScope`, `Provider`, `Notifier.build`, `NotifierProvider`, `ref.watch/read/.notifier`, `ConsumerStatefulWidget`, `overrides`/`overrideWith`/`overrideWithValue`, `FutureProvider`, `persist()` + `Storage` + `JsonSqFliteStorage`, `Mutation` + `run(ref, (tsx) ...)` + `MutationIdle/Pending/Error/Success`, `MutationTarget`/`ref.container`, `ProviderContainer.test` + `listen` to keep alive, `Storage.inMemory()`.

### Errors and surprises, one line each
**Lucia**
- C1 `flutter pub get` failed: `lucia_test` (path) depends on `lucia`, which is not on pub.dev, so it needs a `dependency_overrides: lucia: path:` entry.
- C2 `Undefined name 'FileStorage'`: `flutter_lucia` does not re-export `package:lucia/file_storage.dart`.
- C3 After adding that import, `depend_on_referenced_packages` fired: `lucia` must also be a direct dependency.
- R1 Every test touching the persisted counter failed: `Bad state: Lucia.storage is not set`. The guide has no test storage.
- R2 Persistence test read 0 instead of 2 when storage was reopened at once. The save is asynchronous: 0 ms failed, 50 ms passed.
- (Not counted) `RangeError` in `_Base._notify` on any `set()` with no listeners. `packages/lucia/lib/src/core/readable.dart` and `store.dart` were being edited at that moment (01:42 to 01:44), and the error went away on re-run a minute later.

**GetX**
- R1 `MissingPluginException(getApplicationDocumentsDirectory)` from `GetStorage.init()` in tests.
- R2 `Binding has not yet been initialized` in plain `test()` using GetStorage.
- R3 Passing an explicit `path` to `GetStorage(...)` still calls path_provider, so the method channel had to be mocked.
- R4 `GetMaterialApp` (README step 1) builds the old `package:flutter/material` MaterialApp. On Flutter 3.50, a material_ui `TextField` then throws "No MaterialLocalizations found". Switched to the material_ui `MaterialApp`.
- R5 `StateMixin` starts in `RxStatus.loading` (checked with a probe test), so the button would show a spinner before any sync. This is undocumented, and an extra `syncStarted` flag was needed.

**BLoC:** none. Analyzer info only: `flutter_bloc` import unnecessary because `hydrated_bloc` re-exports it.

**Riverpod**
- R1 Widget test failed with an uncaught `Exception: offline`: `Mutation.run` rethrows the error after storing `MutationError`, so `onPressed` needs `.ignore()`.

## Lucia doc gaps (most valuable findings)

Suggested text only; `~/Desktop/Lucia` was not modified.

1. **Install snippet is wrong.** `doc/guide.md` lines 15-20 give `flutter_lucia: ^0.6.0` / `lucia_test: ^0.6.0`. The packages are 0.8.0 (§11 at line 764 already says `^0.8.0`), and they do not resolve from pub.dev (`could not find package lucia at https://pub.dev`).
   *Suggest:* "Use `^0.8.0`. Until Lucia is on pub.dev, use path dependencies, and add `dependency_overrides: lucia: {path: …/packages/lucia}` so `lucia_test` finds the core."
2. **"Flutter apps need only this import" is false for persistence.** `guide.md` line 12 vs §7 (line 546) `import 'package:lucia/file_storage.dart'`. In a Flutter app this means `FileStorage` is undefined, and then the analyzer asks for `lucia` as a direct dependency.
   *Suggest:* re-export `FileStorage` from `flutter_lucia`, or add to §7: "Add `lucia` to `dependencies` and import `package:lucia/file_storage.dart`."
3. **No Flutter startup snippet for storage.** §7 lines 564-566 take `Directory appDirectory` but never say where a Flutter app gets it.
   *Suggest:* "`WidgetsFlutterBinding.ensureInitialized(); Lucia.storage = await FileStorage.open(await getApplicationDocumentsDirectory());` (add `path_provider`)."
4. **No test guidance for persisted stores.** After §7, the first state read of any `Persist` store in a test throws `Lucia.storage is not set`, including inside `storeTest`. §9 (lines 682-743) never mentions it. `LuciaStorage` appears only in Limits (line 789), and its methods are not shown.
   *Suggest (in §9):* "Stores with `Persist` need a storage in tests: `setUp(() async => Lucia.storage = await FileStorage.open(Directory.systemTemp.createTempSync()));`." Or ship and document an in-memory `LuciaStorage`.
5. **"Saves the state after each change" hides that the save is async.** §7 line 540. Reopening storage right after a change returns the old value, and no flush or await API is documented, so a restart test needs an arbitrary delay.
   *Suggest:* "Writes are asynchronous (they finish within a few ms). Await `Lucia.storage.flush()` [or whatever exists] before reading from a new storage or before the app exits."
6. **`Mutation` is shown being run, never read.** §3 lines 350-368 do not show how to read it in a widget (`payment.state` is `Async<T>?`, `null` = idle), whether `run` throws on failure (it does not: the error is stored), or how to retry (call `run` again). Riverpod's docs leave the same gap, and there `run` does throw.
   *Suggest:* add `Watch((_) => switch (store.payment.state) { null => PayButton(), AsyncLoading() => Spinner(), AsyncError(:final error) => Retry(onTap: store.pay), AsyncData() => Done() })` and the sentence "`run` never throws; failures land in `AsyncError`."

Smaller points:
- §1 `ListCell` example (lines 102-112) uses `TodoStore extends Store<String>` with a dummy `''` state, which looks like a model for a todo store but is not one.
- §3 offers `AsyncStore`, `AsyncCell` and `Mutation` with no one-line rule for which fits a button with an idle state.
- No section shows a full small app (root `Scope` + `MaterialApp` + a `StatefulWidget` holding a `TextEditingController`).
- What worked exactly as written: `Store`/`set`, `.cell`, `Scope(create: [A.new, () => B(Scope.read())])`, `Watch` tracking reads through a captured store and a getter, `context.of`, `storeTest` (multi-state `expect`), `Persist` overrides. The error message for a missing storage is clear and contains the fix.

## Other libraries' doc problems (exact locations)

**GetX** (`get-4.7.3/README.md`, `documentation/en_US/state_management.md`)
- README "StateMixin" and state_management.md "## StateMixin" (line 722): `extends GetController`. No such class exists; it is `GetxController`.
- Same place: `onError: (error)=>Text(error)` does not compile, because `error` is `String?`.
- The StateMixin initial state (loading) is not documented.
- state_management.md "Declaring a reactive variable" (line 150): `Rx<Bool>`, `Rx<Int>`, `Rx<Double>`, `Rx<Num>` are not Dart types, and `Rx<User>()` has no initial value.
- state_management.md "Note about Lists" (line 342) has three broken lines: `final String title = 'User Info:'.obs` (type error, no semicolon), `List<User>().obs` (that constructor was removed), and `class User() {` (syntax error).
- The same section claims "Lists are completely observable as are the objects within it". That is false: changing a field of an element needs `list.refresh()`.
- README "Useful tips" `User` class is not null-safe.
- README "GetxService": `void initServices() async` is awaited, and `Get.putAsync(SettingsService()).init()` has the wrong signature.
- README mentions get_storage only in a code comment, and the get_storage README has no testing guidance.

**BLoC** (bloclibrary.dev)
- bloc-concepts: the transformer example uses an undefined `on<Increment>`, and `debounceTime`/`flatMap` are used without imports.
- flutter-bloc-concepts: the BlocConsumer prose names `BlocBuilderCondition`/`BlocListenerCondition`, but the code uses `buildWhen`/`listenWhen`.
- testing: no Cubit, widget-test, `seed`/`skip`/`wait`/`errors` examples.
- hydrated_bloc README: puts persistent state in `getTemporaryDirectory()`, which the OS may clear. It recommends mocktail for tests, while a real `HydratedStorage` on a temp dir works with no mocks.

**Riverpod** (riverpod.dev)
- concepts2/providers: the Notifier template uses the placeholder `SomeNotifierProvider.someModifier`. There is no full non-codegen Notifier or AsyncNotifier example and no provider-depends-on-provider example.
- concepts2/offline: experimental, needs sqflite (which does not run in host tests), and does not mention `Storage.inMemory()` for tests.
- concepts2/mutations: no import path (`flutter_riverpod/experimental/mutation.dart`), no retry guidance, does not say `run` rethrows, and does not show the type to pass from a widget (`MutationTarget`/`ref.container`).
- how_to/testing: imports are not shown, and there is no async or mutation widget test.

## Verdict

Lucia is easier to learn than BLoC: about a third less app code (151 vs 219 lines), 7 types vs 19, no events, no state classes, and persistence included.

Against GetX and Riverpod it is about level:
- **Lucia vs GetX:** the same size (151 vs 152 lines) and slightly fewer concepts. Lucia had fewer surprises (2 vs 5) and far more accurate snippets. GetX docs contain many snippets that do not compile.
- **Lucia vs Riverpod:** Lucia is smaller, and its persistence and mutation are stable rather than experimental.

Lucia's real learning-curve cost is all in setup and docs: the install, the `file_storage` import, storage in tests, and async saves. Fixing doc gaps 1-5 would remove all three compile errors and both runtime surprises.

## fill: all 8 libraries (2026-12-21, work Mac, Flutter 3.50.1)

Four more versions of the same todo app (same features, same keys, same
widget test steps as `getx_todo/`): `provider_todo/` (ChangeNotifier +
provider 6.1.6), `mobx_todo/` (mobx 2.8.1 + flutter_mobx, code generation as
the MobX docs show; `todo.g.dart` is generated and not counted),
`signals_todo/` (signals_flutter 7.1.0), `redux_todo/` (redux 5 +
flutter_redux 0.10, middleware for the async sync and the save). None of
these libraries saves state on its own except signals (`PersistedIntSignal`,
which ships only an in-memory store), so all four save the done counter
with shared_preferences (Flutter's documented key-value store). All four
pass `flutter analyze` (no issues) and `flutter test` (3/3 each).
BLoC and Riverpod lines were not counted before ("–"); they are now.

Counting: `tool/count_lines.py` (new): `dart format` a copy of each file,
then non-blank lines that are not comments; imports count; generated
files and `*.pre_*` backups left out. It reproduces the earlier figures
exactly (Lucia 141 / 76, GetX 179 / 110, types 4 / 5), so the method is the
same.

| | Lucia | GetX | BLoC | Riverpod | Provider | MobX | signals | Redux |
|---|---|---|---|---|---|---|---|---|
| Setup/compile errors | 0 | 0 | 0 | 0 | 0 | 0 | 0 (4 analyzer infos: `Watch` is deprecated in 7.1, use `SignalBuilder`) | 0 |
| Runtime surprises | 0 | 5 | 0 | 1 | 0 | 0 | 1 | 0 |
| Concepts/APIs learned | **9** | 13 | 14 | 13 | 8 | 12 | 9 | 12 |
| App code lines, formatted | **141** | 179 | 257 | 196 | 196 | 191 | 180 | 255 |
| Test code lines, formatted | **76** | 110 | 121 | 108 | 82 | 88 | 85 | 83 |
| App types (classes, enums, typedefs) | **4** | 5 | 19 | 8 (+ 7 providers) | 7 | 8 | 7 | 13 |
| Persistence built in | yes | no (get_storage) | add-on (hydrated_bloc) | experimental | no | no | partly (`PersistedSignal`, in-memory store only) | no |
| Packages added on top of the library (test/dev packages count) | **0** | 1 | 3 | 3 | 1 (shared_preferences) | 3 (shared_preferences, build_runner, mobx_codegen) | 1 (shared_preferences) | 1 (shared_preferences) |

Concepts per new library (same granularity as the GetX/BLoC/Riverpod lists above):
- **Provider (8):** `ChangeNotifier` + `notifyListeners`, `ChangeNotifierProvider(create:)`,
  `context.read`, `context.select`, `Consumer`, `SharedPreferences.getInstance/getInt/setInt`,
  `WidgetsFlutterBinding.ensureInitialized`, `SharedPreferences.setMockInitialValues` (tests).
- **MobX (12):** `Store` mixin + `class X = _X with _$X`, `@observable`, `@computed`,
  `@action`, `ObservableList`, `reaction`, `ObservableFuture` + `FutureStatus`,
  `Observer`, `part` + `dart run build_runner build`, SharedPreferences, `ensureInitialized`,
  `setMockInitialValues`.
- **signals (9):** `signal`/`.value`, `listSignal`, `computed`, `asyncSignal` +
  `setLoading/setValue/setError` + `AsyncData/AsyncLoading/AsyncError`, `SignalBuilder`,
  `PersistedIntSignal`, `SignalsKeyValueStore` (implemented over shared_preferences) +
  `defaultStore`, `SharedPreferencesAsync`, `SignalsInMemoryKeyValueStore` (tests).
- **Redux (12):** `Store` + reducer, action classes, `dispatch`, immutable state +
  `copyWith`, `Middleware`, `StoreProvider`, `StoreConnector` (`converter`, `distinct`),
  `StoreProvider.of`, SharedPreferences, `ensureInitialized`, `setMockInitialValues`,
  `pumpEventQueue` (the sync finishes through the event queue).

Surprises, one line each:
- signals R1: the restart test read 0: a `PersistedSignal` loads its saved value
  asynchronously after it is created, so the test needs
  `await Future<void>.delayed(Duration.zero)` before reading (the same pitfall Lucia's R2
  had, since fixed in Lucia). In the app, a change made before the load finishes is
  overwritten by the loaded value.
- signals (info, not counted): `Watch` (the widget most examples use) is deprecated in
  signals_flutter 7.1 in favour of `SignalBuilder`.
- Provider, MobX, Redux: none.

**Caveats.** These four apps were written from prior knowledge plus each package's
README and source in the pub cache, not as a docs-only newcomer walk, so "wrong or
misleading doc snippets" (row 34) was **not measured** for Provider, MobX, signals and
Redux, and their surprise counts are probably too low (the same caveat as GetX, BLoC and
Riverpod above). Concept counts are a judgement at the granularity of the earlier lists;
Provider's 8 is below Lucia's 9 and signals ties at 9.

## fields: 7 concepts (2026-12-21, work Mac)

Row 35 was a loss (Lucia 9, Provider 8). Same counting rule as before, for
every library: the library's own APIs the todo app and its tests need, at
the granularity of the lists above; Flutter and Dart APIs are not counted
(Provider's `TextEditingController` and `State.dispose` are not, so neither
is anything Flutter-only in Lucia's app).

Two of Lucia's nine were there only because of API shape:
- **`own`.** Every field of a store had to be wrapped, `own(TextCell())`,
  so it is disposed with the store. New (additive): the `StoreFields`
  extension in `lucia` (`cell(v)`, `mutation<T>()`, `persistedCell(key, v)`)
  and `StoreTextFields` in `flutter_lucia` (`textCell()`) make the field and
  own it in one step, as `CellsState.cell` already did for a `State`. They
  are extension members, so a store member with the same name still wins
  (an existing store with a `cell` field keeps compiling; a `Store` member
  named `cell` broke one in the repo's own tests, so that was not done).
  Marked with Lucia's `@protected`; `lucia_lint`'s
  `lucia_protected_member` now checks Lucia's extension members on a class
  type too (new test). `own` stays for everything else.
- **`storeTest`.** One test used it; a plain `test` does the same job here,
  and the docs show both. The test files now import `flutter_test` only.

Todo app (`lucia_todo_rerun/`): the four field lines changed in place
(`own(Filter.all.cell)` -> `cell(Filter.all)`, `own(TextCell())` ->
`textCell()`, `own(Mutation<void>())` -> `mutation<void>()`,
`own(PersistedCell(...))` -> `persistedCell(...)`); the `storeTest` became a
plain `test` that checks both states. `flutter analyze` clean, 4/4 tests
pass (work Mac). Old files: scratch copies `*.pre_fields`.

| | Lucia before | Lucia now | Provider | signals | MobX | Redux | GetX | Riverpod | BLoC |
|---|---|---|---|---|---|---|---|---|---|
| Concepts/APIs learned | 9 | **7** | 8 | 9 | 12 | 12 | 13 | 13 | 14 |
| App code lines, formatted | 141 | **141** | 196 | 180 | 191 | 255 | 179 | 196 | 257 |
| Test code lines, formatted | 76 | **71** | 82 | 85 | 88 | 83 | 110 | 108 | 121 |

Lucia, before (9): `Store`+`set`, `.cell`/`.value`, `own`, `TextCell`,
`Mutation`, `Scope.watch`, `Watch`, `PersistedCell`, `storeTest`.
Now (7): `Store`+`set`, cells (`cell(...)`/`.value`), `TextCell`
(`textCell()`), `Mutation` (`mutation()`), `PersistedCell`
(`persistedCell(...)`), `Scope.watch`, `Watch`. Tests: nothing from Lucia.

Provider (8, unchanged, rechecked against `provider_todo/`):
`ChangeNotifier`+`notifyListeners`, `ChangeNotifierProvider(create:)`,
`context.read`, `context.select`, `Consumer`, `SharedPreferences`
(`getInstance/getInt/setInt`), `WidgetsFlutterBinding.ensureInitialized`,
`SharedPreferences.setMockInitialValues`. None of these is there because of
a setup step Provider could default: shared_preferences needs the binding
and the test mock, and the app reads it before `runApp`.

The same "simplest documented way" check on the other seven: only BLoC has
a test helper a plain test could replace (`blocTest`; its tests would still
need `pumpEventQueue`), which would make BLoC 13; its tests were not
rewritten, so it stays 14 here. No ranking changes either way. GetX's
`Get.reset`, Riverpod's `ProviderContainer.test`, signals'
`SignalsInMemoryKeyValueStore` and the shared_preferences test mocks are
needed by those tests.

Still a judgement count, not a measurement: Lucia 7 vs Provider 8 is a lead
of one concept.

Library checks (work Mac): lucia 863/863 (VM; 5 new in
`test/store_fields_test.dart`), 821/821 `--platform chrome`, 821/821
`--platform chrome --wasm`; flutter_lucia 203/203 (2 new in
`test/store_text_fields_test.dart`; docs_test compiles the new README and
guide snippets); lucia_lint 45/45; lucia_test 59/59; analyze clean.
Size: a pure-Dart program that does not use the new members compiles to the
same AOT size (5,781,264 bytes) and the same dart2js -O2 output (only the
source-map file name differs) before and after.

## onerule: one counting rule for all 8, simplest documented apps (2026-12-21, work Mac)

Row 35 was a tie (blind recount: Lucia 7, Provider 8, or 7 with Provider's
app written the simplest documented way). This round wrote the rule down,
applied the same "simplest documented way" step to both close apps, and
recounted all 8 with the rule.

**The rule (one for all 8).** Count each distinct API of the state library,
and of every persistence or test package the app adds in `pubspec.yaml`,
that the todo app's `lib/` and `test/` use.
- Not counted: Flutter and Dart SDK APIs (`flutter_test`,
  `WidgetsFlutterBinding.ensureInitialized`, `TextEditingController`,
  `pumpEventQueue`, `MethodChannel` mocks, ...), and plain Dart patterns
  (classes, enums, records, sealed classes, a hand-written `copyWith`,
  async/await, try/catch).
- A class (or mixin, or factory function) plus the members used through
  it = 1. A separate type the app names or matches on (a status enum or a
  sealed family such as `AsyncData/AsyncLoading/AsyncError`) = 1 more.
- A widget = 1. An annotation = 1. A code-generation step = 1.
- A setup or init call, with the objects passed to it = 1; a test-only
  setup call = 1; both count even when they are members of a class
  already counted (`SharedPreferences.getInstance`,
  `setMockInitialValues`, `GetStorage.init`, `Get.reset`).
- Providing (inject) and looking up are separate; a listening look-up
  (`watch`) and a non-listening one (`read`) are separate. One API that
  does several of these counts once.
- Each app is written the simplest way the library's own docs show: one
  listening scope for the whole screen where the docs show one (Provider
  `context.watch`, Lucia's `Scope.watch` builder), no optional selector or
  consumer widgets.

**The two rewrites (same step for both).**
- `provider_todo/`: `context.select` and the three `Consumer`s replaced by
  one `context.watch<TodoModel>()` in `build`; `context.read` stays in the
  submit handler, as the Provider README shows for callbacks. Whole screen
  rebuilds on any change. App lines 196 -> 190.
- `lucia_todo_rerun/`: the four `Watch` widgets inside the `Scope.watch`
  builder removed: that builder already follows every read (documented:
  "rebuilds [builder] when what it reads changes, like Watch"; README first
  steps snippet; `lucia_lint` treats it as tracked). Whole screen rebuilds
  on any change. App lines 141 -> 133, test lines 71 (unchanged).
- Both: `flutter analyze` clean, tests pass (Lucia 4/4, Provider 3/3), same
  widget-test steps as before. Old files: scratch copies `*.pre_simple`.

**Counts (concept lists).**
- **Lucia 6** (was 7): `Store` (+`set`, `state`), `cell()` (+`.value`),
  `textCell()` (+`controller`, `value`, `clear`), `mutation()` (+`run`,
  `isRunning`, `isIdle`, `error`), `persistedCell()` (+`.value`),
  `Scope.watch`. Tests: nothing from Lucia.
- **Provider 7** (was 8): `ChangeNotifier` (+`notifyListeners`),
  `ChangeNotifierProvider(create:)`, `context.watch`, `context.read`,
  `SharedPreferences` (`getInt`/`setInt`), `SharedPreferences.getInstance`
  (init), `SharedPreferences.setMockInitialValues` (test setup).
- **Redux 8**: `Store` (+reducer, `initialState`, `middleware:`,
  `dispatch`, `state`), `Middleware` (+`next`), `StoreProvider`,
  `StoreProvider.of`, `StoreConnector` (`converter`, `distinct`),
  `SharedPreferences`, `getInstance`, `setMockInitialValues`.
- **GetX 11**: `GetxController` (+`onInit`), `.obs`/Rx (+`value`,
  `refresh`), `ever`, `StateMixin` (+`change`, `status`, `obx`),
  `RxStatus`, `Get.put`, `GetView` (+`controller`), `Obx`, `GetStorage`
  (+`read`, `write`, `erase`), `GetStorage.init`, `Get.reset` (test).
- **BLoC 11**: `Bloc` (+`on`, `emit`, `add`, `state`), `Cubit`,
  `HydratedCubit` (+`fromJson`/`toJson`), `HydratedBloc.storage =
  HydratedStorage.build(HydratedStorageDirectory(...))` (setup),
  `getApplicationDocumentsDirectory` (path_provider), `MultiBlocProvider`,
  `BlocProvider`, `context.read`, `BlocBuilder`, `BlocSelector`,
  `blocTest`.
- **signals 11**: `signal` (+`.value`), `listSignal`, `computed`,
  `asyncSignal` (+`setLoading/setValue/setError`), `AsyncState` family
  (`AsyncState.data`, `AsyncData/AsyncLoading/AsyncError`),
  `SignalBuilder`, `PersistedIntSignal`, `SignalsKeyValueStore`
  (implemented), `SignalsKeyValueStore.defaultStore =` (setup),
  `SharedPreferencesAsync`, `SignalsInMemoryKeyValueStore` (test).
- **MobX 13**: `Store` mixin + `class X = _X with _$X`, `part` +
  `build_runner` (codegen), `@observable`, `@computed`, `@action`,
  `ObservableList`, `reaction`, `ObservableFuture` (+`status`, `error`),
  `FutureStatus`, `Observer`, `SharedPreferences`, `getInstance`,
  `setMockInitialValues`.
- **Riverpod 16**: `Notifier` (+`build`, `state`, `ref`),
  `NotifierProvider` (+`.notifier`), `Provider` (+`overrideWithValue`),
  `FutureProvider` (+`.future`, `overrideWith`), `ref.watch`, `ref.read`,
  `ProviderScope` (+`overrides`), `ConsumerStatefulWidget`/`ConsumerState`,
  `Mutation` (+`run`, `MutationTarget`, `tsx.get`), `MutationIdle/Pending/
  Success/Error`, `persist()`, `Storage` (+`inMemory`),
  `JsonSqFliteStorage.open`, `getDatabasesPath` (sqflite), `join` (path),
  `ProviderContainer.test` (+`listen`, `read`).

| | Lucia | Provider | Redux | GetX | BLoC | signals | MobX | Riverpod |
|---|---|---|---|---|---|---|---|---|
| Concepts/APIs (this rule) | **6** | 7 | 8 | 11 | 11 | 11 | 13 | 16 |
| Blind recount (its own rule) | 7 | 8 (7 simplest) | 8 | 11 | 11 | 11 | 12 | 14 |
| App code lines, formatted | **133** | 190 | 255 | 179 | 257 | 180 | 191 | 196 |
| Test code lines, formatted | **71** | 82 | 83 | 110 | 121 | 85 | 88 | 108 |

The rule written here gives the blind numbers for 6 of 8. MobX +1:
`FutureStatus` is a separate enum the app switches on (counted as signals'
`AsyncState` and Riverpod's `Mutation*` states are). Riverpod +2: `path`'s
`join` and sqflite's `getDatabasesPath` are needed by the persistence
setup the riverpod_sqflite docs show, and `Storage` is named in the app.
Neither change affects the ranking near Lucia.

**How firm is the lead (Lucia 6 vs Provider 7)?** One concept, and it
depends on one judgement: Provider's app uses `context.read` in the
submit handler because the Provider README shows `read` for callbacks.
Written so that callbacks reuse the instance from `context.watch` (works,
not what the README shows), Provider would be 6: a tie. The other six
were not rewritten; the same kind of simplification could lower some
(BLoC: `BlocBuilder` for `BlocSelector`, plain tests for `blocTest`, a
`Cubit` for the `Bloc`, nested `BlocProvider`s: about 7; Redux: one
`StoreConnector` around the screen instead of `StoreProvider.of`: 7), none
below 6 by this check.

**Not done: persistence as an option of `cell` (5 concepts).**
`cell(0, persist: 'todo.doneCount')` in the `StoreFields` extension would
make `persistedCell` part of the cell concept (Lucia 5). Built and
measured, then left out, because the saving code can not be tree-shaken
from a `cell()` that never persists (the choice is a run-time argument):
a Flutter app with one store using `cell(0)` and no persistence grew by
**36,320 B AOT** (arm64 `libapp.so` sections: .text +20,512, .rodata
+15,808) and **+4,503 B web JS** (+1,849 B gzip), versus `own(Cell(0))`
with the same library. That would double row 28's +18,944 B for every app
that uses `cell()`. The change is kept as `~/Desktop/Lucia/patches/
cell_persist.patch` (extras.dart only, additive) if that trade is wanted.

Checks (work Mac, Flutter 3.50.1): lucia 863/863 VM, 821/821
`--platform chrome --wasm`, analyze clean; flutter_lucia 203/203 (docs_test
compiles the README snippets), analyze clean; lucia_lint 45/45, analyze
clean; all 9 learnability apps analyze clean and pass their tests (the old
`lucia_todo/` needed three now-unneeded imports removed: `flutter_lucia`
exports `file_storage.dart` and `lucia_test` exports `flutter_test`).
Library code is unchanged by this round (README text only).

## docs: Provider, MobX, signals, Redux rebuilt from their docs (2026-12-22, work Mac, Flutter 3.50.1)

The fill-round apps for these four were written from prior knowledge, so row 34 was never
measured for them. This round read each library's official docs, compiled every code
snippet on the pages read (as written; only imports and stub types such as `Item`/`User`
added), then rebuilt each app from the same spec (same features, keys, widget-test steps)
using the patterns those docs show. The onerule "simplest documented way" step applies:
one listening scope per screen where the docs show one. Lucia's app is unchanged.
Snippet files: `doc_snippets/lib/` (`flutter analyze lib/<file>`; the MobX files need
`build_runner`, which stops on the deliberately broken `p2_microtask.dart`, so move that
file aside first). Old app files: `*.pre_docs` (also in git at 8b64d2e).

**Docs read.**
- Provider: pub.dev README (provider 6.1.6, all of it except the 4.x->5.0 migration
  notes); docs.flutter.dev "Simple app state management" (the README points to it).
- MobX: mobx.vyuh.tech (= mobx.netlify.app) Getting Started, Examples/Todos, Guides/
  Organizing Stores, API/Observables; mobx 2.8.1 and flutter_mobx 2.5.1 READMEs.
- signals: dartsignals.dev Install, signals_flutter overview, SignalWidget, ListSignal,
  AsyncSignal, AsyncState, PersistedSignal (utilities), the Persisted Signals guide.
- Redux: redux 5.0.0 and flutter_redux 0.10.0 READMEs, redux.dart doc/basics.md and
  doc/async.md, the flutter_redux counter example the README links.
- Persistence for all four: none of these libraries has its own disk store, so the
  docs.flutter.dev cookbook "Store key-value data on disk" (shared_preferences) and the
  shared_preferences 2.5.6 README.

**Counting method for row 34.** The same as GetX/BLoC/Riverpod above: one per doc location
whose snippet does not compile, or does not behave as the prose says, plus one per
missing or contradicting guidance that a newcomer to this app runs into (BLoC got 1 for
"no widget-test examples", GetX 1 for "no get_storage testing guidance"). Deprecation
infos are not counted (the fill round did not count signals' `Watch`), and neither is
`package:flutter/material.dart`, which every library's docs use.

**Snippet log** (C = compiles and works as written; X = counted).
- Provider README: "Exposing a value" / "Reading a value" / MultiProvider / ProxyProvider
  snippets C (fragments with `...` not compiled). X1 FAQ "exception when I update it":
  the `Future.microtask(() => ...;)` snippet is a syntax error (`;` inside an arrow
  body). X2 FAQ "Do I have to use ChangeNotifier": `Example({Key key, this.child})` and
  `int _count;` are not null-safe (3 errors). X3 FAQ devtool `MyClass`
  (debugFillProperties): `MyClass({this.a, this.b})` with non-nullable fields (2 errors).
  X4 the same FAQ's "override toString" snippet: same 2 errors, and it overrides
  `toString()` of `DiagnosticableTreeMixin`, which it says you cannot use there (invalid
  override). X5 FAQ "exception inside initState": `Value value;` uninitialised, and
  `build` does not return. flutter.dev page: `CartModel`, its unit test,
  `ChangeNotifierProvider`, `MultiProvider`, `Consumer`, `Provider.of(listen: false)` C.
  X6 no widget-test guidance (README has no testing section; flutter.dev shows only a
  ChangeNotifier unit test). X7 persistence: the cookbook teaches `SharedPreferences`
  + `setMockInitialValues`; the shared_preferences README says that API "will be
  deprecated" and new users should use `SharedPreferencesAsync`/`WithCache`, and gives no
  test setup for those (they need `shared_preferences_platform_interface`'s in-memory
  store, shown only in the package's own tests). **Provider 7.**
- MobX: README and flutter_mobx README snippets C; `ObservableFuture`/`FutureStatus`
  (Observables page) C; counter store C; `flutter pub run build_runner build` works.
  X1 Getting Started `main.dart`: `textTheme.headline4` does not exist. X2 Todos
  `TodoExample`: `Provider<TodoList>(builder: (_) => TodoList())` is the old provider
  API (needs `create:`; 3 errors) and needs the provider package, which Getting Started
  does not add. X3 Todos `TodoListView`: `onChanged: (flag) => todo.done = flag` (bool?
  to bool), and that write is outside an action, which mobx 2.8's default write policy
  asserts on in debug. X4 Todos `ActionBar`: `list.filter = filter`
  (`VisibilityFilter?`). X5 no testing guidance (the stores guide only says "mocks, e.g.
  mockito"). X6 persistence: the same cookbook vs shared_preferences README conflict.
  **MobX 6.**
- signals: ListSignal, AsyncSignal (4 snippets), AsyncState (switch and `map`),
  SignalWidget C (`.watch(context)` is deprecated: info only). X1 signals_flutter page:
  installs with `flutter pub add signals_flutter` but its only snippet imports
  `package:signals/signals_flutter.dart`, which then does not resolve (the Install page
  says to add `signals`; that is what the app uses). X2 PersistedSignal page "Simple
  Usage": `PersistedBoolSignal(false, key: ..., store: ...)` does not compile (key is
  positional; 2 errors). X3 Persisted Signals guide: re-implements its own
  `PersistedSignal`/`KeyValueStore` (with deprecated `debugLabel`/`autoDispose`), not the
  built-in `PersistedSignal`/`SignalsKeyValueStore` the API page documents; it compiles,
  but it is a second, contradicting API for the same job. X4 no testing page (only "an
  in-memory store for testing"). X5 persistence: the docs' `SharedPreferencesStore` uses
  the legacy `SharedPreferences` API (same conflict). **signals 5.**
- Redux: basics.md snippets C. X1 redux README "Usage": `querySelector` is undefined (no
  `dart:html` import, and with it `querySelector(...)` is nullable). X2 flutter_redux
  README counter (the README says it "supports null-safety"): `FlutterReduxApp({Key key,
  this.store, this.title})` not null-safe (3 errors) and `textTheme.display1` does not
  exist. X3 the linked counter example: `textTheme.headline4`. X4 async.md state shape:
  `Exception error;` with an optional `this.error` (not null-safe). X5 async.md
  middleware: `.catchError((Exception error) {...})` is the wrong handler type
  (analyzer warning; throws at run time for a non-Exception error). X6 async.md "Kicking
  it all off": the comments say the second pair of prints shows the fetched todos, but
  the code never awaits, so they print the same as the first pair. X7 no testing guidance.
  X8 persistence: same cookbook vs README conflict (redux_persist, which the READMEs list,
  was last published in 2021). **Redux 8.**

**Setup errors and surprises (rows 32-33).** No compile errors while building the apps,
because each snippet was compiled on its own first; copied into an app, X1/X2 of MobX,
X1/X2 of signals and X1-X4 of Redux would have been compile errors. One runtime surprise
each, and it is the same one: the docs load the saved count asynchronously (Provider
FAQ: start async work in the model constructor; cookbook: `await
SharedPreferences.getInstance()`; signals: "loaded asynchronously on instantiation"; Redux
async.md: middleware). The restart test read 0 until it awaited the load
(`Future.delayed(Duration.zero)`, `doneCount.init()`, `pumpEventQueue()`). In the apps, a
toggle made before the load finishes is overwritten by the loaded value. The fill-round
apps avoided this by reading prefs before `runApp`, which none of these docs show
(signals' persisted guide does show `await init()` before `runApp`; that app now uses its
default store set in `main`).

**What changed in the apps.**
- provider_todo: model built like flutter.dev's `CartModel` (private list +
  `UnmodifiableListView`), counter loaded in the constructor as the README FAQ shows, and
  read/saved as the cookbook does; `setUpAll(setMockInitialValues)` as the cookbook says.
- mobx_todo: `Todo` is a store with `@observable done` (Todos example); the store lives in
  the page's `State` (Organizing Stores); one `Observer` around the screen; the sync is an
  async `@action` with status fields (mobx README), so no `ObservableFuture`, `FutureStatus`
  or `reaction`.
- signals_todo: `signals` package (Install page); `SignalStatefulWidget` (implicit
  tracking replaces the `SignalBuilder`s); `asyncSignal` rendered with `.map` (AsyncSignal
  page); `SharedPreferencesStore` copied from the PersistedSignal page and set as
  `SignalsKeyValueStore.defaultStore` in `main`, so tests use the built-in in-memory
  default and need no test setup.
- redux_todo: state, reducer and actions in the style of basics.md/async.md (a new
  `AppState(...)` listing every field in each branch, no `copyWith`; Start/Succeeded/
  Failed sync actions; load and save in middleware); store created in a `State` and
  given to `StoreProvider` (flutter_redux README); one `StoreBuilder` for the screen.
- All 9 learnability apps: `flutter analyze` no issues, tests pass (Lucia 4/4 both
  apps, BLoC 4/4, the rest 3/3).

**Recount (onerule; `tool/count_lines.py`).**

| | Lucia | GetX | BLoC | Riverpod | Provider | MobX | signals | Redux |
|---|---|---|---|---|---|---|---|---|
| 32 Setup/compile errors | 0 | 0 | 0 | 0 | 0 | 0 | 0 | 0 |
| 33 Runtime surprises | 0 | 5 | 0 | 1 | 1 (was 0) | 1 (was 0) | 1 | 1 (was 0) |
| 34 Wrong/misleading doc snippets | **0** | 9 | 4 | 6 | 7 (new) | 6 (new) | 5 (new) | 8 (new) |
| 35 Concepts (onerule) | **6** | 11 | 11 | 16 | 7 | 10 (was 13) | 11 | 7 (was 8) |
| 36 App lines | **133** | 179 | 257 | 196 | 199 (was 190) | 193 (was 191) | 180 | 287 (was 255) |
| 37 App types | **4** | 5 | 19 | 8 | 7 | 9 (was 8) | 7 | 15 (was 13) |
| 38 Test lines | **71** | 110 | 121 | 108 | 82 | 82 (was 88) | 79 (was 85) | 83 |
| 39 Persistence built in | yes | add-on | add-on | experimental | no | no | partly | no |
| 40 Packages added | **0** | 1 | 3 | 3 | 1 | 3 | 1 | 1 |

Concept lists (rule as in onerule):
- Provider 7 (unchanged): `ChangeNotifier` (+`notifyListeners`), `ChangeNotifierProvider`,
  `context.watch`, `context.read`, `SharedPreferences` (`getInt`/`setInt`),
  `SharedPreferences.getInstance`, `setMockInitialValues`.
- MobX 10: `Store` mixin + `class X = _X with _$X`, `part` + `build_runner`, `@observable`,
  `@computed`, `@action`, `ObservableList`, `Observer`, `SharedPreferences`, `getInstance`,
  `setMockInitialValues`.
- signals 11: `signal`, `listSignal`, `computed`, `asyncSignal` (+`setLoading/setValue/
  setError`), `AsyncState` (`.data`, `.map`), `SignalStatefulWidget`, `PersistedIntSignal`
  (+`init`), `SignalsKeyValueStore` (implemented), `defaultStore =` (setup),
  `SharedPreferences`, `getInstance`. Tests: nothing.
- Redux 7: `Store` (+reducer, `initialState`, `middleware:`, `dispatch`, `state`),
  `Middleware` (+`NextDispatcher`), `StoreProvider`, `StoreBuilder`, `SharedPreferences`,
  `getInstance`, `setMockInitialValues`.

Rows 41-45 are not fed by these apps: 41-44 come from `comparison/test/testability/*`
and 45 from `observe/lib/stacks/*`. Neither was rebuilt here (those Provider/MobX/signals/
Redux files are still the fill round's prior-knowledge versions). Re-checked only:
testability 48/48 pass on the work Mac; a formatted recount reproduces rows 42 (61 / GetX
76 / Provider 80 / MobX 81 / Redux 85 / BLoC 87 / signals 87 / Riverpod 97) and 43 (8 /
12 / 14 / 16 / 17 / 15 / 16 / 19); 44 unchanged; `observe/tool/count_setup.dart` gives
row 45 unchanged (Lucia 25, provider 66, mobx 67, redux 68, signals 89, bloc+crashlytics
50).

**Verdict.** Lucia still wins rows 34-38 and 40 and stays tied on 32 (all 0). Row 33 is
still a tie, but only BLoC is still at 0 with Lucia (Provider, MobX and Redux each picked up
the async-load surprise). Row 35 is still a one-concept lead, now over **two** libraries
(Provider 7 and Redux 7); the same judgement caveat as onerule applies. The closest gaps:
row 38 is 71 vs signals 79 (was 82), and row 34 is 0 vs BLoC 4. MobX dropped 3 concepts
by following its README's plain async `@action` pattern. Caveat: one reader, so which
pages count as "the docs" is a judgement. Lucia's 0 comes from `docs_test`, which compiles
every Lucia snippet; the other libraries have no such check, so the comparison is not
symmetric in how errors were found, though every counted error was confirmed with the analyzer.
