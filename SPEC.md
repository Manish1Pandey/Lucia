<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia — Functional Spec (v0.1, built 2026-12-18)

Working name: **Lucia** (package name `lucia`, free on pub.dev). A Flutter state-management package.
Goal: keep what BLoC does well (predictable, traceable, testable) and remove its ceremony;
be as quick to write as GetX, but without global magic.

---

## 1. What it does, in plain words

A developer writes a plain Dart class (a **Store**) that holds a piece of app state and the
methods that change it. Widgets read from the store and rebuild only when the part they read
changes. Every change is recorded with the name of the method that caused it, so you can log,
replay, and test it, just like BLoC's transitions, but with no event classes and no state classes.

```dart
class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);          // recorded as "increment: 0 -> 1"
}

// UI
Watch((c) => Text('${c.of<CounterStore>().state}'));
```

## 2. Who touches it

| Actor | Does |
|---|---|
| App developer | Writes stores, puts them in a `Scope`, reads them in widgets |
| Test author | Drives a store and checks the list of state changes |
| Observer (logger / DevTools) | Receives every change and error app-wide |

## 3. Can do / Cannot do

| Lucia CAN | Lucia CANNOT (by design) |
|---|---|
| Hold state in a plain class, change it with plain methods | Need event classes, state classes, or code generation |
| Rebuild only widgets whose selected slice changed | Rebuild a whole subtree when one field changes |
| Handle async work with built-in loading / data / error states | Leave loading/error handling to boilerplate |
| Derive values from other stores, auto-updated | Hold global singletons reachable from anywhere (no `Get.find`) |
| Run side effects (snackbar, navigation) on state change | Do routing, dialogs, HTTP, or translations (not a framework) |
| Control concurrent calls: drop / restart / queue | Survive app restarts (no persistence in core) |
| Log every change with the method name that caused it | Work without `BuildContext` in widgets |
| Dispose stores automatically when their scope leaves the tree | Leak a store after its screen is gone |
| Be tested without Flutter widgets | Need mocks of the package itself to test |

## 4. Functional requirements

Each has an acceptance check that will become an automated test.

### Store
- **FR-01 Plain store.** `Store<S>` holds one state value; `set(S)` and `update(S Function(S))` change it.
  *Accept:* calling `set` changes `state` and notifies listeners once.
- **FR-02 Skip equal states.** Setting a value `==` to the current one does nothing.
  *Accept:* `set(state)` triggers zero notifications, including on the first call.
- **FR-03 Named transitions.** Every change records `{method, previous, next, time}`; the method name is captured automatically, no strings by hand.
  *Accept:* after `increment()`, the observer receives `method == 'increment'`.
- **FR-04 Errors captured.** An exception thrown inside `update`, a task (FR-06) or `load` is reported to the observer with the method name and rethrown (`load` turns it into `AsyncError` instead). An exception thrown directly in a plain method body is not intercepted: Dart cannot wrap arbitrary methods without codegen (NFR-01).
  *Accept:* observer receives the error; state is unchanged.

### Async
- **FR-05 Async state.** `AsyncStore<T>` exposes `Async<T>`: `loading`, `data(T)`, `error(e, st)`, with the previous data kept while reloading.
  *Accept:* `load(fetch)` emits loading → data; on failure loading → error, and `previousData` is still readable.
- **FR-06 Concurrency per method.** A method wraps its body in `droppable`, `restartable` or `sequential`, passing itself as the key: `Future<void> search() => restartable(search, () async {...})`.
  *Accept:* 3 rapid calls: droppable runs 1, restartable keeps only the last result, sequential runs all 3 in order.
- **FR-07 Cancel on dispose.** Pending async work is cancelled when the store is disposed; no state is set after dispose.
  *Accept:* disposing mid-fetch produces no later transition and no error.

### Reading in the UI
- **FR-08 Scope.** `Scope(create: [...], child:)` creates stores lazily and disposes them when removed from the tree.
  *Accept:* popping the screen calls `dispose` exactly once.
- **FR-09 Watch.** `Watch` rebuilds when any store state it read during build changes; reads are tracked automatically.
  *Accept:* a `Watch` reading store A does not rebuild when store B changes.
- **FR-10 Select.** `store.select((s) => s.field)` inside a `Watch` (or `React` / `Derived`) rebuilds only when `field` changes.
  *Accept:* changing another field causes zero rebuilds.
- **FR-11 React (side effects).** `React(watch:, when:, then:, child:)` runs a callback on change, without rebuilding.
  *Accept:* callback runs once per matching change, never during build.

### Composition
- **FR-12 Derived values.** `Derived<R>(() => a.state.x + b.state.y)` recomputes only when a dependency changes, and is readable like a store.
  *Accept:* changing an unrelated store does not recompute.
- **FR-13 Store-to-store.** A store receives another store at creation with `() => CartStore(Scope.read())` (v0.2; `Scope.read` works only while a scope factory runs, so it is not a global lookup).
  *Accept:* `CartStore` receives `AuthStore` without global lookup.

### Observing and testing
- **FR-14 Global observer.** `Lucia.observer = MyObserver()` receives all transitions and errors.
- **FR-15 Test helper.** `storeTest('name', build:, act:, expect: [...])` checks the list of emitted states without widgets.
  *Accept:* runs under `dart test`/`flutter test` with no `WidgetTester`.

## 5. Non-functional requirements
- **NFR-01** No code generation, no `build_runner`.
- **NFR-02** Only dependency: Flutter SDK (core logic in pure Dart, testable without Flutter).
- **NFR-03** Hello-world counter ≤ 10 lines of store + UI code.
- **NFR-04** Every FR covered by a test; target 100% line coverage of the core.
- **NFR-05** Works on Flutter 3.50 / Dart 3.14; `flutter analyze` clean.
- **NFR-06** Rebuild count verified in tests (FR-09/10/12), since "rebuild only what changed" is the main claim.

## 6. Side-by-side (the pitch)

| | BLoC | GetX | Lucia |
|---|---|---|---|
| Files for a feature | event + state + bloc | 1 controller | 1 store |
| Event/state classes | required | none | none |
| Change history / traceable | yes | no | yes (auto method name) |
| Async loading/error | hand-written | hand-written | built in |
| Fine-grained rebuilds | via `buildWhen` | `.obs` | auto-tracked |
| Global access | no | yes (risky) | no |
| Auto dispose | via provider | sometimes | always, by scope |
| Concurrency control | transformers pkg | no | built in |

## 7. Architecture (as built)

```
lib/lucia.dart            public API
lib/testing.dart          storeTest (FR-15)
lib/src/core.dart         pure Dart, no Flutter (NFR-02)
  core/readable.dart      Readable<T>: state (tracked), peek, select, listeners
  core/tracking.dart      Tracker: records reads during a run, re-runs only on relevant change
  core/store.dart         Store<T>: set/update, tasks (zone-tagged runs => cancel), observer hooks
  core/async.dart         Async<T> sealed + AsyncStore.load (latest call wins)
  core/derived.dart       Derived<T>: version-checked, push-pull, glitch-free, subscribes only while observed
  core/naming.dart        method name from the first non-Lucia stack frame (FR-03)
  core/observer.dart      Transition, LuciaObserver, Lucia.observer
lib/src/flutter/scope.dart  Scope + context.of<T>() (lookup by factory return type)
lib/src/flutter/watch.dart  Watch, React (defer to post-frame when a build is running)
```

Key mechanisms
- **Auto tracking:** a global "current tracker" is set while `Watch` / `React` / `Derived` runs; every `.state` or `.select` registers with it. Each source has a version number; a selector dependency is stale only if its selected value changed.
- **Cancellation:** every task run executes in a Zone holding a run token. `set` ignores calls from a cancelled run, so stale async continuations cannot write state.
- **No glitches:** `Derived` re-checks source versions before returning a value, so in a diamond (a -> b, c -> d) `d` never sees half-updated inputs.

## 8. Verification

`flutter analyze`: clean. `flutter test`: 62 tests, every FR covered (test names carry FR ids).
Line coverage: 100% of core except one defensive fallback; Flutter layer 100% except one `@override` line.
Mutation check: 16 deliberate bugs (one per key behaviour), all 16 caught by the suite.

Known limits: method names need symbolic stack traces (not with `--split-debug-info` / `--obfuscate`); see FR-04 for which errors reach the observer.

---

# v0.2 — Best of every library (built 2026-12-18)

Rule for v0.2: **the 4 core ideas stay the whole learning curve** (Store, Scope, Watch, Derived).
Everything below is opt-in: if you don't use it, you never see it.

## 9. What we take from each, and what we leave

| From | Their best idea | Lucia v0.2 | FR |
|---|---|---|---|
| **GetX / ValueNotifier** | One-line reactive value, no class | `Cell(0)`: a ready-made store you can `.set()` from anywhere | FR-16 |
| **GetX** | Zero-ceremony registration | `Scope(create: [CounterStore.new])`: tear-offs, no `(_) =>` | FR-17 |
| **GetX workers / BLoC transformers** | debounce, throttle | `debounced(search, 300.ms, ...)`, `throttled(...)` beside droppable/restartable/sequential | FR-18 |
| **MobX / signals** | Reactions outside widgets | `effect(() {...})` inside a store, auto-disposed with it | FR-19 |
| **MobX / signals** | Batch many changes into one rebuild | `batch(() {...})` | FR-20 |
| **Provider** | `.value` to pass an existing object (pushed routes, dialogs, tests) | `Scope.value([store], child:)`, not disposed by that scope | FR-21 |
| **Riverpod** | Families: one store per id | `Family<String, ProductStore>(ProductStore.new)` → `family[id]` | FR-22 |
| **Riverpod 3** | Mutations: status of a one-off action (submit, pay) | `Mutation<T>`: idle / running / done / failed, double-tap safe | FR-23 |
| **Riverpod 3** | Automatic retry of failed loads | `load(fetch, retry: Retry(times: 3))` with backoff | FR-24 |
| **Riverpod 3** | Pause rebuilds of hidden screens | `Watch` skips rebuilds while its route is hidden (TickerMode), catches up when shown | FR-25 |
| **hydrated_bloc** | State survives app restart | `with Persist` mixin + `toJson/fromJson`; storage is a small interface, file storage included | FR-26 |
| **replay_bloc / Redux** | Undo / redo | `with Undo` mixin: `undo()`, `redo()`, `canUndo` | FR-27 |
| **bloc_test** | `errors:` and `verify:` in tests | `storeTest(..., errors: [...], verify: (s) {...})` | FR-28 |
| **ValueNotifier interop** | Works with any Flutter widget | `store.listenable` → `ValueListenable<T>` | FR-29 |
| **BLoC** | Observer + history | already in v0.1; names now off by default in release builds (no stack cost) | FR-30 |

**Not taking (and why):**
| Idea | From | Why not |
|---|---|---|
| Global access without context (`Get.find`) | GetX | Hidden coupling, untestable, leaks: the thing BLoC users fear in GetX |
| Routing, snackbars, i18n | GetX | Not state management; Flutter already has them |
| Code generation (`@riverpod`, MobX `.g.dart`) | Riverpod, MobX | Slows builds; breaks NFR-01 |
| Compile-time provider safety | Riverpod | Needs global provider declarations; contradicts "no globals". Lucia keeps the clear runtime error |
| DevTools time-travel panel | Redux | A separate web extension; worth its own project after v0.2 |

## 10. v0.2 functional requirements

- **FR-16 Cell.** `final count = Cell(0);` is a `Store` whose `set` / `update` are public.
  *Accept:* `count.set(1)` notifies; works in Scope, Watch, Derived, storeTest.
- **FR-17 Tear-off factories.** `Scope.create` accepts `T Function()` (one shared instance) and `T Function(Key)` (a family, FR-22); dependencies come from `Scope.read()`. Anything else is rejected with guidance.
  *Accept:* `[CounterStore.new]` and `[() => Cart(Scope.read())]` both resolve by type.
- **FR-18 Debounce / throttle.** `debounced(key, duration, body)` runs only the last call after `duration` of quiet, and cancels a still-running earlier body (latest wins); `throttled(key, duration, body)` runs the first call, ignores others for `duration`.
  *Accept:* 5 calls within 300 ms: debounced runs once (the last), throttled runs once (the first). Cancelled on dispose.
- **FR-19 Effects.** `effect(() {...})` in a store re-runs whenever what it read changes; stops when the store is disposed. Standalone `Effect(fn)` with `dispose()` too.
  *Accept:* runs once at start and once per relevant change; 0 runs after dispose.
- **FR-20 Batch.** `batch(() { a.set(1); b.set(2); })`: listeners notified once per store at the end; a Watch reading both rebuilds once.
  *Accept:* an effect reading both stores runs once, not twice (a `Watch` already coalesces per frame). Nested batches flush at the outermost end; values read inside are current.
- **FR-21 Scope.value.** Provides existing instances; never disposes them.
  *Accept:* removing the scope leaves the store usable.
- **FR-22 Family.** `Family<K, S>(create)` gives one `S` per key, created on first `family[key]`, all disposed with the family; `evict(key)` disposes one.
  *Accept:* same key → same instance; different keys → different instances.
- **FR-23 Mutation.** `Mutation<T>` with `run(() async => ...)`: state is `Async<T>?`: `null` idle → `AsyncLoading` → `AsyncData` / `AsyncError`; calls while running are dropped; `reset()` back to idle.
  *Accept:* double `run` executes once; failure is state + observer, not a crash.
- **FR-24 Retry.** `load(fetch, retry: RetryPolicy(times: n, delay: d))` (named `RetryPolicy` because `flutter_test` already exports a `Retry`): on failure waits `d`, doubling each time, up to `n` retries; stays `AsyncLoading` meanwhile; stops if a newer load starts or the store is disposed. Optional `when: (error) => bool` retries only the errors it accepts (null = every error); if `when` throws, that error is reported and the failure is not retried.
  *Accept:* fails twice then succeeds → one `AsyncData`, 3 fetch calls.
- **FR-25 Pause hidden.** A `Watch` under `TickerMode(enabled: false)` does not rebuild; when enabled again it rebuilds once if something changed meanwhile.
  *Accept:* 3 changes while hidden → 0 rebuilds; shown → 1 rebuild.
- **FR-26 Persist.** `with Persist<T>`: implement `persistKey`, `toJson`, `fromJson`; state restored on creation, saved after each change (coalesced). `LuciaStorage` interface; `FileStorage(directory)` (dart:io) and `MemoryStorage` included. No setup: a default storage (a file in the app's data folder; `localStorage` on the web; memory in tests) opens by itself when the first saved value is read. `Lucia.storage = ...` set before that chooses another storage; set after it, it throws.
  *Accept:* store → change → new instance reads the saved state; corrupt data falls back to the initial state and is reported to the observer.
- **FR-27 Undo.** `with Undo<T>`: `undo()`, `redo()`, `canUndo`, `canRedo`, history limit (default 100). A new change clears redo.
  *Accept:* 1→2→3, undo → 2, undo → 1, redo → 2, set 9 → redo empty.
- **FR-28 Test helper extras.** `storeTest` gains `errors:` (matched against observer errors) and `verify:`.
- **FR-29 Listenable.** `store.listenable` is a `ValueListenable<T>` (Flutter layer).
  *Accept:* `ValueListenableBuilder` rebuilds on store change.
- **FR-30 Name capture switch.** `Lucia.captureMethodNames` defaults to true in debug, false in profile and release (profile builds measure release performance); when false, transitions say `<off>` and no stack traces are taken.

**NFRs unchanged:** no codegen, Flutter SDK only, every FR tested + mutation-checked, hello-world still ≤ 10 lines.

## 11. v0.2 verification

`flutter analyze`: clean. `flutter test`: 114 tests (FR ids in names).
Mutation check: 50 deliberate bugs (16 v0.1 + 24 v0.2 + 10 fast path), all 50 caught.
Performance passes: state update + derived read went 295 ns → 154 ns → 15 ns (GetX: 18 ns
for the same loop without a derived value). Second pass: inlining hints on the update path,
direct store → Derived calls (no closures), a global change counter for O(1) unchanged
reads, exception handlers off the common path (errors still caught and reported, tracking
state restored), zone lookup only while a cancelled run may still have code running.

Four-way comparison (same Shop screen in Lucia, Riverpod 3.5, BLoC 9, GetX 4.7):
see `~/Desktop/Lucia/benchmarks/comparison/RESULTS.md`.

## 12. v0.3 spec: beat BLoC on every point (built; FR-37 device run pending)

### Where BLoC still wins today, and the answer

| BLoC advantage | v0.3 answer | Can it be fully closed? |
|---|---|---|
| Changes are enforced through events (compile-time) | FR-31 `@protected` change methods: analyzer error outside the store | Yes |
| Events are data: loggable, replayable | FR-32 transition log with export and time travel | Yes, and goes further |
| Tooling (BlocObserver, community DevTools add-ons) | FR-33 official DevTools panel | Yes |
| `bloc_test` (seed, skip, wait, mocks) | FR-34 `storeTest` parity: `seed`, `skip`, `wait`, `whenListen`-style fakes | Yes |
| Pure Dart core (`bloc` without Flutter) | FR-35 split into `lucia` (pure Dart) + `flutter_lucia` | Yes |
| Docs, architecture guide, migration path | FR-36 docs: guide, cookbook, BLoC → Lucia mapping | Yes |
| Proven in big apps | FR-37 large sample app in both, measured on a real phone (release build) | Partly: evidence, not years |
| Years of users, community, jobs, Stack Overflow | none possible | **No.** Only time and adoption close this |

### FR-31..37

- **FR-31 Enforced changes.** `set`, `update`, `effect` and the task helpers are `@protected` (Lucia's own annotation from `package:lucia/annotations.dart`; no `package:meta`). Calling them from outside the store gives `lucia_protected_member` from `lucia_lint` (same rules as the analyzer's `invalid_use_of_protected_member`). `Cell.set` stays public by design.
  *Accept:* an analyzer fixture calling `store.set` from a widget reports the diagnostic; `cell.set` does not.
- **FR-32 Transition log and time travel.** Opt-in `Lucia.log = TransitionLog(limit: 500)`: ring buffer of transitions, `toJson()` export, `jumpTo(i)` restores every store to that point (debug only), `resume()` returns to live.
  *Accept:* 3 changes on 2 stores, jumpTo(1) shows the states after change 1 in all stores, resume restores the latest.
- **FR-33 DevTools panel.** Extension under `extension/devtools/`: list of live stores with their state, transition timeline with method names and diffs, time-travel slider (uses FR-32). Lucia talks to it through `dart:developer` service extensions; no runtime cost when DevTools is closed.
  *As built:* stores keep no registry (no memory per store): the panel finds them on the heap through the VM service (`getInstancesAsList` of `_StoreCore`, then `invoke` of its static `devToolsStores`), so stores made before DevTools connected are listed; works in debug and profile builds. Web apps (DWDS cannot list instances) use `ext.lucia.track`, which keeps weak references only to stores made after the panel asked. Stores take an optional `label`, shown in the panel; a `Cell` changed from app code is named `set` / `update`.
  *Accept:* panel shows a store, its transitions, and jumping moves the running app's state.
- **FR-34 Test helper parity.** `storeTest(seed:, skip:, wait:)`, plus `fakeStore<T>(states)` for widget tests that need a store emitting fixed states.
  *As built:* the fake is `whenStates(store, states, {interval})`: it drives a real store of the app's own type through fixed states (BLoC's `whenListen` idea) instead of a separate fake class, so widgets keep reading the type they expect.
  *Accept:* each option has a passing test and a mutation check.
- **FR-35 Pure Dart core.** `lucia` (Store, Derived, Async, Persist, Undo, testing without Flutter) usable in a Dart server or CLI; `flutter_lucia` adds Scope, Watch, React, listenable. Same API names.
  *As built:* three packages in one pub workspace: `lucia` (pure Dart, no dependencies), `lucia_test` (`storeTest`, `whenStates`; depends on `test`, so the core carries no test dependency), `flutter_lucia` (re-exports `lucia`; also `flutter_lucia/file_storage.dart`).
  *Accept:* `dart test` on the core package passes with no Flutter SDK import.
- **FR-36 Docs.** README quick start, guide (stores, async, derived, testing, architecture layers), cookbook (auth, pagination, forms, offline), BLoC → Lucia mapping table with side-by-side code.
  *Accept:* every snippet in the docs compiles (doc snippets run as tests).
- **FR-37 Scale evidence.** One medium app (about 8 screens: auth, list with pagination, detail, cart, checkout, settings, offline cache) written in Lucia and in BLoC. Measured in release on the OnePlus: lines, classes, startup, frame times, memory, rebuild counts. Plus the 3 stress cases from the speed review: many stores and listeners, a cancelling search box, and the shop screen.
  *Accept:* RESULTS.md updated with device numbers, wins and losses both reported.

**NFRs unchanged:** no codegen; each FR tested and mutation-checked; hello world stays ≤ 10 lines.

## 13. v0.4 spec: best on every point, less code than GetX

Source check (2026-12-18): the pub.dev READMEs of get 4.7.3 and bloc 9.2.3, read in full.
Everything on them that is state management is either in Lucia already or below. Routing,
i18n, themes, HTTP (GetConnect) and route middleware stay out (§9: not state management).

| Gap found | From | FR |
|---|---|---|
| `0.obs` + `count++`: the shortest reactive value | GetX | FR-38 |
| A controller is any class: no base class needed for simple screens | GetX | FR-39 |
| Observer `onCreate` / `onClose`, several observers at once (`MultiBlocObserver`) | BLoC | FR-40 |
| `StateMixin` `obx(onLoading, onError, onEmpty)`: an empty state beside loading / error / data | GetX | FR-41 |
| Workers `once` (and `ever`, already `effect`); lifecycle `onReady` | GetX | FR-42 |
| "Easier than GetX" must be measured, not claimed | — | FR-43 |
| `Get.put(C())` + `Obx(...)` / `GetX<C>(init:, builder:)`: create + watch in one place | GetX | FR-44 |

- **FR-38 `.cell` and `value`.** `final count = 0.cell;` makes a `Cell<int>` (any type: `''.cell`,
  `<Item>[].cell`; nullable: `Cell<User?>(null)`). `Cell.value` reads and writes, so
  `count.value++` works. `Cell.toString()` returns the value's text, so `'${count}'` inside a
  `Watch` shows it and subscribes.
  *Accept:* tests for each form; `count.value++` notifies once; reading in a string tracks.
- **FR-39 Plain controllers.** A class holding cells needs no base class:
  `class Counter { final count = 0.cell; void increment() => count.value++; }`, provided with
  `Scope(create: [Counter.new])` and read with `context.of<Counter>()`. A `Watch` with no
  Scope works with cells held anywhere (no app wrapper, unlike `GetMaterialApp`).
  *Accept:* widget tests for both; Scope still disposes any `Disposable`.
- **FR-40 Observer lifecycle.** `LuciaObserver.onCreate(store)` and `onDispose(store)`;
  `Lucia.observer = MultiObserver([a, b])` forwards every call to each. Zero cost while no
  observer is set (same switch as FR-30).
  *Accept:* tests for create, dispose, multi; speed bench stays ≤ 16 ns.
- **FR-41 Empty state.** `async.when(loading:, error:, data:, empty:)` on `Async<T>`; `empty`
  is used when the data is null or an empty `Iterable`, `Map` or `String`; when `empty` is
  not given, `data` gets it.
  *Accept:* tests for every branch and the fallback.
- **FR-42 `once` and `onReady`.** `once(condition, action)` in a store runs `action` the first
  time `condition` reads true, then stops (protected, auto-disposed like `effect`).
  `Store.onReady()` is called once by `Scope` after the first frame that shows the store.
  *Accept:* tests: `once` fires one time only; `onReady` after first frame, never twice.
- **FR-43 Ease scorecard.** Six tasks written in Lucia and in GetX, GetX in its own README
  style: counter; async load with loading / error / empty; debounced search; screen-scoped
  dependency with clean-up; one-off submit with status; a unit test. Count lines and tokens
  (comments, imports and blank lines excluded). Every snippet compiles and runs a test.
  *Accept:* `SCORECARD.md` with both columns; Lucia ≤ GetX on every task, or the loss shown.
- **FR-44 `Scope.watch`.** `Scope.watch(Counter.new, (c) => Text('${c.count}'))`: creates the
  object for the widget's lifetime, provides it to children (`context.of<Counter>()` below),
  disposes it when `Disposable`, and rebuilds the builder on what it reads.
  *Accept:* widget tests for build, rebuild, children lookup, dispose.

## 14. v0.5 spec: app-wide log, analytics, crash reporting, network

Asked 2026-12-18: "global log, global analytics, global crashlytics, its own (optional) network
layer"; answers: analytics/crash = all (service-neutral core, Firebase ready-made, custom
always possible); network = support everything, no future debt; log = all kinds, by environment.

Principles: the core stays pure Dart with no dependencies; every service sits behind a
small interface, so an app can swap vendors without touching stores; vendor code lives in
optional packages; everything is off or silent until set up, and costs nothing when off.

| Package | Adds | Depends on |
|---|---|---|
| `lucia` | `Lucia.env`, `Lucia.logger`, `Lucia.analytics`, `Lucia.crashes`, automatic wiring | none |
| `flutter_lucia` | `catchErrors()` (Flutter + platform errors), `LuciaRouteObserver` (screen views) | Flutter |
| `lucia_firebase` | Firebase Analytics, Crashlytics, log breadcrumbs | `firebase_*` |
| `lucia_net` | HTTP client on a swappable transport; Lucia's own HTTP transport (`dart:io`, browser `fetch`) | `lucia` |
| `lucia_net_dio` | dio transport for `lucia_net` | `dio` |

### FR-45..53

- **FR-45 Environment.** `Lucia.env`: `development`, `staging`, `production`. Default from
  `--dart-define=LUCIA_ENV=...`, else `production` in release and profile builds and `development`
  otherwise. Log, analytics and crash defaults follow it (FR-46..48).
- **FR-46 Global log.** `Lucia.logger` with levels `trace`, `debug`, `info`, `warn`, `error`,
  `fatal`: `log.i('message', data: {...})`, errors with stack traces, a `tag` per source
  (stores log under their type name). Sinks behind `LogSink`: `ConsoleSink` (coloured,
  readable), `MemorySink` (last N, for bug reports and tests), `FileSink` (rolling files,
  `lucia/file_log.dart`, not web), `BatchSink` (send batches anywhere: your server, any vendor),
  plus custom sinks. Defaults by env: development = `info` and up (info, warnings, errors) to console; store changes (`trace`, long states cut to 20 items or 200 characters) only when the app asks for `trace`; staging = `info`
  and up to console + memory; production = `warn` and up, no console, to the crash reporter as
  breadcrumbs. Automatic lines: store changes (`trace`), store errors (`error`), network calls
  (`debug`/`warn`). Lines below the level cost one comparison.
- **FR-47 Global analytics.** `Lucia.analytics = MyAnalytics()` (`Analytics` interface:
  `event(name, params)`, `screen(name)`, `user(id, properties)`, `reset()`); `MultiAnalytics`
  for several vendors. In stores: `track('added_to_cart', {...})`. `Mutation(track: 'pay')`
  sends `pay_started` / `pay_done` / `pay_failed` (with error type). Off by default in
  development (env setting), events logged at `debug` instead.
- **FR-48 Global crash reporting.** `Lucia.crashes = MyCrashes()` (`CrashReporter`:
  `record(error, stack, fatal:, reason:, context:)`, `breadcrumb(line)`, `user(id)`);
  `MultiCrashReporter`. Automatic: every store error (with store, method, state type), every
  network failure that is a bug (FR-51: 5xx, decode and unexpected errors; offline, timeout,
  cancel and 4xx are expected and only logged as warnings), `fatal` log lines; `catchErrors()` in flutter_lucia adds
  Flutter framework errors and uncaught async errors. Breadcrumbs: the last log lines and
  transitions, so a crash report shows what led to it.
- **FR-49 Screen views.** `LuciaRouteObserver` in `navigatorObservers` sends `screen(name)` to
  analytics and a breadcrumb to crashes, for named and unnamed routes.
- **FR-50 `lucia_firebase`.** `FirebaseAnalyticsAdapter`, `FirebaseCrashAdapter` (also sets
  Crashlytics custom keys from context), wired with one call:
  `useFirebase(analytics: true, crashes: true)`. Firebase setup (project, config files) is the
  app's, as with any Firebase use.
- **FR-51 `lucia_net` client.** `Net(baseUrl:, transport:, headers:, timeout:, retry:,
  interceptors:, cache:)`. `get/post/put/patch/delete/head` with query, JSON or form or bytes
  body, typed decoding (`as: User.fromJson`, lists), multipart upload with files, upload and
  download progress, streaming download to a file, cancellation (`CancelToken`; and
  automatic: a request inside a store's restartable / debounced run, or a disposed store, is
  cancelled), timeouts (connect / whole call), retry with backoff (same `RetryPolicy` as
  `load`; with no `retry.when`, `Net.defaultRetryWhen`: idempotent methods after offline,
  timeout, 429 / 502 / 503 / 504; a `when` replaces that rule), interceptors (`onRequest`, `onResponse`,
  `onError`; e.g. auth header, token refresh that retries once on 401, request ids),
  `NetError` types (offline, timeout, cancelled, http status with body, decode), HTTP cache
  (memory or custom store; ETag / Last-Modified; `maxAge`), every call to the log and failures
  to crash reporting with method, path and status (no bodies, no auth headers).
- **FR-52 Transports.** `Transport` interface (one method: send a request, get a streamed
  response). `HttpTransport` (default, Lucia's own: `dart:io` on mobile, desktop and server, browser `fetch` / `XMLHttpRequest` on web); `DioTransport` in
  `lucia_net_dio`; any custom transport (gRPC-web bridge, platform channel, test double).
  Changing transport changes no other code.
- **FR-53 Testing.** `FakeTransport` (routes → responses, records requests) in
  `lucia_net/testing.dart`; `MemorySink`, `RecordingAnalytics`, `RecordingCrashes` in
  `lucia_test`. 

*Accept (all):* tests per FR, mutation check, docs snippets compiled, speed bench unchanged
(≤ 16 ns) with all services unset, scorecard re-run. Firebase adapters are tested against the
Firebase interfaces; a live Firebase check needs the app's own Firebase project.

## 15. v0.3 / v0.4 / v0.5 verification

`flutter analyze` (whole workspace): clean. Tests, all passing: lucia 131, lucia_test 18,
flutter_lucia 41 + docs check 2 (every snippet in doc/ and the READMEs compiles), lucia_net 35
(6 of them against a real local HTTP server, including that cancel closes the connection),
lucia_net_dio 6 (same server tests), lucia_firebase 5 (against the Firebase platform
interfaces).

Mutation check (deliberate bugs, each must fail a test):
- v0.3: 20/20 caught; v0.2 checks rerun on the new layout: 40/40.
- v0.4: 18/18 caught after two leak tests were added; 3 redundant lines removed.
- v0.5: 34 bugs across log levels, breadcrumbs, fatal recording, sinks, file roll-over,
  analytics switch, Mutation events, run-cancel listeners, catchErrors, route names, retry,
  auth refresh, cache, stale-when-offline, cancel, failure reporting, private log paths,
  multipart, http/dio abort, Firebase names and merging. 30 caught at first; 2 gaps got tests
  (BatchSink sends a full batch at once; store-error crash reason), 2 lines were redundant
  and removed (AuthInterceptor retried marker: Net already resends a call at most once; stop
  reason in `_race`: the stop always wins the race). Now 32/32 plus 2 removed.

Speed (`derived` bench, all services unset): 12.2–14.2 ns over 7 of 8 runs, one run 17.2 ns
(GetX 18 ns for the same loop without a derived value).

Ease scorecard (lucia-comparison/SCORECARD.md, 7 tasks, same behaviour tests on both sides,
20 tests): Lucia 87 lines / 665 tokens vs GetX 152 / 1071 (38% fewer tokens), 24 library
names vs 38; Lucia shorter on all 7 tasks.

FR-37: lucia-scale and the stress tests pass headless; the release-mode phone numbers need
the OnePlus. Firebase: a live check needs the app's own Firebase project.


## 16. v0.6 spec: routing (`lucia_router`) (built)

Goal: a router that does everything go_router 18.2.1 and GetX 4.7.3 routing do, fixes what
they cannot do, and needs less code than either. Optional package, like `lucia_net`.

What the other two cannot do (from their own docs, read 2026-12-18):
- go_router: type-safe routes need code generation (`go_router_builder` + `build_runner`);
  "imperative navigation is known to cause issues with the browser history" (pushed screens
  are not restored by refresh or back/forward); redirect re-runs only through
  `refreshListenable` or an InheritedWidget; no per-route objects; no dialogs or snack bars
  without a `BuildContext`; tab state and Android back are wired by hand
  (`StatefulShellRoute`, `StatefulNavigationShell`); state restoration needs a
  `restorationId` per shell and page builder; feature-complete, no new features planned.
- GetX: no web URL stack or deep-link support documented; string routes and untyped
  `Get.parameters` / `Get.arguments`; nested navigation is "dangerous" by its own docs
  (`Get.nestedKey(id)` + `onGenerateRoute`); no tab state; one global navigator key.

### Can do
- Declare screens once, with typed path parameters, without code generation.
- Navigate from anywhere (widget, store, service) without a `BuildContext`, typed or by URL.
- Get a result back from any pushed screen, dialog or sheet.
- Keep the whole stack, pushed screens included, in browser history and in restoration.
- Guard screens with plain functions that re-run by themselves when the stores they read
  change (log out anywhere: the guarded screens leave).
- Give a screen its own stores, shared with the screens pushed on top of it, disposed when
  it leaves.
- Tabs that keep each tab's stack, with the expected Android back behaviour, in one widget.

### Cannot do (by design)
- No route-name strings in typed code (URL strings still work, for links and deep links).
- `go()` returns no result: it replaces the stack, so nothing is waiting for an answer.
- `extra` objects are not restored after a browser refresh or process death (they are not in
  the URL); screens get `null` then. Ids in the path plus a store are the restorable way.

### Functional requirements
- **FR-54 Typed screens without code generation.** `Screen('/', () => const Home())`,
  `Screen1<int>('/users/:id', (id) => UserPage(id))`, `Screen2`, `Screen3`. Parameter types
  `String`, `int`, `double`, `num`, `bool`, enums (`Param.of(Color.values)`) and any type
  with `Param(parse:, format:)`. `user(42)` is a typed destination; a wrong type does not
  compile. The number of `:params` in the full path must match the arity, checked when the
  `Nav` is created, with a clear message.
- **FR-55 Navigation from anywhere.** `nav.go(dest)` (show it with its parent screens,
  replacing the stack), `nav.push(dest)` → `Future<T?>`, `nav.replace(dest)`,
  `nav.back([result])`, `nav.backTo(screen)`, `nav.canBack`, `nav.goUrl('/users/42?tab=2')`.
  The same through `context.nav`. Works from stores and services, no `BuildContext`.
- **FR-56 Nested screens and deep links.** `children:` with relative paths; a deep link or
  `go()` builds the parent stack. Static segments win over parameters. Query parameters
  through `nav.query` / `context.query`.
- **FR-57 The whole stack in history.** Every change records the full stack (tabs and pushed
  screens included) in the browser history entry; refresh, back and forward bring back the
  exact stack. A shared link opens the screen with its parents. `replace` replaces the
  history entry instead of adding one.
- **FR-58 Guards that follow the state.** `guard:` on `Nav` and on any screen:
  `(to) => auth.signedIn ? null : login`; returns `null` (go on), a destination (redirect)
  or `Nav.stay` (cancel). May be async; the current screen stays until it answers (first
  launch shows `loading`). Order: `Nav` guard, then parents to child. A guard re-runs by
  itself when a Lucia store it read changes, and redirects if the answer changed. A redirect
  loop stops after 10 steps with an error that lists the chain.
- **FR-59 Screen stores.** `stores: [CheckoutStore.new]` on a screen: created when the
  screen is shown, readable by it and by every screen pushed above it while it is in the
  stack, disposed when it leaves. Same factories as `Scope` (`() => X(Scope.read())`).
- **FR-60 Tabs and shells.** `Tabs(tabs: [feed, search, me], builder: (context, tabs) =>
  ...)` with `tabs.view`, `tabs.index`, `tabs.select(i)`: each tab keeps its own stack and
  state (hidden tabs do not rebuild, FR-25); selecting the current tab goes back to its
  first screen; Android back pops the tab, then goes to the first tab, then leaves the app.
  `Shell(builder: (context, child) => ..., children: [...])` for a frame around screens.
- **FR-61 Dialogs, sheets, snack bars without context.** `nav.dialog<T>(widget)`,
  `nav.sheet<T>(widget)` → `Future<T?>`, `nav.snack('Saved')` or a `Snack` (Lucia's own, widgets-only; FR-78).
  A screen can also be a dialog or sheet with its own URL: `kind: ScreenKind.dialog`.
- **FR-62 Transitions.** `transition:` per screen and a default on `Nav`: platform (default),
  fade, slide, slide up, scale, none, or a custom builder; `duration:`.
- **FR-63 Errors.** `notFound: (uri) => widget` (a default page otherwise); unknown URL,
  bad parameter (`/users/abc` for an `int`) and guard errors show it and are logged; guard
  exceptions go to crash reporting. Bad configuration (duplicate paths, arity mismatch,
  relative top-level path) fails when the `Nav` is created.
- **FR-64 Logged, tracked, visible.** Every change: a debug log line, a crash-report
  breadcrumb, and `Lucia.screen(name)` for the screen now visible (tabs and shells
  included). The name is the screen's `name:` or its path template (`/users/:id`), never
  the real ids. `nav.current` is a Lucia `Readable` of the location, so `Watch` can follow
  it.
- **FR-65 Restoration without setup.** With `MaterialApp.router(restorationScopeId: 'app')`
  the full stack comes back after the OS kills the app; no ids per screen.
- **FR-66 Back handling.** System back, the app bar back button and `nav.back` all go
  through the innermost navigator, so `PopScope` works everywhere.
- **FR-67 Changing screens at runtime.** `nav.screens = [...]` (feature flags, sign-in
  levels) re-matches the current location.
- **FR-68 Testable.** `nav.location`, `nav.stack` (the visible stack as locations) in widget
  tests; the same `Nav` works with `MaterialApp.router` and in tests without extra setup.
- **FR-69 Scorecard.** Task t8 (typed id screen, auth guard, push with a result, tabs) in
  Lucia, go_router and GetX, with the same behaviour tests for all three.

*Accept (all):* tests per FR, mutation check, docs snippets compiled, analyzer clean, the
scorecard shows fewer lines and names than both, web history checked in a browser.

*As built:*
- **Navigation from builders:** a screen builder that uses `nav`, while `nav` lists that
  screen, needs `final Nav nav = ...`, because Dart can't infer a type that refers to
  itself. This is documented in `doc/routing.md`.
- **Screen stores:** they live beside the navigator, not inside the screen. They exist
  before any screen reads them and are disposed when the screen's route has finished
  leaving. This uses a new `ScopeLink` / `Scope.linked` in flutter_lucia.
- **Browser refresh:** on refresh, Flutter gives the router only the URL. On the web,
  the router reads its saved stack back from `history.state`. If that entry doesn't match
  the URL, it uses the URL alone.

## 17. v0.6 verification

Static checks and tests:
- **Analyzer:** `flutter analyze` is clean on the whole workspace, the example and the
  comparison project.
- **Tests:** all pass.
  - lucia: 131.
  - lucia_test: 18.
  - flutter_lucia: 43, including `ScopeLink` and the docs check, which now covers
    `doc/routing.md` and the lucia_router README.
  - lucia_net: 35.
  - lucia_net_dio: 6.
  - lucia_firebase: 5.
  - lucia_router: 35 at v0.6 (50 after FR-78: widgets-only pages, transitions, snacks), one or more per FR-54..68. Restoration is covered with
    `restartAndRestore`, history entries with the platform channel, and PopScope,
    tabs, shells, dialogs, sheets and transitions each have tests.

In a real browser (FR-57):
- `tool/browser_check.mjs` runs headless Chrome 159 over the DevTools protocol against a
  release web build: 8/8 pass.
- Checked: push adds history entries; back; forward brings back the pushed screen;
  refresh keeps the whole stack; replace adds no entry; a shared link opens with its
  parents.
- The first run failed on refresh, because the stack was lost. That led to the
  `history.state` read above.

Planted bugs, router: 33.
- 21 were caught at first.
- 11 had no test and got one: a slash inside a parameter, push into another tab, a guard
  re-run that keeps the stack, the exact redirect limit, guards after an async guard,
  hidden tabs, stores outliving the exit animation, one screen event per screen,
  `canBack`, a push replaced before it was shown, and a screen replaced at the same
  path.
- 1 branch was redundant and was removed.
- Result: 32/32 caught, plus 1 removed.

Speed: the `derived` bench takes 12.3–14.4 ns. The core did not change.

Scorecard (FR-69), task 8: a sign-in guard, a typed screen with a result, and two tabs.
All three versions pass the same behaviour test.

| Version | Lines | Tokens | Library names |
|---|---:|---:|---:|
| Lucia | 53 | 323 | 15 |
| go_router 18.2.1 | 70 | 379 | 16 |
| GetX 4.7.3 | 68 | 366 | 17 |

Over all eight tasks against GetX, Lucia has 140 lines to 220, 31% fewer tokens, and 36
library names to 49.

Not verified:
- Process-death restoration on a real phone (only `restartAndRestore` in tests).
- Deep links from Android and iOS: this needs each app's own intent filters and
  associated domains.


## 18. v0.7 spec: closing the gaps from the 8-library comparison

The 8-library comparison (lucia-comparison/RESULTS.md, 2026-12-18) left four places
where Lucia lost. One cannot be fixed with code (maturity and users). The others:

### FR-70 Store references: a store that cannot be missing

Riverpod's providers are global values, so reading one can never fail at run time.
`context.of<T>()` fails when no `Scope` above provides `T`.

Can:
- `final cart = StoreRef(CartStore.new);` declares a store once, anywhere.
- `cart.of(context)` returns the nearest `Scope`'s `CartStore` (registered with
  `Scope(create: [cart.create])`, or replaced in a test with
  `Scope(create: [FakeCart.new])`). With no such `Scope` it returns one app-wide instance,
  created on first use. It never throws "not found".
- `cart.read()` returns the same thing from code without a `BuildContext`: inside a
  `Scope` factory, it looks in the scope being created and its ancestors first; elsewhere,
  the app-wide instance.
- `cart.reset()` disposes the app-wide instance (if it is `Disposable`) and forgets it;
  `StoreRef.resetAll()` does it for every reference (test `tearDown`).
- The app-wide instance gets `onReady` once, after creation.

Cannot:
- Keyed references (families). `Scope` families stay as they are.
- Two references of the same store type in one `Scope`: lookup is by type, like `Scope`.

### FR-71 Named actions: an audit trail that works in release builds

BLoC events and Redux actions carry a name and data in every build. Lucia's log records the
method name read from the stack trace, which is `<off>` in release builds and has no
arguments.

Can:
- In a store, `action('add', () => set([...state, p]), data: p)` runs the body; every
  change it makes (also after `await`, and inside `load`/tasks it starts) is reported with
  method `add` and `data: p`, in debug and release, to the observer, `TransitionLog` (also
  in its JSON) and crash breadcrumbs.
- An error thrown in the body is reported with the action's name.
- Returns what the body returns (sync or `Future`).

Cannot:
- Replace stack-trace names for code that does not use `action` (unchanged).

### FR-72 Faster plain changes

`set` checks one combined flag for the rare cases (cancelled runs, time travel,
reporting) instead of three. Behaviour is unchanged.

### Benchmark correction

The comparison's "update + derived read" row compared unequal work: Lucia, MobX, signals
and Riverpod maintain a tracked derived value; Provider, GetX, BLoC and Redux multiplied
by hand. It is split into two like-for-like rows: a plain update with the value computed
by hand (every library), and an update with a tracked derived value (only libraries that
have one).

## 19. v0.7 verification (2026-12-18)

- FR-71 named actions: `packages/lucia/test/v07_test.dart`. Name and data in observer,
  `TransitionLog` and JSON, with `captureMethodNames = false`, after `await`, across stores,
  errors under the action name, return value, breadcrumbs carry the name (not the data).
- FR-70 `StoreRef`: core (app-wide instance, onReady once, reset, resetAll, create) in
  `v07_test.dart`; widgets (no Scope → app-wide, Scope wins, fake replaces, `read()` inside a
  factory finds the scoped store, scoped disposed with the Scope) in
  `flutter_lucia/test/v07_store_ref_test.dart`. Guide snippets compile (docs_test).
- FR-72 fast `set`: observer on/off and time travel freeze/resume in `v07_test.dart`, plus
  the whole existing suite.
- Found and fixed while verifying:
  - `cancel aborts the real connection` (lucia_net, lucia_net_dio) failed ~1 in 10: the
    client did close the socket (lsof showed none), but dart:io `HttpServer.connectionsInfo`
    kept counting it. The test now uses a raw socket server: 0 failures in 15 runs each.
  - fr31 and fr33 hung under `flutter test` (they started `Platform.resolvedExecutable`,
    which is the Flutter tester there); they now use `$FLUTTER_ROOT/bin/dart`.
- Results: analyze clean; lucia 144 (flutter test and dart test), lucia_test 18,
  lucia_net 36, lucia_net_dio 6, flutter_lucia 47, lucia_firebase 5, lucia_router 37.
- Comparison (lucia-comparison/RESULTS.md): Lucia best or tied-best on every measured row.
- Not verified: phones (OnePlus / iPhone), browsers for lucia_net.

## 20. v0.8 spec: the code-fixable gaps (2026-12-19)

Rule for all of it: no third-party packages. The lint package uses only the Dart team's
own analyzer plugin API (`analysis_server_plugin`, `analyzer`, published by tools.dart.dev),
the only way to put diagnostics in the IDE.

### FR-73 Collections changed in place: `ListCell`, `MapCell`, `SetCell`

Gap: Lucia copied a whole list per change (`set([...state, x])`); MobX, signals and GetX
have collections that change in place.

- `ListCell<E>` is a `List<E>` and `SetCell<E>` a `Set<E>`, and both are `Store`s:
  `items.add(x)`, `items[i] = y`, `items.length`, `for (x in items)`.
- `MapCell<K, V>` is a `Map<K, V>` and a store: it shares every store member except
  `Store.update(fn)`, so `update(key, fn)` is the `Map` one; whole-map changes use `set`.
- Reading any element, the length or iterating inside `Watch`/`Derived`/`React`
  subscribes. Each mutating call (including `addAll`, `removeWhere`, `sort`) is one
  change: one notification, one transition. A call that changes nothing (removing a
  missing element, `clear` on an empty one, `[]=` with an equal value) notifies nothing.
- Cost per change is O(1) for add/[]=/remove-last when nothing reports transitions (no
  observer, log or services; release builds). When something reports, a copy is
  taken so the observer, log, JSON export and time travel see real before/after values.
- Disposed, cancelled-run, time-travel and strict-action rules are the same as `set`.
- `state` is a read-only view; `set(newList)` replaces the contents.
- Cannot: Persist / Undo mixins (they are final classes; use `Store<List>` for those);
  nested collections are not deep-observed (an element changed in place is not seen).

### FR-74 `StoreRef` families and auto-dispose

Gap: Riverpod's `.family` / `autoDispose`.

- `final product = StoreRef.family((String id) => ProductStore(id));`
  `product('p1')` is a `StoreRef<ProductStore>` (same one for the same key):
  `.of(context)`, `.read()`, `.reset()`.
- `of(context)`: the nearest `Scope` that registered a one-parameter factory for the type
  (`Scope(create: [ProductStore.new])`) gives its member for the key; else the app-wide
  member. `product.reset('p1')`, `product.resetAll()`, `product.keys`.
- `autoDispose: true` on `StoreRef(...)` and `StoreRef.family(...)`: the app-wide
  instance is disposed and forgotten once nothing listens to it any more (checked after
  a microtask, so a widget moving in the tree keeps it). Default false.
- `StoreRef.resetAll()` also resets families.
- Cannot: keys that are not stable `==`/`hashCode` values.

### FR-75 Strict actions (optional)

Gap: BLoC forces every change through a named event.

- `Lucia.actionRule = ActionRule.optional` (default) | `warn` | `required`.
- `warn`: a change outside an `action` logs one warning per store type and method.
- `required`: such a change throws a `StateError` naming the store and method in debug
  and profile builds; release builds log the warning instead of crashing users.
- `Lucia.action(name, body, {data})` is the public form (for `Cell`s and code outside
  stores); `Store.action` stays.
- Not counted as changes outside an action: undo/redo, persistence restore, time
  travel, `debugReplaceState`, and changes made by a store's own `effect` / `once`
  bodies (reported as action `effect`).
- Zero cost when `optional`: the check sits on the slow path of `set`.

### FR-76 `lucia_lint`: IDE diagnostics

Gap: riverpod_lint / bloc_lint.

A Dart analyzer plugin (`plugins: lucia_lint:` in analysis_options.yaml). Rules:

| Rule | On by default | Catches |
|---|---|---|
| `lucia_state_mutated` | yes | changing state in place: `state.add(x)`, `state[i] = v`, `state.field = v` in a `Store` (no notification happens) |
| `lucia_store_ref_not_top_level` | yes | `StoreRef(...)` created inside a function or build method (a new store every call) |
| `lucia_scope_read_outside_factory` | yes | `Scope.read()` outside a `Scope(create: [...])` factory (throws at run time) |
| `lucia_store_not_disposed` | yes | a `Store` created in a `State` field and never disposed |
| `lucia_change_outside_action` | no (opt-in) | `set`/`update`/`load`/task calls in a store method not inside `action(...)`: static form of FR-75 |

- Quick fixes: `lucia_state_mutated` on `state.add(x)` → `set([...state, x])`;
  `lucia_change_outside_action` → wrap the body in `action('<method>', () => ...)`.
- Tests with the Dart team's `analyzer_testing`, one positive and one negative case per
  rule at least, plus the fixes.
- Cannot: rules needing whole-program flow analysis.

### Acceptance

All existing suites still pass; new tests per FR; the comparison gets a collections
benchmark (10,000 items, append with one listener) and the feature table is updated.

### FR-77 `AsyncCell<T>`: async data without a store class

- Can: `AsyncCell<T>()` (loading) or `.data(value)`; public `load(fetch, {retry})` with all
  `AsyncStore.load` rules (old data kept, newest call wins, errors become `AsyncError`);
  `loadDebounced(wait, fetch)` (one fetch after the quiet time); `reload()` repeats the last
  fetch (nothing before the first load); public `set`.
- Cannot: hold more than one async value (write an `AsyncStore` for that).

## 21. v0.8 verification (2026-12-19)

- FR-73 collections: `lucia/test/v08_test.dart`: one change per call, no-ops silent, copies
  in transitions, read-only views, `set`/`update`, derived tracking, caller method names,
  dispose, cancelled runs, time travel and resume (bug found and fixed: the log saved the
  live view instead of a copy, so resume showed the past), Set/Map operations.
  Fast path for `add`, `[]=`, `removeLast`: 11.9 ns per append in plain Dart, against 11.5
  for a hand-written list + listener.
- FR-74 families / auto-dispose: core tests (keys, equality, reset, resetAll, auto-dispose
  after a microtask, kept when re-listened in the same turn, through `Derived`) and widget
  tests (Scope family wins per key, app-wide otherwise, disposed when its `Watch` leaves).
- FR-75 strict actions: optional / warn (one warning per store and method) / required
  (throws, state unchanged), after `await`, collections and cells, `Lucia.action`,
  exemptions (undo/redo, effect, persistence restore, time travel).
- FR-76 `lucia_lint`: 7 tests (5 rules, positive and negative cases, 2 quick fixes applied
  through the plugin's own fix processor). The harness was checked by breaking one
  expectation and one rule (both failed). End to end with `dart analyze`: rules fire,
  the opt-in rule only when enabled; on a copy of Flowboard no false positives (a planted
  mistake was reported).
- Mutation check: 4 targeted mutations, all caught (one first survived; the test was
  fixed).
- Results: analyze clean; lucia 167, lucia_test 18, lucia_net 36, lucia_net_dio 6,
  flutter_lucia 49 (guide snippets compile), lucia_firebase 5, lucia_router 37, lucia_lint 7.
- Comparison: best on every code and speed row; frame time is a tie (within noise).

## 22. Zero third-party dependencies (FR-78, owner decision 2026-12-19)

- Rule: Lucia never depends on a package from anyone other than the Dart and Flutter teams
  (the SDKs, and packages they publish: meta, http, test_api, matcher, analyzer,
  analysis_server_plugin, devtools_extensions, vm_service, material_ui). This holds for
  every Lucia package, runtime and tooling.
- Removed: `lucia_net_dio` (dio) and `lucia_firebase` (Firebase). Their place: implement
  `Transport` (one method) to keep another HTTP client, and the `Lucia.analytics` /
  `Lucia.crashes` interfaces to report to Firebase, Sentry or any service (doc/network.md,
  doc/services.md).
- `lucia_test` depends on `test_api` + `matcher` (what `flutter_test` is built on) instead of
  the `test` runner, so apps pull in nothing extra.
- Docs: BLoC "before" snippets in doc/migrating-from-bloc.md are marked `dart bloc` and are
  not compiled with Lucia's docs (they need flutter_bloc).
- Audit (pubspec.lock, repository field of every hosted package): all from dart-lang,
  flutter or google repositories, except `material_color_utilities` (Google's Material team,
  required by Flutter's own material library) and `node_preamble` (pulled in only by the
  Dart team's `test` runner, a dev dependency used to run Lucia's own tests).
- Can: everything listed above. Cannot: ship ready-made adapters for third-party services.
