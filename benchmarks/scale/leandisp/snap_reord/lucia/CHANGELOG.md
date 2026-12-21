## 0.8.0

First public release. Versions 0.1 to 0.7 were internal; their features are
listed below.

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
