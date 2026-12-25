<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-dark.png">
    <img src="https://raw.githubusercontent.com/Manish1Pandey/Lucia/main/doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

## 0.8.5

- Formatting only: `lib/` now matches `dart format` (pub.dev static analysis).

## 0.8.4

- `ListCell.onChange` no longer reports a stale index after an observer disposed the cell's last change listener during a `removeAt` / `insert` / `remove` / `removeRange`: that change's position is dropped, so a later change made without a position (such as `removeLast` or `set`) next to equal elements gets its own index.
- Hot reload no longer recompiles an inline `Derived` formula in an instance member that reads a local variable or parameter whose value is an instance of the same class (and does not read `this`): it was compiled in instance scope, where a same-named field took the local's place. It keeps its old code until a hot restart, as documented.
- Hot reload again reloads an inline `Derived` formula in an instance member (constructor, `initState`, `build`) that reads only `this` when another closure in the same scope captures a local or parameter (an `onPressed` handler, say); only a formula whose own text reads a local or parameter keeps its old code.
- `AsyncStore.load` / `loadWithProgress` (and `AsyncCell`'s): a load that a listener replaces with a newer load while being told of the loading state no longer calls its fetch, and its `loadWithProgress` reports no longer show up as the newer load's progress.
- A `clearPersisted()` or `Lucia.clearPersisted()` that fails no longer writes an old store's or collection cell's value over a newer save of the same `persistKey` by another instance (say a new screen's store made while the delete was still running).
- `undo()` / `redo()` (on `Undo` stores and on collection cells with `undo: true`) no longer let changes made by listeners or effects during the replay, on any store, skip `Lucia.addInterceptor` interceptors, `StoreHooks.intercept` and `Lucia.actionRule`: only the replayed step itself is exempt.
- A change that a listener makes to an `Undo` store (or an undoable collection cell) while its own `undo()` / `redo()` notifies is now recorded like any other change: the state before it goes on the undo history and redo is cleared.
- Hot reload no longer recompiles an inline `Derived` formula that reads a local variable or parameter of an enclosing function: compiled in library or instance scope, a same-named top-level variable or field took its place. Such a formula keeps its old code until a hot restart, as documented.
- `FileStorage.open` / `openSync` (and the default storage, `openStorage()`, `fileStorageInAppData()`) no longer throw on a state file that is not valid UTF-8: it is kept as `<name>.corrupt` and storage starts empty, as documented (the default storage fell back to memory-only on every launch).
- A `clearPersisted()` or `Lucia.clearPersisted()` that fails no longer writes the old value back when a later clear of the same key (or of everything) succeeded, so data cleared at log-out stays cleared; while that later clear is still running, the value is written only if it fails too.
- `PagedCell.loadMore()` called from a listener or effect at the moment the first page (or a `refresh`) lands now fetches the next page (it did nothing because the cell still counted as refreshing).
- Hot reload of an inline `Derived` formula with a cast or type test whose type arguments have commas (`as Map<String, dynamic>?`, `is Map<K, V> ? a : b`), or with a function or record type in type arguments (`<Map<String, int> Function()>[]`), now picks up the edit (the body was cut at the comma).
- `AsyncStore.listenTo` / `AsyncCell.listenTo` no longer leave the stream subscription open for good (even after dispose) when a listener told of the loading state starts a load or another `listenTo`, or disposes the cell.
- A store's or a `ListCell` / `SetCell` / `MapCell`'s `clearPersisted()` whose delete fails no longer drops the save of a change made just before it: the newest value is still written instead of the older saved one staying.
- `onChange` of `ListCell`, `SetCell` and `MapCell`: when a listener changes the cell itself, the listeners after it get one change covering both (they got the nested change and then an out-of-order record, so `ListChange`s no longer replayed and `SetChange`/`MapChange` reported the nested change twice).
- A `Derived` read partway through a `batch` is notified once even when a listener earlier in the same flush opens a nested `batch` that changes its source (it was notified twice).
- `Lucia.until` / `until` on a lean cell (`LeanIntCell` and the other lean cells) now fails with `StateError` when the cell is disposed, as it does for a `Cell`, instead of never completing.
- Hot reload of an inline `Derived` formula whose arrow body has type arguments with commas (`<String, int>{...}`, `f<A, B>(...)`) now picks up the edit (the body was cut at the comma).
- `AsyncCell.set` keeps a `load` / `reload` / `loadDebounced` that one of its own listeners starts (an auto-retry on error), so the cell no longer stays in `AsyncLoading` for good; only loads started before the call are dropped.
- `QueryCell.setData`, `CachedQuery.setData` and `updateAll` called from a cancelled store run change nothing: they no longer cancel the running fetch (which left the cell loading for good).
- `ListCell.onChange` reports the right index for a change made to one `ListCell` from inside another `ListCell`'s change listener or observer (it no longer takes the other cell's `removeAt`/`insert` position).
- `CachedQuery.setData` / `QueryCell.setData` with a value equal to the cached one marks the data fresh again (it no longer stays stale and refetches), still without notifying (FR-02).
- `AsyncCell.reload` / `listenTo` on a stream whose `listen()` throws (a single-subscription stream reopened) ends in `AsyncError` and reports the error, instead of throwing and staying in loading.
- `cancelPending` on a `throttled` key keeps its throttle window open, so the next call inside the window is still ignored.
- A `Derived` read inside a `batch` whose source then changed again notifies its listeners (and `stream`) once when the batch ends, not twice (FR-20).
- A load from a `restartable`, `debounced` or restartable `action` call that a newer call of the same task replaced no longer lands, also when the state before it was loading (and not when the newer call fails before its own load); a load whose run was cancelled by disposing the store still lands as before.
- `loadWithProgress` keeps reporting progress for a load whose run was cancelled but whose result still lands (the state before it was loading).
- A `select()` reader (`Effect`, `Watch`, `Derived`) runs again when its source or selector starts throwing, so it meets the error itself instead of keeping its old value while the error goes to the writer's zone (cells, lean cells, `Derived`, stores, `Source`).
- `Lucia.clearPersisted()` on a storage that cannot clear (no `ClearableStorage`, or a `CipherStorage` over one) fails without dropping the saves scheduled for changes made just before it, so those changes are still written.
- A `PersistedAsyncStore` whose data was set, then cleared, then moved to a loading or error state in the same turn no longer writes the cleared data back.
- The `LuciaEnv.development` doc now says info and up is printed by default, and how to see each store change (`trace`).
- `Lucia.clearPersisted()`, a store's `clearPersisted()` and a collection cell's `clearPersisted()` called right after a change no longer let the save scheduled for that change write the data back (a log-out now really deletes it); changes after the clear are saved as before.
- The transition log export (`TransitionLog.toJson`) and import (`TransitionLog.fromJson`) use a store's `label` getter, so a class that overrides `label` keeps same-type stores apart.
- `FileSink` starts from zero when its log file was deleted before the first write or after `close()`, instead of rolling the new file over early.

- A cancelled `restartable` load no longer overwrites a newer state that the next run set with a plain `set` (it lands only while its loading state is still current).
- `SyncQueue.add`, `retryFailed`, `discardFailed` and `clear` called from a store run that is then cancelled still change and save the queue, instead of completing without saving the job.
- `select()` inside an `Effect`, `Watch` or `Derived` follows the source also when its read or the selector throws, so the reader runs again once the source recovers (`Source`, `Derived`, `DerivedStore`, cells and lean cells).
- `Lucia.until` / `until()` lets go of the sources its condition no longer reads, so disposing one of them no longer fails the wait.
- `DerivedStore.stream` and `addListener` hear the changes of what `create` reads also before anything read the `DerivedStore`.
- `Store.dispose` disposes every owned resource and effect, and marks the store disposed, even when one owned resource's `dispose` throws; the first error is rethrown once.
- `Family.dispose` disposes every member and forgets them all even when one member's `dispose` throws.
- `Mutation.run` no longer reports an error a second time when the action it ran already reported it.
- A const exception thrown again (`throw const Offline()`) from `update` or `runTask` is reported each time, not only the first time ever.
- A failing `Derived` under a chain of `Derived` values is reported once and computed once, not once per level of the chain.
- An `Effect` that catches a failing `Source` read and writes in its catch block runs once, instead of 100 times and a warning.
- A load whose caller run is cancelled in the same event its result arrives, while the state before was loading, now lands that result instead of staying loading for good.
- `cancelPending(key)` no longer detaches a still-running `restartable` / `debounced` body from its key, so the next call still cancels it and its late result cannot win.
- A `Derived` whose formula catches another `Derived`'s error returns its fallback on `state` / `peek` also when it has a cached value, instead of throwing.
- When a followed `Derived` fails on a change, the `Derived`s, `Effect`s and `Watch`es that read it run again, so one that catches the error shows its fallback.
- `Source` whose `read` failed: a reader that met the error hears the first working value even when a `peek` or another read takes it before `changed` fires.
- An error that passes through a task (or `update`) and then an action or `update` is reported once, not twice, to the observer, the log and the crash reporter.
- `TransitionLog.fromJson` no longer changes a live `PersistedAsyncStore` (`isFromCache` stayed false-then-true after an import).
- `TransitionLog` export marks the kind of each `PersistedAsyncStore` state (`previousAsync` / `nextAsync`), so `fromJson` rebuilds loading and error states and fresh data instead of taking exported text for data.
- `FileSink` writes to a new file right after the app deletes its log files, instead of losing lines into the deleted file until it rolls.
- `TransitionLog.fromJson` imports entries of a nullable list cell (`Cell<List<E>?>`) whose state is null.
- `WebStorage.clear()` keeps the items of another `WebStorage` whose prefix starts with this one (`'lucia:admin:'` under the default `'lucia:'`).
- A load whose caller run is cancelled while the state before it was already loading (`AsyncCell()`, or another load running) now lets its own result land instead of staying loading for good.
- `PersistedAsyncCell.load` from a cancelled run no longer changes what `reload()` repeats.
- `listenTo` clears the retry attempt of the load it drops, so `isRetrying` is false while waiting for the stream.
- `Source` whose `read` throws on a later change no longer throws into the outside source's callback: readers are told, meet the error, and hear when `read` works again.
- README: the "Part of Lucia" table lists `lucia_prime`, the one-dependency option.
- `SyncQueue.clear()` drops the retry wait of the cleared job: a job added afterwards is sent at once.
- `PagedCell.refresh()` called from a store run that is cancelled later (its screen closed) still lands, instead of leaving the feed refreshing and `loadMore()` dead.
- `AsyncCell.load` / `loadDebounced` / `listenTo` / `reload` and `AsyncStore.load` / `listenTo` called from a cancelled run no longer drop a load or stream that is running; a load whose caller run is cancelled puts back the state from before it instead of staying loading.
- `DerivedStore` whose `create` threw tells its readers when a store `create` read changes, so a `Watch` / `Effect` recovers.
- `Source` whose `read` throws is still followed: `subscribe` starts and readers hear when it works.
- `CachedQuery`: a fetch that outlasts `keepFor` no longer fails with "disposed while loading"; the cell is removed once `keepFor` runs out after the fetch.
- `ListCell` / `ItemsCell` `removeLast` / `removeAt` throw `StateError` when the cell refuses the change (time travel, cancelled run, disposed), like `QueueCell`, so a drain loop ends instead of spinning forever.
- `TransitionLog.fromJson` imports `ListCell`, `MapCell` and `Cell<List/Map>` entries (decoded JSON lists and maps are typed for the store).
- `FileSink` keeps logging after the app deletes its log files.
- `Logger`: a sink that adds or removes sinks while writing no longer throws out of `log()` or hides the line from later sinks.
- `BatchSink` retries a failed batch after `interval`, even when nothing else is logged.
- `StoreRef.resetAll` (and a family's `resetAll`) resets every instance even when one `dispose` throws, then rethrows the first error.
- `PersistedAsyncStore.isFromCache` is false once fresh data arrived, even when it equals the cached value.
- `Lucia.logger` docs: the development default prints `info` and up, not every store change.
- `once()` whose condition is already true at creation runs its action once, also when the action changes a store it reads (it ran up to 101 times).
- An `Effect` that catches a failing `Derived` and records the error (writes a store in its `catch`) runs once, not 101 times.
- A `Watch`, `Effect` or `Derived` that starts following a `Derived` while a deeper `Derived` throws now hears the recovery.
- Hot reload: a reload that fixes the formula of a followed `Derived` in its error state re-runs its `Effect`s and `Derived` chains.
- `Undo`: an `undo()` / `redo()` step used up without a state change updates a `Watch` / `Effect` reading `canUndo` / `canRedo`.
- `ListCell` (and other undoable collection cells): `undo()` / `redo()` during time travel no longer throw or corrupt the undo history; `debugReplaceState` with other contents clears the stale history.
- The same `String`, number or `bool` error thrown again by a later action is reported again to the observer, logger and crash reporter.
- `clearHistory()` on an undoable collection cell updates a `Watch` / `Derived` reading `canUndo` / `canRedo`.
- A persisted collection cell changed in the same turn as `TransitionLog.jumpTo` saves its live contents, not the time-travelled ones.
- `ListCell.first =` / `last =` on an empty list throw `StateError` like `List`.
- `ListCell.onChange` reports the index the call used (`removeAt(i)` is a remove at `i`), also next to equal elements.
- A persisted map whose top level has a `$lucia` entry is saved wrapped and restores correctly.
- `Mutation.runOptimistic` rolls back even when the mutation is disposed while the action runs.
- `SyncQueue`: a failed storage write while draining is reported, not left as an uncaught error.
- `SyncQueue` no longer re-sends the same job forever when it was started from a store run that is later cancelled.
- `SyncQueue.add` keeps the retry backoff of a failing job; only `flush()` skips the wait.
- `Linked` whose compute throws in the constructor no longer leaves a live subscription behind.
- `QueueCell.removeFirst`/`removeLast` throw a `StateError` when the change is refused (disposed cell, cancelled run), so drain loops end.
- `TimedReaction.cancel()` and `Store.cancelPending` keep a throttle's window open, so it still runs at most once per `wait`.
- `QueueCell.toString` doc shows the real `{a, b}` format.
- A `Derived` whose compute threw computes again (and throws again) on the next read instead of returning its old cached value; Derived values chained after it update too.
- `Undo.clearHistory()` on a store updates a `Watch` / `Effect` / `Derived` reading `canUndo` / `canRedo` (state listeners are not called).
- An `Effect` whose run changes a store it read (directly or through a `Derived`) runs again until what it read is stable (FR-19), with a cap of 100 reruns and a warning.
- An `Effect`, `Watch` or `Derived` that catches a `Derived`'s error is no longer ended by the error being thrown again when it subscribes; `addListener` on a `Derived` in its error state no longer throws.
- A listener added to a `Derived` in its error state hears the first recovery.
- `once()` whose action throws no longer runs the action again on each later change.
- Debug hot reload: overlapping reloads no longer swap one inline `Derived` formula into another; the reload keeps no `Derived` alive after it ends; a formula that now throws reruns tracking readers (`Effect`, chained `Derived`, `Watch`).

## 0.8.3

- README: a "Fastest counter" section on when to pick `Cell` or
  `LeanIntCell`, with release-build numbers.

## 0.8.2

- The README shows the tricolor Lucia mask.

## 0.8.1

- The logo in the README shows on pub.dev.
- Code formatted with the current Dart formatter; no behaviour change.

## 0.8.0

First public release. Versions 0.1 to 0.7 were internal; their features are
listed below.

- Hot reload now updates inline `Derived(() => ...)` formulas, state
  kept (debug builds only). The Dart VM keeps running a closure's old
  code after a reload, so Lucia finds the edited function literal in the
  reloaded source, has the VM compile it in the same scope (its library,
  or the object it reads as `this`) through the app's own VM service
  connection, and gives the `Derived` the new code. Formulas that read
  local variables of an enclosing function still need a hot restart.
  Release and profile builds contain none of it (it runs inside an
  `assert`).
- Faster `ListCell` in release builds: the cell keeps its list in its own
  typed field, so ahead-of-time code inlines `add`, `length` and the other
  list members instead of calling them through the dispatch table with a
  runtime element-type check. List append on a Redmi K20 Pro (paired
  run): 23.5 ns median, Provider's hand-written list 26.9 ns.
  `ListCell.persisted` and `ListCell.undoable` are now factory
  constructors (same parameters; `ListCell` is a final class, so nothing
  outside can extend it).
- New `StoreFields` extension: inside a store, `cell(v)`, `mutation<T>()`
  and `persistedCell(key, v, ...)` make a field and own it in one step
  (`late final filter = cell(Filter.all);` is `own(Cell(Filter.all))`).
  Additive: extension members, so a store member with the same name still
  wins and existing stores compile unchanged. `own` stays for every other
  helper.
- Faster `Cell` / `Store` changes on the web (no API or behaviour change):
  on dart2js the shared change clock is a plain global bumped only for a
  store some tracker has read (as on dart2wasm), the same-value test for
  numbers is a `typeof` check instead of `Math.floor`, and a follower's
  error handling is out of line. JS change one / change all in a Flutter
  web build: about 10-11 -> 7 ns per set.
- `ListCell`'s `fold`, `reduce`, `every`, `any`, `firstWhere`,
  `lastWhere`, `singleWhere` and `indexWhere` subscribe once instead of
  once per element (same results and errors; a tracked `fold` over 170
  items about 2,440 -> 540 ns on the VM).
- Lean cells' `set(v)` no longer returns its argument internally (a block
  body instead of `=> value = next`; same API and behaviour). On
  dart2wasm a caller that passed the result on (`void f() => cell.set(v)`)
  boxed it, one allocation per set: wasm change all over 10,000
  `LeanIntCell`s about 7.6-8.0 -> 6.1-6.5 ns per set. VM/AOT code and app
  size unchanged.
- dart2wasm: a `Cell<int>` is made as its own private class, so reading
  it (`state`, `peek`, `value`) returns the unboxed int with no type check
  and no box stored back into the cell (same behaviour; `luciaShownType`
  still shows `Cell<int>`). wasm change one about 10.3 -> 5.3 ns per set.
- dart2wasm: an int `set` on a `Cell` no longer loads the boxed old value
  (it was computed as a `select` on every change), and a cell no tracker
  has read skips the version bump and the change clock (only trackers
  compare versions, and a tracker flags a source before it records one).
  wasm change all about 7.9 -> 7.7 ns per set, change one 5.4 -> 5.2.
- dart2wasm: a `Cell` keeps its "int slot is newer than the boxed value"
  mark as a flag bit in the existing flags/version field instead of a
  field of its own, so every wasm `Cell` object is one field smaller and
  an int `set` reads one field less (same API and behaviour). wasm change
  all over 10,000 `Cell<int>`s about 7.5-7.8 -> 6.9-7.3 ns per set; VM
  AOT code and APK byte-identical, web JS unchanged (+1 B gzip), wasm
  +38 B.
- dart2js: a store no tracker has read skips its version bump on a change,
  as it already skipped the change clock (one field store less per set;
  about 0.1 ns, +4 B gzip).
- `ListCell.add` moves the shared change clock only for a list some
  tracker has read, on every platform (the tracker flag is now set on the
  VM too; +16 B AOT in an app with `Watch`).
- Debug builds: the two assert helpers on every change and every
  untracked read (`debugChangeHook`, `debugUntrackedReadHook` checks) are
  inlined, so a debug-mode change or read no longer makes a call while no
  hook is set. Release code unchanged.

New in 0.8:

- Lean cells (additive, opt-in): `LeanIntCell`, `LeanDoubleCell`,
  `LeanBoolCell`, `LeanStringCell` and `LeanCell<T>`, holders for one
  value that are not stores. Reads inside `Watch`, `React`, `Derived`
  and `Effect` subscribe; `select`, `batch`, the same-value skip (FR-02),
  listener error isolation and dispose work as for `Cell`. They leave out
  labels, DevTools, observer and log reports, interceptors, action rules,
  time travel, undo, persistence and custom `equals`. The non-generic
  ones keep the value unboxed in a 32-byte object, so they are cheaper
  to create and to change than a hand-written `ChangeNotifier`.
  `alwaysNotify: true` makes every set notify, also with the same value.
  `Cell`, `Store` and the collection cells are unchanged.
- `IntListCell` (additive): a `ListCell<int>`, still a real `List<int>`,
  whose `add`, `[]`, `[]=` and `length` skip the generic element check
  and null test (about 6% faster appends in AOT code, the same as a
  hand-written `List<int>` field). `ListCell` itself is unchanged.
- `ItemsCell<E>` (additive, opt-in): a list held in a store that is not
  itself a `List`, for smaller web builds. Same change rules as
  `ListCell` (one change per mutating call, no notification when nothing
  changes, tracked reads, batch, transitions, time travel, interceptors,
  listener error isolation); `state` is a read-only copy made once per
  change instead of a live view. A small Flutter web app using it in
  place of `ListCell` has a `main.dart.js` about 3.5 KB smaller, because
  dart2js keeps every `List` member some `List` call could reach.
  `ListCell` is unchanged and stays a real `List`.
- Smaller wasm heap for apps that use `Cell` (dart2wasm only): the
  wasm-only cell class no longer overrides `runtimeType`. That override
  made dart2wasm reserve a dispatch-table row as wide as every class in
  the app, about 35-45 KB of heap in a small Flutter app. Behaviour note,
  dart2wasm only: `Cell(0).runtimeType == Cell<int>` is now false (it
  names the private wasm class); `is Cell<int>` is still true, and
  names, logs, messages and DevTools still show `Cell<int>`. The VM and
  dart2js are unchanged.
- Smaller web builds of plain Dart apps (dart2js, dart2wasm): the
  DevTools service extensions are no longer linked there (those builds
  have no VM service; debug web builds use dartdevc and keep them), and a
  minified dart2js build no longer links the stack-trace parser that
  reads method names (its frames carry no names). Flutter builds were
  already free of both in release mode. No API or behaviour change.
- Timing control of reactive work (additive). `Timing.debounce` (with
  `leading`, `trailing` and `maxWait`) and `Timing.throttle` (with
  `leading` and `trailing`). `timedReaction` / `Store.listenTimed` follow
  a value with a timing and an optional `equals`, and return a
  `TimedReaction` that can `flush` (run the waiting change now) or
  `cancel` (drop it). `Store.runTask` runs async work per key (any value
  with `==`, so `(load, id)` gives one lane per item) under a
  `Concurrency` policy (restartable by default, droppable, sequential,
  concurrent), optionally timed; superseded calls complete without
  running and the state of an idle key is dropped. `Store.flushPending`,
  `Store.cancelPending` and `Store.isPending` act on the waiting call of
  `runTask` and of `debounced`. `onRunCancel` and `inCancelledRun` are
  now exported from `lucia.dart`, so app code can abort a superseded
  request. An app that uses none of this compiles none of it.
- Saving needs no setup. While `Lucia.storage` is not set, the first
  saved value read opens the default storage (what `openStorage()` gives:
  a file in the app's data folder, `localStorage` on the web) and keeps it
  in `Lucia.storage`; inside a test (`test`, `testWidgets`, `storeTest`,
  and anything under `flutter test`) each test gets its own empty
  in-memory storage instead. Before, this threw a `StateError`. A storage
  you set always wins; setting a different one after the default was
  opened throws a `StateError` (values would be split over two storages).
- A new instance reading a key whose change is not saved yet (it waits
  for its microtask) saves that change first, so it reads the new value at
  once (`Persist`, `PersistedCell`, persisted collection cells).
- `Mutation.error`: what the last run threw, or null. With `isRunning` and
  `isIdle`, a button shows every state without the `Async` classes.
- `FileStorage.openSync`.
- `action(...)` costs about a fifth of what it did: the zone that carries
  the action name to every change (also after `await`) is kept per name and
  reused instead of forked on every call (actions without `data`). Names,
  data, nesting, task runs and the strict action rule behave as before.
- `openStorage()` with no `directory` opens `FileStorage` in the app's own
  data folder (the folder `lucia_paths`' `appDataDirectory()` gives),
  found in Dart alone: no plugin and no binding setup. Before, it threw an
  `ArgumentError` outside the browser.

- No dependencies: `@protected` is Lucia's own annotation
  (`package:lucia/annotations.dart`, enforced by `lucia_lint`'s
  `lucia_protected_member`), not `package:meta`'s. Not exported from
  `lucia.dart`, so it never clashes with Flutter's `protected`.
- Method names (transitions, logs, strict-action messages) are read in web
  builds too: dartdevc, dart2js and dart2wasm, in Chrome / Edge, Safari and
  Firefox. Minified release web builds
  carry no names; the strict-action message then asks for
  `action('name', ...)`.
- `ListCell`, `SetCell` and `MapCell`: collections that are also stores and
  change in place (no copy per change). Reading inside `Watch`, `Derived` or
  `React` subscribes; each mutating call is one change.
- `StoreRef.family` (one store per key) and `autoDispose` for `StoreRef`.
- Strict actions (optional): `ActionRule.required` reports changes made
  outside `action(...)`.
- `AsyncCell<T>`: async data without writing a store class.
- `RetryPolicy(when: ...)`: retry only the failures it accepts.
- DevTools costs no memory per store: the panel finds stores on the heap
  through the VM service (stores made before it connected included)
  instead of the app keeping a weak reference to each store. Stores take an
  optional `label`, shown in the panel. A `Cell` changed from app code is
  logged as `set` / `update` instead of `<unknown>`.

Included from earlier versions:

- `Store<S>` with `set` / `update`, equal states skipped, every change
  recorded with the method name (`Lucia.captureMethodNames`).
- `Cell` and `.cell` / `value` for single values; plain controller classes.
- `AsyncStore<T>` and `Async<T>` (`loading`, `data`, `error`, `empty` via
  `when`), `Mutation<T>`, `RetryPolicy`.
- Task helpers: `restartable`, `droppable`, `sequential`, `debounced`,
  `throttled`; pending work cancelled on dispose.
- `Derived`, `effect` / `Effect`, `once`, `onReady`, `batch`, `Family`.
- `Persist` (with `FileStorage`), `Undo` (undo / redo with a history limit).
- `LuciaObserver` with `onCreate` / `onDispose`, `MultiObserver`.
- Named actions: `action(name, body, data:)`, recorded in debug and release.
- `StoreRef`: a store reference that never throws "not found".
- `TransitionLog`: ring buffer, JSON export and time travel; DevTools panel.
- `@protected` change methods, so changes happen only inside the store.
- App-wide services: `Lucia.env`, `Lucia.logger` (with `FileSink`),
  `Lucia.analytics`, `Lucia.crashes`.
- Pure Dart: works in Flutter (through `flutter_lucia`), servers and CLIs.
