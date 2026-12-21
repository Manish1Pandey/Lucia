## 0.8.0

First public release. Versions 0.1 to 0.7 were internal; their features are
listed below.

New in 0.8:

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
