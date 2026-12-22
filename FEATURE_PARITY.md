<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia feature parity audit (2026-12-19)

What every other state-management library offers, and whether Lucia has it.

**Compared with** (the versions in `~/Desktop/Lucia/benchmarks/comparison/pubspec.lock`; sources read from
`~/.pub-cache/hosted/pub.dev/`): GetX 4.7.3; bloc 9.2.3 + flutter_bloc 9.1.4 + hydrated_bloc 11.0.2 +
replay_bloc 0.3.0 + bloc_concurrency 0.3.2 + bloc_test 10.0.2; riverpod / flutter_riverpod 3.5.0
(with `experimental/persist.dart` and `experimental/mutation.dart`) + riverpod_generator 4.0.10;
provider 6.1.6; mobx 2.8.1 + flutter_mobx 2.5.1; signals_core 7.0.0 + signals_flutter 7.1.0;
redux 5.0.0 + flutter_redux 0.10.0; Flutter SDK (`ValueNotifier`, `ChangeNotifier`,
`InheritedNotifier`, `ListenableBuilder`, restoration).

**Lucia sources read**: `packages/lucia/lib/src/core/*.dart`, `packages/flutter_lucia/lib/src/*.dart`,
`packages/lucia_test/lib/lucia_test.dart`, `packages/lucia_net`, `packages/lucia_router`,
`packages/lucia_paths`, `SPEC.md` (FR-01..78), `doc/guide.md`.

**Library keys**: GX = GetX, BL = BLoC family (bloc, flutter_bloc, hydrated_bloc, replay_bloc,
bloc_concurrency, bloc_test), RP = Riverpod, PR = Provider, MX = MobX, SG = signals, RX = Redux,
FL = Flutter SDK.

**Status**: **Have** = same capability (maybe different name). **Partial** = possible but with
more code, or only part of it. **Missing** = no API, and the workaround is real work.
**By design** = deliberately not copied because Lucia covers the need another way (counted apart).

## Summary

| Status | Rows |
|---|---|
| Have | 155 |
| Partial | 1 |
| Missing | 0 |
| By design | 4 |
| **Total** | **160** |

The store-level gaps (rows 4, 5, 7, 16-20, 26, 27, 30, 50, 61, 64, 65, 71, 102, 105, 106, 109; row 91 core side) were closed on 2026-12-19: custom `equals`, `notify()`, `untracked`, collection `onChange` details, `StoreHooks` (`onChange` / `onError` / `intercept` / `equals` / `onActive` / `onIdle`), `Linked`, `Source` / `Atom`, `onCleanup`, `listen` / `reaction` with `debounce`, `Lucia.defaultConcurrency`, `StoreRef(keepFor:)`, `Undo.keepInHistory`, `LuciaObserver.onAction`, `Lucia.addInterceptor`, `TransitionLog.fromJson`, `QueueCell`, `DerivedStore`, `StoreRef(tag:)`, `action(concurrency:)` (tests: `packages/lucia/test/store_features_test.dart`, `packages/flutter_lucia/test/store_ref_tag_test.dart`; guide section 14). None adds a field to `Store`/`Cell`: options live in side tables behind a flag bit or `_slowSet`.

Streams (rows 44, 45, 119) and the Riverpod async polish (rows 24, 29, 34, 36-38, 40, 43, 52) were
closed on 2026-12-19: `AsyncCell.stream`, `listenTo`, `subscribe`, `store.stream`, `keepData` /
`refreshing`, `mapData`, `hasData` / `requireData` / `error` / `isRefreshing`, `loadWithProgress`,
`asyncStore.future`, `until`, `AsyncDerived` (tests: `packages/lucia/test/async_streams_test.dart`).

The widget gaps (rows 69, 75, 77, 80, 85, 90, 132) were closed on 2026-12-19: `WatchWidget`,
`WatchStatefulWidget`, `CellsState`, `Watch.child`, `listenable.watch(context)`, `Scope(lazy: false)`,
`WatchPaint`, `LuciaScreen` (tests: `packages/flutter_lucia/test/watch_widget_test.dart`).
Rows 70, 79, 88, 91 followed the same day: `owned`, `WatchWhen`, `Restore` / `RestoreStores`, the reads-nothing
warning (tests: `watch_widget2_test.dart`).

---

## A. Holding and changing state

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal (Lucia style) |
|---|---|---|---|---|---|
| 1 | One mutable value | all | Have | `Cell<T>` (FR-16, `core/extras.dart:9`), `0.cell` (FR-38) | |
| 2 | Class with state and methods | BL Cubit, RP Notifier, PR ChangeNotifier, GX controller, MX store, FL ChangeNotifier | Have | `Store<S>` (FR-01, `core/store.dart:671`) | |
| 3 | Skip equal states | BL, RP, SG, MX, GX | Have | FR-02 | |
| 4 | Custom equality per value | RP `updateShouldNotify`, MX `equals`, SG `equalityCheck`, PR `updateShouldNotify`, RX `distinct` | Have | `Cell(v, equals: (a, b) => ...)` and `Derived(fn, equals: ...)` (`core/extras.dart`, `core/derived.dart`); a `Store` overrides `StoreHooks.equals` (`core/hooks.dart`). Kept in a side table behind the store's flag bit: plain stores pay nothing. Tests: `packages/lucia/test/store_features_test.dart` (group *custom equality*). | |
| 5 | Force a notification without a new value | GX `rx.refresh()`, RP `ref.notifyListeners()`, FL `notifyListeners()` | Have | `Store.notify()` (`@protected`) and public `Cell.notify()` (`core/store.dart`, `core/hooks.dart` `_forceNotify`): bumps the version, reported as a change, saved by `Persist`. Tests: `packages/lucia/test/store_features_test.dart` (group *notify()*). | |
| 6 | Read without subscribing (one value) | SG `peek`, RP `ref.read`, PR `context.read`, MX `untracked` | Have | `Readable.peek` (`core/readable.dart:18`) | |
| 7 | `untracked(() { ... })` block | SG, MX | Have | `untracked(() => ...)` exported from `lucia.dart` (`core/reactive_extras.dart`). Tests: `packages/lucia/test/store_features_test.dart` (*untracked blocks subscriptions*). | |
| 8 | Batch several changes | SG, MX (actions), RX | Have | `batch` (FR-20, `core/readable.dart:44`) | |
| 9 | Named actions / events with data | MX `action`, RX actions, BL events | Have | `action(name, body, data:)` (FR-71) | |
| 10 | Run an action outside a store | MX `runInAction` | Have | `Lucia.action` (FR-75) | |
| 11 | Enforce changes through actions | MX `enforceActions`, BL (events only) | Have | `Lucia.actionRule` (FR-75) | |
| 12 | Only the store can change its state | BL, RX | Have | `@protected` + `lucia_protected_member` lint (FR-31) | |
| 13 | Event classes, exhaustive `on<E>` handling | BL Bloc | By design | Methods + named actions (FR-71) give the same audit trail without event classes. | |
| 14 | Reducers, `combineReducers`, `TypedReducer` | RX | By design | Store methods are the reducers; one store per feature. | |
| 15 | Observable List / Map / Set changed in place | MX, SG, GX `RxList` | Have | `ListCell`, `MapCell`, `SetCell` (FR-73, `core/collections.dart`) | |
| 16 | Queue collection | SG `QueueSignal` | Have | `QueueCell<E>` implements `Queue<E>`: O(1) `add`/`addFirst`/`removeFirst`/`removeLast`, one change per call, tracked reads, read-only `state` view (`core/queue_cell.dart`, FR-73 rules). Tests: `packages/lucia/test/store_features_test.dart` (group *QueueCell*). | |
| 17 | Change details on collections (index, added, removed) | MX `ObservableList.observe` (`ListChange`), RX (action payload) | Have | `listCell.onChange((ListChange<E> c) => ...)` with `c.kind` (insert/remove/replace), `c.index`, `c.removed`, `c.added`; `SetCell.onChange` (`SetChange` added/removed), `MapCell.onChange` (`MapChange` added/removed/updated); each returns a `Disposable` (`core/collection_changes.dart`). Only cells with a change listener snapshot before a change. Tests: `packages/lucia/test/store_features_test.dart` (group *collection change details*). | |
| 18 | Per-store change / error hooks (`onChange`, `onTransition`, `onError` overrides) | BL (Cubit/Bloc overrides), SG `TrackedSignal.previousValue` | Have | `with StoreHooks<T>` gives overridable `onChange(previous, next)` (after the observer, before listeners) and `onError(method, error, stackTrace)` (`core/hooks.dart`). Detected once at creation by one type test shared with `Persist`/`Undo`. Tests: `packages/lucia/test/store_features_test.dart` (group *StoreHooks*). | |
| 19 | Writable value that resets when its source changes | SG `linkedSignal`, RP Notifier rebuilt by `ref.watch` | Have | `Linked<T>(() => ...)`: settable like a `Cell`, recomputed (dropping local edits) when what it read changes (`core/reactive_extras.dart`). Tests: `packages/lucia/test/store_features_test.dart` (*Linked resets ...*). | |
| 20 | Custom observable source (Atom) | MX `Atom`, SG custom signals | Have | `Source<T>(read:, subscribe:)` (subscribes only while followed) and the low-level `Atom` (`reportRead()` / `reportChanged()`, `onObserved` / `onUnobserved`) (`core/reactive_extras.dart`). Tests: `packages/lucia/test/store_features_test.dart` (group *Source and Atom*). | |
| 21 | Pure Dart (server, CLI) | BL, RP, MX, SG, RX | Have | `lucia` package without Flutter (FR-35) | |

## B. Derived values and reactions

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 22 | Computed / derived value | RP Provider, MX computed, SG computed, GX (getter + Obx), PR ProxyProvider | Have | `Derived` (FR-12, `core/derived.dart`) | |
| 23 | Memoized selector | RX reselect, RP/PR/BL select | Have | `select` (FR-10) + `Derived` | |
| 24 | Async derived that re-fetches when its inputs change | RP `FutureProvider` + `ref.watch`, SG `computedAsync` / `computedFrom` | Have | `AsyncDerived(() => id.state, api.product)` (`core/async_extras.dart`): input tracked, re-fetch on change (`==`), older fetch cancelled (restartable run + load token), data kept, `reload()`. Tests: `packages/lucia/test/async_streams_test.dart` group `row 24`. | Done 2026-12-19. |
| 25 | Effect / autorun | SG `effect`, MX `autorun`, GX `ever` | Have | `effect` / `Effect` (FR-19) | |
| 26 | Effect cleanup between runs | SG (effect returns cleanup), RP `ref.onDispose` per rebuild | Have | `onCleanup(fn)` inside an effect body: runs before the next run and on dispose, newest first (`core/reactive_extras.dart`, `core/effect.dart`). Registration form, so `Effect(void Function())` keeps its signature (no API break). Tests: `packages/lucia/test/store_features_test.dart` (group *effect cleanup*). | |
| 27 | Reaction: track one thing, act with previous and next, `fireImmediately` | MX `reaction`, GX `ever`, RP `ref.listen(prev, next)` | Have | `Store.listen(watch, (previous, next) => ..., now:)` (owned by the store) and standalone `reaction(...)` returning a `Disposable` (`core/store.dart`, `core/reactive_extras.dart`). Tests: `packages/lucia/test/store_features_test.dart` (group *listen / reaction*). | |
| 28 | Run once when a condition becomes true | MX `when`, GX `once` | Have | `once` (FR-42) | |
| 29 | Await a condition (Future) | MX `asyncWhen` / `whenWithTimeout` | Have | `until(condition, timeout:)` (`core/streams.dart`), effect-based; disposes its watcher on success/timeout/error. Tests: group `rows 43, 29`. | Done 2026-12-19. |
| 30 | Delayed / debounced reaction | MX `autorun(delay:)`, `reaction(delay:)`, GX `debounce`/`interval` workers | Have | `listen(..., debounce: 300.ms)` / `reaction(..., debounce:)`: one call with the value before the burst and the last one. Tests: `packages/lucia/test/store_features_test.dart` (*debounce reports the burst once*). | |
| 31 | React to many sources at once | GX `everAll`, MX autorun | Have | `effect` tracks every store it reads | |

## C. Async data

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 32 | Loading / data / error type with previous data | RP AsyncValue, SG AsyncState, MX ObservableFuture, GX RxStatus | Have | `Async<T>` (FR-05, `core/async.dart:12`) | |
| 33 | Empty state builder | GX `obx(onEmpty:)` | Have | `when(empty:)` (FR-41) | |
| 34 | Keep showing data while reloading (`skipLoadingOnRefresh`, `skipLoadingOnReload`, `skipError`) | RP (default on), SG `AsyncState.isRefreshing` | Have | `when(..., keepData: true)` and `refreshing: (data) => ...` (`core/async.dart`); errors still go to `error`. Default stays `false` (no behaviour break). Tests: group `rows 34, 37, 38`; guide §3. | Done 2026-12-19. |
| 35 | `maybeWhen` / `whenOrNull` / `map` / `maybeMap` | RP | Have | `whenOrNull`, `maybeWhen(orElse:)`, `map`, `maybeMap(orElse:)` on `Async` (`core/async.dart`). Tests: `packages/lucia/test/async_streams_test.dart` group `row 35`; guide §3. | Done 2026-12-19. |
| 36 | Map the data (`whenData`) | RP | Have | `Async.mapData` keeps loading/error/kept data and progress; a throwing convert becomes `AsyncError`. Tests: group `row 36`. | Done 2026-12-19. |
| 37 | `hasValue`, `requireValue`, `error`, `stackTrace` on the base type | RP, SG | Have | `hasData`, `requireData` (rethrows a first-load error, `StateError` while loading), `error`, `stackTrace` on `Async`. Tests: group `rows 34, 37, 38`. | Done 2026-12-19. |
| 38 | `isRefreshing` / `isReloading` | RP, SG | Have | `Async.isRefreshing` (loading with kept data). Tests: group `rows 34, 37, 38`. | Done 2026-12-19. |
| 39 | `AsyncValue.guard` | RP | Have | `static Future<Async<T>> Async.guard(fetch)`. Tests: group `row 39`. | Done 2026-12-19. |
| 40 | Progress while loading | RP `AsyncLoading.progress` | Have | `AsyncLoading.progress`, `Async.progress`, `loadWithProgress((report) => ...)` on `AsyncStore` (public on `AsyncCell`, repeated by `reload`); stale reports dropped. Tests: group `row 40`. | Done 2026-12-19. |
| 41 | "Retrying" flag | RP `AsyncValue.retrying` | Have | `AsyncLoading.attempt` (0 first try, 1.. retries, set by `load` before each retry wait when `RetryPolicy(showAttempts: true)`; off by default so FR-24's one-quiet-loading contract holds), `Async.isRetrying`; kept by `mapData` and progress reports. Tests: group `row 41`. | Done 2026-12-19. |
| 42 | Automatic retry with backoff | RP 3 | Have | `RetryPolicy` (FR-24, opt-in) | |
| 43 | Await the data (`provider.future`) | RP | Have | `asyncStore.future` (extension `AsyncStoreFuture`, `core/async_extras.dart`): data now → value, error now → throws, loading → next data/error, disposed → `StateError`. Tests: group `rows 43, 29`. | Done 2026-12-19. |
| 44 | **Stream into state** | RP `StreamProvider`/`StreamNotifier`, BL `emit.forEach`, MX `ObservableStream`, SG `StreamSignal`/`connect`, GX `bindStream`, PR `StreamProvider` | Have | `AsyncCell.stream(() => s)` (reload reopens), protected `listenTo(stream)` on `AsyncStore` (public on `AsyncCell`; newest source wins: listenTo/load cancel the previous stream), protected `subscribe(stream, onData, onError:, onDone:)` on `Store` returning a cancellable subscription. All run in a store run (named changes, cancelled on dispose). Tests: group `row 44`. | Done 2026-12-19. |
| 45 | **State as a stream** | BL `bloc.stream`, SG `toStream`, GX `rx.stream`/`listen`, RX `onChange` | Have | `readable.stream` (extension `ReadableStream`, `core/streams.dart`) on every store and `Derived`: broadcast, one shared stream, async delivery, batch-aware, closes on dispose, no store field (Expando) and no listener while unlistened. Tests: group `row 45`. | Done 2026-12-19. |
| 46 | Future into state in one line | RP FutureProvider, SG FutureSignal, MX ObservableFuture | Have | `AsyncCell()..load(fetch)` (FR-77) | |
| 47 | Mutations (idle / pending / success / error, reset) | RP 3 `Mutation` | Have | `Mutation<T>` (FR-23) | |
| 48 | Concurrency per handler: concurrent, sequential, droppable, restartable | BL bloc_concurrency | Have | FR-06 (concurrent is the default for methods) | |
| 49 | Debounce / throttle | BL transformers, GX workers | Have | FR-18 | |
| 50 | Global default concurrency | BL `Bloc.transformer` | Have | `Lucia.defaultConcurrency = Concurrency.sequential` (also `droppable`, `restartable`, default `concurrent`) for a store's async `action(...)` calls with the same name; keeps each call's typed result (`core/hooks.dart` `_laneAction`). Tests: `packages/lucia/test/store_features_test.dart` (group *default concurrency*). Per call: `action(name, body, concurrency: Concurrency.droppable)` wins over the default. | |
| 51 | Cancel on dispose / `mounted` | RP `ref.mounted`, BL `isClosed` | Have | FR-07, `isDisposed` | |
| 52 | Async initialisation of a dependency | GX `Get.putAsync`, RP `ref.watch(x.future)` | Have | `await dbStore.future` (row 43) or `AsyncDerived` (row 24). | Done 2026-12-19. |
| 53 | Pause updates when hidden | RP 3 | Have | FR-25 (`TickerMode`) | |

## D. Providing, scoping, lifecycle

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 54 | Tree scoping, lazy create, dispose on removal | PR, BL, RP | Have | `Scope` (FR-08) | |
| 55 | Provide an existing instance | PR/BL `.value` | Have | `Scope.value` (FR-21) | |
| 56 | Several in one widget | PR MultiProvider, BL MultiBlocProvider / MultiRepositoryProvider | Have | `Scope(create: [...])` | |
| 57 | Plain repositories / services | BL RepositoryProvider, PR Provider | Have | `Scope` accepts any object | |
| 58 | Declared once, never "not found" | RP providers, GX `Get.find`, SG global signals | Have | `StoreRef` (FR-70) | |
| 59 | Access without `BuildContext` | GX `Get.find`, RP container | Have | `StoreRef.read()` | |
| 60 | Store depends on another store | RP `ref.watch`, PR ProxyProvider, BL constructor injection | Have | `Scope.read()` (FR-13), `StoreRef.read()` | |
| 61 | Re-create a dependent when its dependency changes | PR ProxyProvider `update`, RP provider rebuild | Have | `DerivedStore(() => CartStore(auth.state))`: makes the object on first read and again after a store `create` read changes, disposing the old one and notifying readers (`core/reactive_extras.dart`). Works as a `StoreRef` or `Scope` factory. Tests: `packages/lucia/test/store_features_test.dart` (group *DerivedStore*). | |
| 62 | Families (one per key) | RP `.family`, SG `SignalContainer` | Have | `Family`, `Scope` one-parameter factory (FR-22), `StoreRef.family` (FR-74) | |
| 63 | Auto-dispose when unused | RP autoDispose, SG autoDispose, GX SmartManagement | Have | `autoDispose: true` (FR-74), `Scope` disposal | |
| 64 | Keep alive for a while after the last listener | RP `ref.keepAlive()` + timer, riverpod persist cache time | Have | `StoreRef(create, keepFor: Duration(minutes: 1))` and `StoreRef.family(..., keepFor:)`: kept that long after the last listener (implies `autoDispose`) (`core/store_ref.dart`). Tests: `packages/lucia/test/store_features_test.dart` (group *StoreRef keepFor*). | |
| 65 | Hooks when listeners come and go | RP `onCancel` / `onResume` / `onAddListener` | Have | `StoreHooks.onActive()` / `onIdle()` on first listener / last listener (`core/hooks.dart`, called from `_StoreCore` only for stores with the hook flag). Tests: `packages/lucia/test/store_features_test.dart` (*onActive / onIdle ...*). | |
| 66 | Lifecycle `onInit` / `onReady` / `onClose` | GX, RP build, BL `close` | Have | constructor / `onReady` (FR-42) / `dispose` | |
| 67 | Dispose resources with the store | RP `ref.onDispose` | Have | `own(...)` (`core/store.dart:188`) | |
| 68 | Overrides for tests or a subtree | RP overrides, PR, BL | Have | `Scope.override`, `RefOverride` (`flutter_lucia/src/scope.dart:124`) | |
| 69 | Eager creation (`lazy: false`) | PR, BL, GX `Get.put` | Have | `Scope(create: [...], lazy: false)` (`flutter_lucia/src/scope.dart`, guide section 2); no-argument factories only, skipped under `Scope.override`. | |
| 70 | Custom dispose for objects that are not `Disposable` | PR `dispose:`, GX `onClose` | Have | `owned(Db.open, (db) => db.close())` in `Scope(create: [...])` (`flutter_lucia/src/owned.dart`): runs only if the object was created. | |
| 71 | Two instances of the same type side by side | GX `tag:`, RP separate providers | Have | `StoreRef(CartStore.new, tag: 'wishlist')`: separate app-wide instance, and in one `Scope(create: [cart.create, wishlist.create])` each ref finds its own store (`ref.of(context)`, `ref.read()`); lookup by type alone still finds the untagged one (`core/store_ref.dart`, `flutter_lucia/lib/src/scope.dart`). Tests: `packages/flutter_lucia/test/store_ref_tag_test.dart`, `packages/lucia/test/store_features_test.dart`. | |
| 72 | Re-create after delete (`fenix`, `permanent`) | GX | Have | `StoreRef.reset()` then next read re-creates | |
| 73 | Is it created? | RP `ref.exists`, GX `isRegistered` | Have | `StoreRef.hasInstance` | |
| 74 | Stores per route (Bindings) | GX Bindings | Have | `Screen(stores: [...])` (FR-59) | |
| 75 | Local widget state auto-disposed | SG `SignalsMixin.createSignal`, hooks `useState` | Have | `mixin CellsState` (`cell`, `listCell`, `setCell`, `mapCell`, `own`) disposes with the State; with `WatchStatefulWidget` its `build` is tracked. | |

## E. Flutter widgets

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 76 | Auto-tracked rebuild widget | GX Obx, MX Observer, SG Watch, RP Consumer | Have | `Watch` (FR-09) | |
| 77 | Rebuild the whole widget without a wrapper | PR `context.watch`, BL `context.watch`, RP `ConsumerWidget` + `ref.watch`, SG `signal.watch(context)` | Have | `WatchWidget` (one element, no State) and `WatchStatefulWidget` (`flutter_lucia/src/watch_widget.dart`); rebuild counts equal `Watch`'s (`test/watch_widget_test.dart`). | |
| 78 | Rebuild only for one field | PR Selector, BL BlocSelector, RP select, SG select | Have | `select` (FR-10) | |
| 79 | `buildWhen(previous, next)` | BL | Have | `WatchWhen<T>(select:, when: (previous, next) => ..., builder:)` (`flutter_lucia/src/watch_when.dart`). | |
| 80 | `child:` subtree that does not rebuild | PR Consumer, RP Consumer, FL `ValueListenableBuilder`/`AnimatedBuilder` | Have | `Watch.child((context, child) => ..., child: heavy)`; the child is built once. | |
| 81 | Side effects in the tree (listener) | BL BlocListener, RP `ref.listen`, SG SignalEffect, MX ReactionBuilder | Have | `React` (FR-11) | |
| 82 | Builder + listener in one | BL BlocConsumer | Have | `React` + `Watch` | |
| 83 | Listen to several sources | BL MultiBlocListener | Have | `React(watch: (c) => (a.state, b.state), ...)` | |
| 84 | Expose as `ValueListenable` | SG `toValueNotifier`, FL | Have | `store.listenable` (FR-29) | |
| 85 | Track a Flutter `Listenable` / `ValueNotifier` / `ChangeNotifier` | SG `valueListenable.toSignal()`, PR ListenableProvider, FL ListenableBuilder | Have | `listenable.watch(context)` inside `Watch` / `WatchWidget` (`ListenableWatch`, `ValueListenableWatch`); unwatched listenables are released after each build. | |
| 86 | Text field binding | GX (manual), SG (manual) | Have | `TextCell` (`flutter_lucia/src/text_cell.dart`) | |
| 87 | Hot reload keeps state | all | Have | `Watch.reassemble`, Derived reassemble (`watch.dart:88`) | |
| 88 | State restoration after process death | FL `RestorationMixin` / `RestorableValue` | Have | `with Restore<T>` (`restoreKey`, `toRestorable`, `fromRestorable`) + `RestoreStores(restorationId:, stores:, child:)` over `RestorationMixin` (`flutter_lucia/src/restore.dart`); tested with `tester.restartAndRestore()`. | |
| 89 | Animated builder on reactive values | SG `SignalAnimatedBuilder` | Have | `AnimatedBuilder(animation: store.listenable, ...)` | |
| 90 | Reactive paint without rebuild | SG `render/paint.dart` | Have | `WatchPaint(paint: (canvas, size) => ...)` repaints on tracked reads, no rebuild. | |
| 91 | Warn when a reactive widget reads nothing | MX `warnWhenNoObservables` | Have | Debug-only: `Watch` / `WatchWidget` whose first build reads no store or `listenable.watch` logs one warning per widget type (`TrackedCore`, hook `debugTrackerReadNothing`). | |

## F. Persistence and undo

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 92 | Persist a store | BL HydratedBloc, RP 3 persist, SG persisted signals, RX redux_persist, GX GetStorage | Have | `with Persist<T>`, `PersistedCell` (FR-26, `core/persist.dart`) | |
| 93 | Per-instance key | BL `id` / `storagePrefix` | Have | `persistKey` getter | |
| 94 | Persist async data, offline-first (`isFromCache`) | RP 3 persist on `AsyncNotifier` | Have | `PersistedAsyncStore` / `PersistedAsyncCell`, `AsyncData.fromCache`, `isFromCache` (`core/persist_async.dart`; `test/persist_features_test.dart` 'offline async data'). | |
| 95 | Cache expiry | RP `StorageCacheTime` | Have | `persistMaxAge`, `persistExpiresAt(state)`; `PersistedCell(maxAge:, expiresAt:)`; collections `persistMaxAge:` (`test/persist_features_test.dart` 'expiry'). | |
| 96 | Schema version / migration | RP `destroyKey` | Have | `persistVersion` + stepwise `migrate(fromVersion, json)`; `PersistedCell(version:, migrate:)`; collections too (`test/persist_features_test.dart` 'versions and migration'). | |
| 97 | Encrypted storage | BL `HydratedAesCipher` | Have | `StorageCipher` + `CipherStorage` (`storage/cipher_storage.dart`); no cipher shipped (SDK has none, FR-78): the user brings one (`test/persist_features_test.dart` 'CipherStorage'). | |
| 98 | Web storage backend | BL hydrated (web), SG persisted, GX GetStorage | Have | `WebStorage` over `localStorage` via `dart:js_interop` (no package:web needed), `openStorage()`, `storageInAppData()`, and `FileStorage` on web in flutter_lucia is backed by it (`test/web_storage_test.dart` in Chrome; JS compile has no dart:io). `IndexedDbStorage` / `openStorage(web: WebBackend.indexedDb)` for large data (tested in Chrome, 6 MB values). | |
| 99 | Clear all saved state | BL `storage.clear()`, GX `erase()` | Have | `Lucia.clearPersisted()` and `storage.clear()` (extension; `ClearableStorage` implemented by Memory/File/Web/IndexedDb/Cipher storages; a new method on `LuciaStorage` itself would break custom storages) (`test/persist_features_test.dart` 'clear', `test/io_storage_test.dart`, `test/web_storage_test.dart`). | |
| 100 | Undo / redo | BL replay_bloc, SG ChangeStack, RX time travel | Have | `with Undo<T>` (FR-27) | |
| 101 | History limit, `clearHistory` | BL replay_bloc | Have | `historyLimit`, `clearHistory()` (`core/extras.dart`) | |
| 102 | Skip some states in history (`shouldReplay`) | BL replay_bloc | Have | `@override bool keepInHistory(T state)` on `Undo` (`core/extras.dart`). Tests: `packages/lucia/test/store_features_test.dart` (*Undo.keepInHistory skips passing states*). | |
| 103 | Undo / persist on collections | SG (ListSignal + ChangeStack) | Have | `ListCell/SetCell/MapCell.persisted(...)` and `.undoable(...)` with `undo/redo/canUndo/canRedo/clearHistory/clearPersisted` (`core/persist_collections.dart`; `test/persist_features_test.dart` 'collection cells'). Constructor option form `ListCell(persistKey:)` is impossible without an API break (optional positional + named), so named constructors are used. Undo keeps one copy plus a small per-step diff.| |

## G. Seeing what happens

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 104 | Global observer (create, change, error, dispose) | BL BlocObserver, RP ProviderObserver, SG SignalsObserver, MX spy | Have | `LuciaObserver` (FR-14, FR-40) | |
| 105 | Observer event for actions that change nothing | BL `onEvent`, RX middleware | Have | `LuciaObserver.onAction(store, name, data)` called when `action(...)` starts (store null for `Lucia.action`), forwarded by `MultiObserver` (`core/observer.dart`). Tests: `packages/lucia/test/store_features_test.dart` (group *observer onAction*). | |
| 106 | Middleware / interceptor that can change or block a change | RX middleware, MX `intercept` | Have | Per store: `StoreHooks.intercept(previous, next)` (return `previous` to block). Global: `Lucia.addInterceptor((store, previous, next) => ...)` returning a `Disposable` (`core/hooks.dart`); part of `_slowSet`, so zero cost while none is registered. In-place collection calls, undo/redo and time travel are not intercepted. Tests: `packages/lucia/test/store_features_test.dart` (group *interceptors*). | |
| 107 | Time travel | RX devtools | Have | `TransitionLog.jumpTo` (FR-32) | |
| 108 | DevTools extension | RP, SG, RX remote devtools | Have | `devtools_extension/` (FR-33) | |
| 109 | Export and re-import a session | RX remote devtools | Have | `TransitionLog.fromJson(json, stores: [...])` matches entries by `label` (now exported by `toJson`) or type name, decodes `Persist` values with `fromJson`, then `jumpTo(i)` (`core/log.dart`, `core/hooks.dart` `_importLog`). Tests: `packages/lucia/test/store_features_test.dart` (*TransitionLog.fromJson ...*). | |
| 110 | Logging | GX `Get.log`, BL via observer | Have | `Lucia.logger` (FR-46) | |
| 111 | Analytics and crash hooks | none built in | Have | FR-47, FR-48 (Lucia-only extra) | |
| 112 | IDE lints and quick fixes | RP riverpod_lint, BL bloc_lint | Have | `lucia_lint` (FR-76) | |
| 113 | Code generation | RP riverpod_generator, MX mobx_codegen | By design | NFR-01: no codegen; `StoreRef`, `.cell` and tear-offs give the same brevity. | |

## H. Testing

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 114 | Unit-test helper for emitted states | BL `blocTest` | Have | `storeTest` (FR-15) | |
| 115 | `seed`, `skip`, `wait`, `errors`, `verify` | BL | Have | FR-28, FR-34 | |
| 116 | Drive a store through fixed states | BL `whenListen` | Have | `whenStates` (`lucia_test.dart:295`) | |
| 117 | Fake / mock stores in widget tests | BL MockBloc, RP overrides | Have | `Scope.override`, subclass stores | |
| 118 | Container without widgets | RP `ProviderContainer.test` | Have | `StoreRef.read()`, `StoreRef.resetAll()`, `disposeStoresAfterEachTest()` | |
| 119 | Stream matchers (`emitsInOrder`) | BL | Have | `expect(store.stream, emitsInOrder([...]))` works with plain `package:test` matchers (row 45); tested in `packages/lucia/test/async_streams_test.dart` and guide §3 snippet. | Done 2026-12-19. |
| 120 | Recording fakes for services | none | Have | `RecordingAnalytics`, `RecordingCrashes`, `FakeTransport` (Lucia-only extra) | |

## I. App toolkit (mostly GetX)

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal |
|---|---|---|---|---|---|
| 121 | Routing | GX | Have | `lucia_router` (FR-54..68) | |
| 122 | Route guards / middleware | GX GetMiddleware | Have | `guard:` (FR-58) | |
| 123 | Dialogs, sheets, snack bars without context | GX | Have | `nav.dialog`, `nav.sheet`, `nav.snack` (FR-61) | |
| 124 | Typed route arguments | GX `Get.arguments` (untyped) | Have | `Screen1`..`Screen3`, `Param` (FR-54) | |
| 125 | HTTP client with interceptors, retry, cache | GX GetConnect | Have | `lucia_net` (FR-51..53) | |
| 126 | Upload / download progress, cancel | GX GetConnect | Have | `Progress`, `CancelToken` (`lucia_net`) | |
| 127 | WebSocket client | GX GetSocket | Have | `net.socket(path)` → `NetSocket` (dart:io / browser WebSocket via js_interop), reconnect with RetryPolicy backoff, `messages`/`json`/`typed`, offline send queue, `state` store; tests `packages/lucia_net/test/socket_test.dart` (12). | `net.socket('/live')` → `NetSocket` (`Stream<String> messages`, `send`, auto-reconnect with `RetryPolicy`); `dart:io` and `package:web` transports. Pairs with row 44: `AsyncCell.stream(() => net.socket('/prices').messages)`. |
| 128 | Key-value storage | GX GetStorage | Have | `PersistedCell`, `LuciaStorage` | |
| 129 | Theme switching | GX `changeTheme`, `isDarkMode` | Have | `final theme = ThemeMode.system.cell;` + `Watch((c) => MaterialApp(themeMode: theme.value))` (pattern, 2 lines) | |
| 130 | Translations (`'hello'.tr`, `changeLocale`) | GX | Have | `Translations({'en': {...}, 'hi': {...}})` in `packages/lucia/lib/src/core/translations.dart`: `t('hello', {'name': x})`, `t.plural('items', n)` (`.zero/.one/.other`, `{n}`), fallback language, base-language fallback (`pt_BR` to `pt`). `Lucia.locale` is a `Cell<String>` (lazy static); a `Watch` calling `t(...)` rebuilds on change. `'pt-BR'.toLocale()` feeds `MaterialApp.locale`, so `gen-l10n` works alongside. Evidence: `packages/lucia/test/translations_test.dart`, `packages/flutter_lucia/test/forms_test.dart`; 2-language app is 6 lines vs GetX 10 (and no `GetMaterialApp` needed). | guide section 13 |
| 131 | Validators / form state | GX GetUtils (`isEmail`, ...) | Have | `TextCell(validate:, validateOn: ValidateOn.change/submit)` with `error` and `isValid`; `Validators` (`required`, `email`, `minLength`, `maxLength`, `pattern`, `sameAs`, `all`); `FormCells([...])` with `isValid`, `errors`, `isSubmitting`, `validate()`, `submit(fn)`, `reset()` in `packages/flutter_lucia/lib/src/forms.dart`. Evidence: `packages/flutter_lucia/test/forms_test.dart`. Login form (email, password, submit, screen with Material fields): Lucia 21 lines, GetX 31, Flutter `Form` 39. | guide section 13 |
| 132 | Screen size / platform without context | GX `Get.width`, `GetPlatform`, `GetResponsiveView` | Have | `LuciaScreen.size` / `LuciaScreen.pixelRatio` (`Readable`, from the first view, updated on metrics change); tracked in `Watch`. | |
| 133 | Environment flag | none (GX none) | Have | `Lucia.env` (FR-45) | |
| 134 | App directories without plugins | (path_provider elsewhere) | Have | `lucia_paths` | |
| 135 | Context-free navigation | GX `Get.to` | Have | `nav.go` (FR-55) | |
| 136 | Local + global observers stacking | BL/RP single observer | Have | `Lucia.addObserver`, `MultiObserver` | |
| 137 | Web support | all | Have | `lucia_router` web, `lucia_net` web client | (persistence gap: row 98) |
| 138 | Context lookup for any type | PR `context.read<T>()`, BL | Have | `context.of<T>()` (`scope.dart:570`) | |
| 139 | Single global store | RX | By design | One store per feature; `StoreRef` gives global access where wanted. | |

## J. Server data, forms and tooling (added 2026-12-19; details and evidence in `RIVAL_GAPS.md`)

| # | Feature | Libraries | Lucia | Evidence / gap | Proposal (Lucia style) |
|---|---|---|---|---|---|
| 140 | Data cached per key, shared fetch, stale time | TanStack Query, RP family | Have | `CachedQuery` / `QueryCell` (`lucia/lib/src/data/query.dart`), `data_test.dart` | |
| 141 | Refetch on app resume / network reconnect | TanStack | Have | `CachedQuery.refetchStale`, `RefetchOnResume` (`flutter_lucia/lib/src/refetch.dart`) | |
| 142 | Polling while visible | TanStack, RP (by hand) | Have | `CachedQuery(refetchEvery:)` | |
| 143 | Invalidate by predicate, prefetch, set cache data | TanStack, RP `invalidate` | Have | `invalidate(where)`, `prefetch`, `setData`, `updateAll` | |
| 144 | Cache entries collected after a while unused | TanStack `gcTime`, RP keepAlive | Have | `CachedQuery(keepFor:)` | |
| 145 | Optimistic update with rollback | TanStack, RP mutations | Have | `QueryCell.optimistic`, `Mutation.runOptimistic` (`data/optimistic.dart`) | |
| 146 | Infinite list (pages, load more, retry, refresh) | TanStack infinite query, infinite_scroll_pagination | Have | `PagedCell` + `PageResult` (`data/paged.dart`) | |
| 147 | Offline write queue kept across restarts | TanStack paused mutations | Have | `SyncQueue` (`data/sync_queue.dart`) | |
| 148 | Server error shown on a field | Flutter `forceErrorText`, reactive_forms | Have | `TextCell.showError` | |
| 149 | Form dirty state / mark saved | reactive_forms, flutter_form_builder | Have | `FormCells.isDirty`, `markSaved` | |
| 150 | Async validator with debounce | reactive_forms | Partial | `debounced` + `showError` by hand (~6 lines) | |
| 151 | Editor assists (wrap with builder, convert widget) | bloc VS Code ext, riverpod_lint | Have | `WrapWithWatch`, `ConvertToWatchWidget` (`lucia_lint/lib/src/assists.dart`) | |
| 152 | VS Code snippets | bloc / Riverpod snippet extensions | Have | `tools/vscode/lucia.code-snippets` | |
| 153 | Migration guides from GetX, Riverpod, Provider, MobX | (docs) | Have | `doc/migrate_from_*.md`, compiled by `docs_test` | |
| 154 | Token refresh single-flight | dio `QueuedInterceptor` | Have | `AuthInterceptor` (`lucia_net`) | |
| 155 | Cancel tokens, mock transport, multipart | dio, http | Have | `CancelToken`, `FakeTransport`, `FormFile` | |
| 156 | Stale cache when offline | dio_cache_interceptor | Have | `Net(staleWhenOffline:)` | |
| 157 | Plural / placeholder translations | GetX | Have | `Translations.plural`, `t(key, args)` | |
| 158 | Work off the UI isolate | Flutter `compute` | Have | `load(() => Isolate.run(...))` in any store | |
| 159 | Re-fetch when an input changes | RP, signals `computedAsync` | Have | `AsyncDerived` | |
| 160 | Migration guide from BLoC | (docs) | Have | `doc/migrating-from-bloc.md` | |

Left (see `RIVAL_GAPS.md`): a DevTools panel for `CachedQuery`, request dedupe inside `Net`,
state_beacon's buffered / timestamped beacons.

---

## K. gRPC: lucia_grpc against package:grpc (added 2026-12-20; client side only; not in the 160-row summary)

`lucia_grpc` (spec `doc/grpc_spec.md`, FR-GRPC-01..33) against `package:grpc` 5.2.1, the Dart team's client. Tests: `packages/lucia_grpc/test/` (VM and Chrome); interop and speed: `~/Desktop/Lucia/benchmarks/grpc` (SCORECARD section 16).

| # | Feature | package:grpc | lucia_grpc | Evidence / gap |
|---|---|---|---|---|
| G1 | Unary, server-, client-streaming and bidi calls | Have | Have | FR-GRPC-03; `lucia-grpc-comparison` runs all four against the official server |
| G2 | protoc-generated messages | Have (`protobuf` runtime dep) | Have, no `protobuf` dep in the client (`Method.proto(path, Reply.fromBuffer)`) | FR-GRPC-01 |
| G3 | Client stubs | Generated (`--dart_out=grpc:`) | Partial: hand-written, one `Method` + one line per RPC | FR-GRPC-02; counted in the ergonomics row below (client class included) |
| G4 | Metadata, headers, trailers, `-bin` keys | Have | Have | FR-GRPC-05 |
| G5 | Status codes, `grpc-message`, status details | Have (`GrpcError.details` decoded with protobuf) | Have (`statusDetails` as type URL + bytes, decode with your class) | FR-GRPC-06 |
| G6 | Deadlines | Have | Have, also across retries | FR-GRPC-07; late-by row in SCORECARD 16 |
| G7 | Cancel | `call.cancel()` | `cancel()`, `CancelToken` (shared with lucia_net), subscription cancel, store task restart / dispose | FR-GRPC-08 |
| G8 | Retries with backoff, transparent retry of unprocessed calls | Missing | Have (`RetryPolicy`, pushback trailer) | FR-GRPC-09 |
| G9 | Interceptors | Have (`ClientInterceptor`) | Have (`GrpcInterceptor`: `onCall`, `onError` with retry-once, `onDone`; `.metadata` one-liner) | FR-GRPC-20 |
| G10 | gzip, custom codecs | Have | Have | FR-GRPC-11 |
| G11 | Keepalive, reconnect backoff, connection state | Have (state stream) | Have (state is a Lucia store) | FR-GRPC-17, 18 |
| G12 | TLS with ALPN, h2c | Have | Have | FR-GRPC-16 |
| G13 | gRPC-Web in the browser | Have (XHR, `application/grpc-web+proto`) | Have (`fetch` with a streamed body + `AbortController`; binary and `grpc-web-text`) | FR-GRPC-30; `test/web_grpc_test.dart` in Chrome |
| G14 | One channel line for native and web | `GrpcOrGrpcWebClientChannel` | `platformChannel(host, webUrl:)` | FR-GRPC-33 |
| G15 | A call as a store, cancelled with the store / on input change | Missing (by hand around Riverpod/BLoC) | Have (`GrpcCell`, `GrpcStreamCell`) | FR-GRPC-31, 32 |
| G16 | Logging, redaction, crash reports | Missing | Have (`Lucia.logger`, tag `grpc`, `Lucia.recordError` for bug codes) | FR-GRPC-21 |
| G17 | Third-party dependencies | 10 (async, crypto, fixnum, googleapis_auth, meta, http, http2, protobuf, clock, web) | 0 (SDK + Lucia packages) | pubspecs |
| G18 | HTTP CONNECT proxy | Have | Missing (v0.1) | spec section 2 |
| G19 | Unix domain sockets | Have | Missing (v0.1) | spec section 2 |
| G20 | Google auth helpers (`googleapis_auth`) | Have | By design: an interceptor adds any token | spec section 2 |
| G21 | Server side (services, handlers) | Have | By design: client only | spec section 2 |
| G22 | Client-streaming / bidi over gRPC-Web | Same browser limit (requests sent in one body, no interleaving) | Same | protocol limit, stated in README |

## Ergonomics: where another library needs fewer lines

Recounted 2026-12-19 against the APIs in the code today (same method as before: lines of app code for
the task, formatted by `dart format`, shortest other library per task). Earlier table: Lucia longer in
8 of 10. Now: **longer in 1, same in 6, shorter in 3.** 2026-12-19 (simple): 3 tasks added below;
of 13, **longer in 1, same in 6, shorter in 6.** 2026-12-19 (ergo): `AsyncRefresh` and `CellBuilder` added; of 13, **longer in 0, same in 6, shorter in 7.** The 5 other "Same" tasks are 1 line (or 0 extra lines) on both sides, so no API can make them shorter.

| Task | Shortest elsewhere | Lucia today (where in the code) | Result |
|---|---|---|---|
| Show a live Firestore / socket stream | RP: `final orders = StreamProvider((ref) => repo.watch());` (1 line) | `final orders = AsyncCell.stream(() => repo.watch());` (1 line; `async.dart` `AsyncCell.stream`) | Same |
| Pull-to-refresh keeps the list visible | SG: `futureSignal` + `RefreshIndicator(onRefresh: orders.refresh, child: orders.value.map(...))` in a `SignalWidget`: 13 lines (RP 15, MobX 23, GX 29, BLoC 31, PR 31, Redux 42; recounted 2026-12-19 ergo, real code in `lucia-comparison/lib/ergo_refresh/`) | `AsyncRefresh(orders, loading: ..., error: ..., data: ...)` in a plain `StatelessWidget`: 11 lines, 7 with the default spinner and error text (`flutter_lucia` `async_refresh.dart`; keeps data, own pull indicator, no Material import). Before: `RefreshIndicator` + `when(..., keepData: true)` in a `WatchWidget`, 14 | **Shorter by 2** (the `keepData` default is unchanged) |
| Detail page re-fetches when the selected id changes | RP: `FutureProvider((ref) => api.get(ref.watch(idProvider)))` (1 line) | `AsyncDerived(() => id.state, api.get)` (1 line; `async_extras.dart`) | Same (shorter in characters) |
| Rebuild a widget from a store | PR: `final n = context.watch<Counter>().state;` in a `StatelessWidget` (no wrapper) | `extends WatchWidget` instead of `StatelessWidget`, then `final n = context.of<Counter>().state;` (no wrapper; `watch_widget.dart`) | Same |
| React with previous value in a store | GX: `ever(auth, (u) => ...)` (1 line) | `listen(() => auth.state, (was, now) => ...)` (1 line; `store.dart` `Store.listen`) | Same, and Lucia also gets the previous value |
| Debounced search watcher | GX: `debounce(query, search, time: 300.ms)` (1 line) | `listen(() => query.state, (_, q) => search(q), debounce: 300.ms)` (1 line; `Store.listen`) | Same |
| Local counter in a widget | GX: `ObxValue((count) => ..., 0.obs)`: 7 lines, but `0.obs` is made again on every parent build, so the count resets and the old Rx is never closed. Correct versions: PR `ChangeNotifierProvider` + `Consumer` 9, BLoC 13, MobX 15, SG `SignalStatefulWidget` + `dispose` 18 (`SignalsMixin` is deprecated) (`lucia-comparison/lib/ergo_counter/`) | `CellBuilder(0, (context, count) => ...)`: 7 lines, kept across parent rebuilds and disposed (`flutter_lucia` `cell_builder.dart`). Before: `WatchStatefulWidget` + `CellsState`, 13 | Same lines as GetX `ObxValue` (which loses the count); shorter than every correct version |
| Translate a string | GX: `'hello'.tr` | `t('hello')`; 2-language app 6 lines vs GetX 10 | Shorter |
| Validate an e-mail field | GX: `GetUtils.isEmail(s)` | `TextCell(validate: Validators.email())`; login form 21 lines vs GetX 31, Flutter 39 | Shorter |
| Await data in another provider | RP: `await ref.watch(userProvider.future)` | `await userStore.future` (`async_extras.dart`) | Shorter |
| Keep one value across restarts | GX: `await GetStorage.init();` in `main`, then `box.read`/`box.write` around an `.obs` (BLoC: `HydratedBloc.storage = await HydratedStorage.build(...)` + a `HydratedCubit`; RP: experimental `persist` + sqflite storage) | `final n = PersistedCell('n', 0);` and nothing at startup: the default storage opens on first read (`persist.dart` `_defaultStorage`) | Shorter (1 line, 0 setup lines) |
| Test that a saved value survives a restart | RP: `Storage.inMemory()` override; GX: mock the path_provider channel; BLoC: real `HydratedStorage` on a temp dir | 2 lines, no setup: each test has its own in-memory storage and a new store reads the change at once | Shorter |
| Button showing idle / running / failed for an action | RP: `switch` on `MutationIdle/Pending/Error/Success`; GX: `StateMixin` + `RxStatus` | `m.isRunning ? spinner : Text(m.error == null ? 'Pay' : 'Retry')` (`Mutation.error`, `extras.dart`); no `Async` classes | Shorter |
| gRPC screen: name field, a unary reply and a server stream for the name, cancelled on change and on leaving | package:grpc + Riverpod 3 (`Notifier` + `FutureProvider.autoDispose` with `ref.onDispose(call.cancel)` + `StreamProvider.autoDispose` + `ConsumerWidget`): 44 lines; BLoC (`Cubit` with own load states, cancel in `close`): 62. Generated stub not counted (`lucia-grpc-comparison/ergo/lib/screens/`, `tool/count_lines.py`) | `GrpcCell` + `GrpcStreamCell` owned by a store in `Scope.watch`: 40 lines **including** the hand-written client class (15 lines; lucia_grpc has no generator) | Shorter by 4 than Riverpod, 22 than BLoC (19 shorter than Riverpod without the client class: 25 vs 44) |

Where Lucia already needs fewer lines than everyone: plain store (`0.cell`), concurrency per method,
retry, mutations, undo, time travel, observer + analytics + crash in one place, typed routing with
guards and screen stores, HTTP with retry/cache, tests (`storeTest`, `whenStates`), `StoreRef` with
families and auto-dispose without code generation.

---

## Missing features ranked by how often apps need them

1. **Stream into state** (row 44): Firestore, Supabase realtime, sockets, local database watchers, connectivity, auth state. Needed by most real apps.
2. **Keep data visible while reloading** (row 34): every list with pull-to-refresh or background refresh.
3. **State as a stream** (row 45): interop with stream-based packages, `await store.stream.firstWhere(...)`, stream matchers (row 119).
4. **Rebuild without a wrapper** (row 77): every reactive widget; the most visible ergonomics gap against Provider/BLoC/Riverpod/signals.
5. ~~**Form validation** (row 131)~~ done: every app with sign-in or sign-up.
6. ~~**Translations** (row 130)~~ done: every multi-language app.
7. **Effect cleanup** (row 26): timers, subscriptions and controllers opened from effects.
8. **Await async data** (row 43) and **await a condition** (row 29): splash/start-up flows, dependent loads.
9. **`mapData` / `whenData`** (row 36): derived values from async data.
10. **Track Flutter `Listenable`s** (row 85): scroll-aware headers, animation-driven UI, third-party `ChangeNotifier`s.
11. **Custom equality** (row 4): large models, id-based change detection.
12. **Eager creation** (row 69): auth/session stores that must start at launch.
13. **Persisted async data, offline-first** (row 94). **DONE 2026-12-19.**
14. **Persist versioning / migration** (row 96): the first release that changes a saved model. **DONE 2026-12-19.** **DONE 2026-12-19.**
15. **Web storage backend** (row 98): any web build that persists. **DONE 2026-12-19.**
16. **Per-store `onChange` / `onError` hooks** (row 18).
17. **Observer `onAction`** (row 105): analytics on actions that change nothing.
18. **Middleware / interceptor** (row 106).
19. **Force notify** (row 5): mutable models from other packages.
20. **WebSocket client** (row 127).
21. **Encrypted storage** (row 97): tokens and personal data at rest. **DONE 2026-12-19.**
22. **Cache expiry** (row 95). **DONE 2026-12-19.**
23. **`Watch` child** (row 80).
24. **Loading progress** (row 40).
25. **Undo filter** (row 102).
26. **Collection change details** (row 17): animated lists.
27. **Custom observable source / Atom** (row 20).
28. **Stream matchers in tests** (row 119; comes free with row 45).
29. **Warn on a `Watch` that reads nothing** (row 91).
30. **`onActive` / `onIdle` hooks** (row 65).
31. **Global default concurrency** (row 50).
32. **Context-free screen size** (row 132), **reactive paint** (row 90).

Most valuable partials to finish: `listen` with previous/next + debounce (rows 27, 30), `AsyncDerived`
(row 24), `keepFor` (row 64), `CellsState` (row 75), `untracked` (row 7), `Linked` (row 19),
`Async` getters (rows 35, 37, 38), `ListCell` persist/undo (row 103), `TransitionLog.fromJson` (row 109).
