<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia: fresh review (2026-12-19)

Read-only review of the code and docs as they stand. Each finding is ranked
**high / medium / low**. Bugs marked **[proved]** were reproduced by a test in
`~/Desktop/Lucia/e2e/fresh_repro/test/` run on the second Mac; the others come
from reading the code, and are listed only when the code path is clear.

`dart analyze packages/lucia packages/flutter_lucia`: no issues.

---

## A. Real bugs

### A1. high: `SyncQueue.clear()` while a job is in flight brings the job back **[proved]**
`packages/lucia/lib/src/data/sync_queue.dart:237-279` (`_drain`).
`_drain` keeps `job` in a local variable while `await sequential(...)` runs the
handler. If `clear()` runs in that window (logout is the usual case) and the
handler then **fails**, line 271 does `set([failedJob, ...rest])` and puts the
cleared job back at the head of the queue (or into `failed` at line 266). It is
then retried, possibly under the next user's session.
Fix: after the await, if `state` no longer holds `job.id`, drop the result
(`if (!state.any((j) => j.id == job.id)) continue;`).

### A2. high: two `FileStorage` objects on one file erase each other's data **[proved]**
`packages/lucia/lib/file_storage.dart:95-111`. Each `FileStorage` keeps its own
`_data` map and rewrites the **whole** file from it. Opening the same folder
twice gives two maps; the last writer wins and the other's keys disappear from
disk.
This is easy to hit now that a default storage exists:
- the default storage (`FileStorage.openSync(appDataFolder())`, opened lazily by
  `persist.dart:312`) and
- `await openStorage()` / `FileStorage.open(dir)` passed to `SyncQueue(storage:)`
  (it is a required parameter and `Lucia.storage` stays `null` until the
  default is opened, so a developer has no way to reach the default object),

both point at `lucia_state.json` in the same folder. Result: saved settings or
queued jobs are lost on the next start.
Fix: cache open `FileStorage` objects per absolute path (`open` and `openSync`
return the existing one). Also give `SyncQueue` a default of the current
storage, so nobody needs to open a second one.

### A3. medium: `React` keeps following the old store after its `watch` changes **[proved]**
`packages/flutter_lucia/lib/src/watch.dart:184-215` (`_ReactState`). The
tracker subscribes once in `didChangeDependencies` and again only in
`_onStale`. There is no `didUpdateWidget`. When the parent rebuilds `React` with
a `watch` that reads another store (another id, another family member), the
new store's changes are ignored until the **old** store changes once. Riverpod's
`ref.listen` and BLoC's `BlocListener` both switch at once.
Fix: in `didUpdateWidget`, re-track `widget.watch` (keep `_value`, do not fire
`then`).

### A4. medium: the guide's `PagedCell` example never shows "Retry" **[proved]**
`doc/guide.md:1257-1275`. `moreError` and `hasMore` are read inside
`ListView.builder`'s `itemBuilder`. Item builders run later, during layout,
outside the `Watch`'s tracking. When a later page fails, only `_more` (a
`Mutation`) changes, so nothing rebuilds: the last row says "Loading..."
forever. `loadMoreNear` also stops calling `loadMore` once `moreError != null`,
so the list is stuck. Same for `loadingMore`.
Fix (doc): read `posts.moreError`, `posts.hasMore` and `posts.loadingMore` in the
`Watch` builder, before `ListView.builder`, and use the locals in
`itemBuilder`. Better: say in the `PagedCell` docs that item builders are not
tracked.

### A5. low: `PagedCell.refresh()` during `loadMore()` makes the next `loadMore()` do nothing **[proved]**
`packages/lucia/lib/src/data/paged.dart:86-131`. `refresh()` calls
`_more.reset()`, which sets the `Mutation` to idle but does not end its
`droppable` run. The next `loadMore()` passes the `isRunning` check, calls
`_more.run`, and `droppable` returns the **old** running future: no page is
fetched. When the old fetch ends it is discarded (generation check), so nothing
is appended. It recovers on a later call. Fix: track the generation in
`loadMore`'s guard (or cancel the run via a `restartable` key) instead of
relying on `reset()`.

### A6. low: a failing default storage breaks every saved store's `state` getter
`packages/lucia/lib/src/core/persist.dart:174-176` and `:312-325`.
`_restore()` sets `_restored = true`, then reads `_storage`. `_defaultStorage()`
only catches `UnsupportedError`; `FileStorage.openSync` can throw
`FileSystemException` (read-only folder, file with bad UTF-8). The exception
leaves the `state`/`peek` getter, so a `Watch` that reads the store shows a red
error screen, and the default is tried again on every read. Fix: catch
everything in `_defaultStorage`, report it once through the observer, and use a
`MemoryStorage` for the run.

### A7. low: default storage of a `dart run script.dart` program is shared by every such program
`packages/lucia/lib/src/storage/app_folder_io.dart:53-62`. On macOS and Linux
the folder name comes from `Platform.resolvedExecutable`. For `dart run x.dart`
that is the `dart` binary, so every Lucia command-line tool shares
`~/Library/Application Support/dart/lucia_state.json` (or `~/.local/share/dart`).
Keys collide silently. Fix: throw `UnsupportedError` (asking for `directory:`)
when the executable is `dart`, or use the script name.

### A8. low: on the web, `FileStorage.open` does not see data saved by the default storage
`packages/flutter_lucia/lib/no_storage.dart:22-28` uses the prefix
`lucia:lucia_state.json:`. The default storage (`default_storage_web.dart`,
`WebStorage()`) and `openStorage()` use `lucia:`. On native, all three open the
same file. An app that relied on the default and later adds the "one startup
line that runs everywhere" (`Lucia.storage = await FileStorage.open(dir)`,
guide §7 Web storage) loses its saved web state. Fix: make the stand-in use
`lucia:` when `fileName` is the default.

### A9. low: task helpers rethrow, and an un-awaited call becomes an unhandled error
`packages/lucia/lib/src/core/store.dart:719-729` (`_execute` rethrows after
reporting). `onTap: store.submit` with `submit() => droppable(submit, ...)`
(guide §4) reports the error to the observer **and** raises an uncaught async
error (red console text in the app; a failed `testWidgets`). This is
reasonable, but guide §4 does not say it. `Mutation.run` and `load` do not
rethrow, so the rules differ between helpers. Say it in §4, or return a future
that does not fail.

### Private-name scan (the `_version` class of bug)
I listed every private member declared in each class, mixin and extension of
the core `part` library (`lib/src/core.dart` + 24 parts) and compared it with
the members of every supertype, every mixin it applies, every extension on a
related type, and every top-level private name. Script:
`/private/tmp/claude-502/s/987936340861/scratchpad/fresh/scan4.py`.

- **No accidental shadowing left.** Every same-name pair is a deliberate
  override of a method or getter: `_ensureFresh`, `_onFirstListener` and
  `_onNoListeners` in `Derived`, `Source`, `_AtomNode` and `_StoreCore`;
  `_assign`, `_sameContents`, `_snapshot` and `_view` (abstract in `_InPlace`);
  `_saved`, `_replaceForTest` and `_travelTo` in `_InPlace`, `_IntCell` and
  `_CollectionExtras`; `_persistable` in `PersistedAsyncStore`;
  `_ownerVersion` (an interface getter).
- No field shadows a base field. No extension member (`_StoreHooking._vet`,
  `_forceNotify`, ...) is hidden by a class member. No top-level private
  function has the same name as a member, so no unqualified call inside a
  class picks the wrong one.
- `lib/src/data/*.dart` are separate libraries, so their privates
  (`QueryCell._active`, `_stale`, ...) cannot clash with core's.
- **Risk that remains:** the shadowing stays possible and nothing guards
  against it. Suggest a test that runs this scan (or an analyzer plugin rule
  that flags a private **field** in a subclass whose name matches a base
  member).

---

## B. Beginner path (doc/start.md, README, guide reading order)

### B1. medium: no step says how to get Lucia onto the computer
`start.md` sends the reader to the guide's "Before Lucia is on pub.dev". That
section (guide:41-66) assumes a `../lucia` folder "side by side" but never
says where it comes from (no clone URL, no `git clone` command). The `git:`
alternative gives no example (`url:` + `path:`). A first-timer stops here.

### B2. medium: the "read in order" path walks into Advanced text that holds beginner content
The guide says to read §§1, 2, 3, 7, 9 and 11 and to skip anything marked
*Advanced*. In §7, the `Undo` paragraph and example (guide:1830-1839) and the
"tests use memory" paragraph (1826-1828) sit **under** the "Encrypted storage"
heading, which is marked *Advanced*. A reader who follows the rule never
learns `with Undo<T>`, which the README cheat sheet lists as a core feature.
Move them up under the `## 7` heading.

### B3. medium: the imports contradict "one import is enough"
The guide (guide:31-35) says app files need only `flutter_lucia`, and
`start.md` adds only `flutter_lucia` to `pubspec.yaml`. But `start.md` Step 1
and the snippets in guide §§1, 4, 5, 7 and 9 import `package:lucia/lucia.dart`,
which the project does not list. In a `flutter create` project the
`depend_on_referenced_packages` lint flags that line in the reader's very first
file. §9 imports both `lucia` and `testing.dart` (redundant). Either tell
readers to add `lucia` too, or use `flutter_lucia` in every Flutter snippet
(keep `lucia` only for "pure Dart" examples, and label them).

### B4. medium: rules taught in §1 are broken by later examples
§1 says: wrap every helper a store keeps in a field in `own(...)` (guide:133-149).
Then §3 `CheckoutStore` has `final payment = Mutation<void>()`
(guide:796, 825), §5 has `late final total = Derived(...)` (1407), and §11 has
`remaining`/`visible` (2275-2283), all without `own`. A beginner cannot tell
whether `own` matters. Either use `own` everywhere or say when it is not
needed (a `Derived` stops following when nobody reads it; a `Mutation` with no
timers holds nothing).

### B5. low: `.state` versus `.value`
Section 2 says "`Watch` draws itself again only when a `.state` it read
changes" (guide:244), right after §1 taught cells with `.value`. The no-reads
warning in `watch_widget.dart:136-140` tells the reader to write
`Text('${cell.state}')`, while `start.md` and the troubleshooting text use
`cell.value`. Use one word for cells everywhere (`.value`) and say once that
`.value` is `.state` for a cell. "Nothing else makes it draw again" is also
not true: an `InheritedWidget` read (`MediaQuery.of`) and the parent's
rebuilds do too.

### B6. low: the README hero snippet uses an API the guide marks Advanced
README's first code block uses `Scope.watch(...)` and `Text('Clicks: ${c.count}')`
(a cell turned into text without `.value`). The guide marks `Scope.watch`
*Advanced* (guide:377), and `start.md` teaches `Watch` + `.value`. The first
code a visitor sees should be the code `start.md` teaches.

### B7. low: smaller doc slips on the beginner path
- guide:77-79 says the editor shows an "error" for `set` outside the store.
  `invalid_use_of_protected_member` is a warning; the code still runs.
- guide:712 says "All three hold an `Async<T>`" under a table of **five** tools.
- guide:853-887: the `AsyncCell` search example uses a made-up
  `EditableTextHolder` that draws a `SizedBox`. Copied as-is, it shows no text
  field. Use `EditableText` with a `TextCell` (as §11 does), or say it is a
  stand-in.
- guide:242: `Scope.read()` with no type argument works only by type
  inference from the constructor parameter. Say so once; `final x =
  Scope.read();` or `context.of()` without `<T>` infers `Object` and returns
  the **first** store in the scope without any error
  (`scope.dart:36-38`, `provides<Object>()` matches every factory).
- guide:387-389 and README: "`onReady` runs after the first frame". That is true
  only for stores a `Scope` creates. `StoreRef` app-wide instances get it in a
  microtask (`store_ref.dart` `_afterCreate`). Stores passed with
  `Scope.value`, or made inside another store, never get it.
- README packages table still presents `lucia_test` as the test package. The
  guide and the `flutter_lucia` README say the helpers are in
  `flutter_lucia/testing.dart` and `lucia_test` exists only for older tests.

---

## C. API surface

### C1. medium: the public surface is large, and many tasks have several APIs with no "pick this one" guidance
`lucia.dart` exports about 90 names and `flutter_lucia.dart` about 35 more, on
top of extensions. Provider is around 10; Riverpod's core is around 40.
Groups where a beginner meets two to five ways to do one thing:

| Task | APIs |
|---|---|
| read a value | `.state`, `.value` (cells), `peek`, `select`, `'$cell'` |
| get a store | `context.of<T>()`, `StoreRef.of(context)`, `ref.read()`, `ref.instance`, `Scope.read()`, `Family[key]`, `StoreRef.family` |
| rebuild | `Watch`, `Watch.child`, `WatchWidget`, `WatchStatefulWidget`, `Scope.watch`, `WatchWhen`, `listenable.watch`, `WatchPaint`, `ValueListenableWatch`, `ListenableWatch` |
| react | `effect`, `once`, `listen`, `reaction`, `React`, `StoreHooks.onChange`, `onAction` |
| async | `AsyncStore`, `AsyncCell`, `AsyncDerived`, `CachedQuery`/`QueryCell`, `PagedCell`, `PersistedAsyncStore`, `PersistedAsyncCell`, `Mutation` |
| save | `Persist`, `PersistedCell`, `ListCell.persisted`, `PersistedAsyncStore`, `PersistedAsyncCell`, `Restore` |
| streams | `subscribe`, `listenTo`, `AsyncCell.stream`, `ReadableStream` |
| state primitives | `Cell`, `Source`, `Atom`, `Linked`, `DerivedStore`, `QueueCell` |

The guide's table in §3 ("Which async tool?") is the right pattern. The other
groups need the same one-line "use X unless Y" table. `migrate_from_*` docs
help here, but only for people coming from one rival.

### C2. low: today's new features stay out of the beginner path in the guide, but not in the reference
`CachedQuery`, `PagedCell`, `SyncQueue` and `runOptimistic` are all marked
*Advanced* in guide §3. But they all come from the one `lucia.dart` import, so
IDE completion shows them to beginners next to `Cell`. Consider a separate
`package:lucia/data.dart` (they already live in their own libraries) so the
default import stays small.

### C3. low: `SyncQueue(storage:)` is required, while everything else uses the default storage
Every other saving API now works with no setup. `SyncQueue` alone needs a
`LuciaStorage`, and `Lucia.storage` is `null` until the default is opened
lazily. The guide example takes it as a function parameter and never says where
it comes from. See A2 for the data loss this leads to. Default it to the
current storage.

### C4. low: error messages that do not say what to do
- `scope.dart:445` "circular dependency while creating $T." names neither the
  chain nor the fix.
- `scope.dart:646` "the Scope this widget is linked to is not alive (yet)."
  gives no next step (build `Scope.linked` only while `link.isAttached`).
- `derived.dart` "Derived<$T> reads itself while computing." could add "a
  Derived cannot read its own value; read the sources instead".

### C5. low: two "is this a test run?" flags
`lib/src/core/run_env_io.dart:4` `isFlutterTestRun` and
`lib/src/storage/default_storage_io.dart:10` `runningFlutterTest` read the same
environment variable. Keep one.

---

## D. Docs that the code does not match

| Where | Says | Code |
|---|---|---|
| SPEC.md:200 (FR-26) | storage is "set once via `Lucia.storage = ...`" | a default storage opens by itself (persist.dart:312) |
| doc/cookbook.md:194 | "Set `Lucia.storage` once at startup" | not needed any more |
| doc/migrate_from_getx.md:34 | `GetStorage` maps to `openStorage()` + `Persist` | `Persist` alone is enough |
| guide.md:1707 | "Saved cells restore when they are made, so set `Lucia.storage` first" | true only if you choose your own storage; with the default, nothing to set |
| guide.md:244 | `Watch` rebuilds "only when a `.state` it read changes" | also on `.value`, `select`, `listenable.watch`, InheritedWidget reads |
| guide.md:387 | `onReady` "after the first frame" | `StoreRef` instances: a microtask; `Scope.value`: never (B7) |
| guide.md:1746 | `FileStorage.open` on the web is the same as the default | different `localStorage` prefix (A8) |
| guide.md:1257 | `PagedCell` example | shows "Loading..." forever after a failed page (A4) |
| README packages table | `lucia_test` is the test package | helpers moved to `flutter_lucia/testing.dart` |

Checked and correct: tests use a per-test `MemoryStorage` with no setup. This
works for `test`, `testWidgets` and `storeTest`, also with a plain
`flutter_test` import, as `start.md` Step 4 does (`persist.dart:288-300`, zone
key `#test.invoker`). Also correct: `Lucia.storage` set after the default
opened throws (`observer.dart:470-480`); `Mutation.run` and `load` do not
rethrow; `Scope.override` is test-only and compiled away in release.

---

## E. Repro results (second Mac)

Run: `run.sh lucia-e2e/fresh_repro flutter test` (log in
`~/Desktop/Lucia/tools/remote/results/20261219-185952_lucia-e2e_fresh_repro_84088/output.log`).
Each test asserts the correct behaviour, so a failing test proves the bug.

| Test | Result | What it printed |
|---|---|---|
| R1 `SyncQueue.clear()` then the in-flight job fails | FAIL (bug) | `waiting=[SyncJob(job, 1, attempts: 1)]` after `clear()` |
| R2 `React` with a new `watch` | FAIL (bug) | `fired after b changed: []` |
| R3 guide `PagedCell` example, page 2 fails | FAIL (bug) | `moreError=Bad state: offline retry=0 loading=1` |
| R4 `refresh()` during `loadMore()`, then `loadMore()` | FAIL (bug): the second `loadMore()` returned the old, still-hanging run and timed out after 30 s instead of fetching page 2 | |
| R5 un-awaited `droppable` error | not conclusive (my test waited on a fake timer inside `testWidgets` and hung); A9 rests on reading `store.dart:719-729` | the error was reported (`ERROR [_Submit] submit failed`) |
| R6 two `FileStorage` objects on one folder | FAIL (bug) | `settings=null queue=[job]`: the first object's key was erased |

Repro sources: `~/Desktop/Lucia/e2e/fresh_repro/test/repro_test.dart` and
`two_storages_test.dart`. Fix R5's test with `tester.pump()` instead of
`Future.delayed` if you want it.
