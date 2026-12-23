# Hot reload / hot restart behaviour across Flutter state-management libraries

Measured 2026-12-19 on 3.50.1 stable, macOS debug, flutter run --machine; hot reload = app.restart fullRestart:false. One app holds all libraries side by side; a Python driver raises values through a service extension, edits the sources, sends hot reload / hot restart through the daemon and reads the widget tree back (one forced frame before every read). No errors and no error log lines appeared in any phase for any library.

Versions: as ~/Desktop/Lucia/benchmarks/comparison/pubspec.lock: flutter_riverpod 3.5.0, flutter_bloc 9.1.4, get 4.7.3, provider 6.1.6, mobx 2.8.1/flutter_mobx 2.5.1, signals_flutter 7.1.0, redux 5.0.0/flutter_redux 0.10.0, get_it 9.3.0/watch_it 2.6.0, flutter_solidart 2.7.4, state_beacon 4.0.0, flutter_hooks 0.21.4, states_rebuilder 6.4.0, async_redux 30.0.0, Lucia path deps. Riverpod codegen rows: riverpod_generator 4.0.10 + build_runner 2.16.2+1 (`build_runner build` run after each edit, as `build_runner watch` would).

Steps: raise (a) by 3 and (b) by 5 → edit the label V1→V2 and hot reload → raise once → edit the store code (increment step 1→10, derived factor ×2→×3) and hot reload → raise once → hot restart → raise once.

Columns:
- **kept**: value after the label-only hot reload equals the value before (UI and model).
- **label**: the new label shows (the widget rebuilt with new code).
- **fires**: raising after reload updates the UI (for derived rows: the derived value follows its source).
- **re-runs**: extra runs of the store constructor / provider body / Notifier.build across the two hot reloads (for derived rows: compute runs with no source change; harmless re-selection in build is counted too). — = nothing to count.
- **code: state kept**: after the code-change hot reload the source state is still there.
- **code: new logic**: after the code-change reload, the next increment uses step 10 (store rows) / the derived value uses ×3 (derived rows).
- **derived new formula at once**: derived rows only, the ×3 shows right after the reload, before any source change.
- **restart clean**: hot restart resets to 0, constructors run once again, no errors, and the next increment works.

| Library | Kind | How it is set up | kept | label | fires | re-runs | code: state kept | code: new logic | derived new formula at once | restart clean |
|---|---|---|---|---|---|---|---|---|---|---|
| Lucia | a global | StoreRef(LuCounter.new) app-wide instance (no Scope); Store class method inc() | yes | yes | yes | 0 | yes | yes | — | yes |
| Lucia | a global (Cell) | top-level Cell(0); inc written inline in the Watch builder | yes | yes | yes | 0 | yes | yes | — | yes |
| Lucia | b scoped | Scope(create: [LuScoped.new]); Store class method inc() | yes | yes | yes | 0 | yes | yes | — | yes |
| Lucia | c derived | top-level Derived(() => luRef.instance.state * 2) | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| Lucia | c derived (named function) | top-level Derived(luDoubled), formula in a named top-level function | yes | yes | yes | 0 | yes | yes | **NO** | yes |
| Lucia | c derived (Store getter) | top-level Derived(() => luRef.instance.doubled), formula in a Store getter | yes | yes | yes | 0 | yes | yes | **NO** | yes |
| Riverpod 3 | a global | NotifierProvider in root ProviderScope; Notifier.inc() | yes | yes | yes | 0 | yes | yes | — | yes |
| Riverpod 3 | b scoped | NotifierProvider(dependencies: []) overridden in nested ProviderScope(overrides: [rpB]) | yes | yes | yes | 0 | yes | yes | — | yes |
| Riverpod 3 | c derived | Provider((ref) => ref.watch(rpA) * 2) | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| Riverpod 3 (codegen @riverpod) | a global | @Riverpod(keepAlive: true) class Notifier in root ProviderScope (build_runner run after each edit) | yes | yes | yes | 1 | **NO** | yes | — | yes |
| Riverpod 3 (codegen @riverpod) | b scoped | @Riverpod(dependencies: []) Notifier overridden in nested ProviderScope | yes | yes | yes | 1 | **NO** | yes | — | yes |
| Riverpod 3 (codegen @riverpod) | c derived | @Riverpod(keepAlive: true) int rgDoubled(Ref ref) => ref.watch(rgCounterProvider) * 2 | yes | yes | yes | 1 | **NO** | yes | yes | yes |
| BLoC/Cubit | a global | Cubit in root BlocProvider(create:) | yes | yes | yes | 0 | yes | yes | — | yes |
| BLoC/Cubit | b scoped | Bloc with on<BlInc>(handler in constructor) in nested BlocProvider | yes | yes | yes | 0 | yes | **NO** | — | yes |
| BLoC/Cubit | c derived | BlocSelector(selector: (s) => s * 2) | yes | yes | yes | 2 | yes | yes | yes | yes |
| GetX | a global | Get.put<GxGlobal>(permanent: true) in main(); Obx | yes | yes | yes | 0 | yes | yes | — | yes |
| GetX | b scoped | final c = Get.put(GxScoped()) inside a page build (classic GetX page pattern) | yes | yes | yes | 2 | yes | yes | — | yes |
| GetX | c derived | getter on GetxController (int get doubled) read in Obx | yes | yes | yes | — | yes | yes | yes | yes |
| Provider | a global | ChangeNotifierProvider at section root | yes | yes | yes | 0 | yes | yes | — | yes |
| Provider | b scoped | nested ChangeNotifierProvider | yes | yes | yes | 0 | yes | yes | — | yes |
| Provider | c derived | ProxyProvider<PvCounter, PvDoubled>(update: ...) | yes | yes | yes | 2 | yes | yes | yes | yes |
| MobX (Observable, no codegen) | a global | top-level store: Observable + late final Action(() {...}) | yes | yes | yes | 0 | yes | **NO** | — | yes |
| MobX (Observable, no codegen) | b scoped | same store class owned by a State | yes | yes | yes | 0 | yes | **NO** | — | yes |
| MobX (Observable, no codegen) | c derived | late final Computed(() => count * 2) on the global store | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| signals | a global | top-level signal(0); inc inline in SignalBuilder | yes | yes | yes | 0 | yes | yes | — | yes |
| signals | b scoped | signal(0) owned by SignalStatefulWidget State | yes | yes | yes | 0 | yes | yes | — | yes |
| signals | c derived | top-level computed(() => sgA.value * 2) | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| Redux | a global | top-level Store<int>(rdReducer) + StoreProvider; reducer is a top-level function | yes | yes | yes | 0 | yes | yes | — | yes |
| Redux | b scoped | Store<RdB> owned by a State + nested StoreProvider | yes | yes | yes | 0 | yes | yes | — | yes |
| Redux | c derived | StoreConnector(converter: (s) => s.state * 2) | yes | yes | yes | 2 | yes | yes | yes | yes |
| get_it + watch_it | a global | di.registerSingleton in main(); watchValue | yes | yes | yes | 0 | yes | yes | — | yes |
| get_it + watch_it | b scoped | pushScope(init: registerSingleton) inside WatchingWidget.build | yes | yes | yes | 0 | yes | yes | — | yes |
| get_it + watch_it | c derived | watchValue(...) * 2 computed in build (no derived primitive) | yes | yes | yes | — | yes | yes | yes | yes |
| solidart | a global | top-level Signal(0); inc inline in SignalBuilder | yes | yes | yes | 0 | yes | yes | — | yes |
| solidart | b scoped | Signal(0) owned by a State | yes | yes | yes | 0 | yes | yes | — | yes |
| solidart | c derived | top-level Computed(() => sdA.value * 2) | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| state_beacon | a global | top-level Beacon.writable(0); inc inline in builder | yes | yes | yes | 0 | yes | yes | — | yes |
| state_beacon | b scoped | BeaconController via lite_ref Ref.scoped + LiteRefScope | yes | yes | yes | 0 | yes | yes | — | yes |
| state_beacon | c derived | top-level Beacon.derived(() => sbA.value * 2) | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| ValueNotifier | a global | top-level ValueNotifier + ValueListenableBuilder | yes | yes | yes | 0 | yes | yes | — | yes |
| ValueNotifier | b scoped | ValueNotifier owned by a State | yes | yes | yes | 0 | yes | yes | — | yes |
| ValueNotifier | c derived | value * 2 computed in ValueListenableBuilder (no derived primitive) | yes | yes | yes | — | yes | yes | yes | yes |
| flutter_hooks | b scoped | useState(0) in HookWidget | yes | yes | yes | 0 | yes | yes | — | yes |
| flutter_hooks | c derived | useMemoized(() => n * 2, [n.value]) | yes | yes | yes | 0 | yes | yes | **NO** | yes |
| states_rebuilder | a global | top-level RM.inject(() => 0) | yes | yes | yes | 0 | yes | yes | — | yes |
| states_rebuilder | b scoped | srB.inherited(stateOverride: ...) subtree-local state | yes | yes | yes | 0 | yes | yes | — | yes |
| states_rebuilder | c derived | RM.inject(() => srA.state * 2, dependsOn: DependsOn({srA})) | yes | yes | yes | 0 | yes | **NO** | **NO** | yes |
| async_redux | a global | top-level Store<int> + StoreProvider; ReduxAction.reduce() | yes | yes | yes | 0 | yes | yes | — | yes |
| async_redux | b scoped | Store<ArB> owned by a State + nested StoreProvider | yes | yes | yes | 0 | yes | yes | — | yes |
| async_redux | c derived | context.getSelect((s) => s * 2) | yes | yes | yes | 2 | yes | yes | yes | yes |

flutter_hooks has no app-wide store, so it has no (a) row; its derived row is based on the `useState` value.

## What the table shows

- **Every library keeps state on a plain hot reload, keeps listening and resets cleanly on hot restart.** No library raised an error or an "already registered" message. Lucia is level with the rest here, not ahead.
- **Where code lives decides whether a code edit takes effect, not the library.** Dart hot reload swaps method and function bodies, but a closure object created before the reload keeps running its old code. So:
  - Store methods (Lucia `Store.inc`, Cubit, Notifier, ChangeNotifier, GetxController, ReduxAction.reduce, Redux reducer functions) and code written inline in `build` pick up the new code at once, with state kept.
  - Closures created once keep the old code until the object is created again (hot restart): **Lucia `Derived(() => ...)`**, Riverpod `Provider((ref) => ...)` without codegen, MobX `Action(() => ...)` and `Computed`, the Bloc `on<Event>(handler)` registered in the constructor, signals `computed`, solidart `Computed`, state_beacon `Beacon.derived`, states_rebuilder `RM.inject(..., dependsOn:)`.
  - Derived values computed in `build` (BlocSelector, ProxyProvider, StoreConnector, `context.getSelect`, GetX getter, watch_it/ValueNotifier in build) show a new formula right after the reload. `useMemoized` waits until its key changes.
- **Riverpod codegen is the only one that re-runs a provider whose code changed**, and it pays with the state: Notifier state went back to 0 on that reload (it hashes the provider source; `riverpod-3.5.0/lib/src/core/element.dart:609`).
- **GetX `Get.put(Controller())` inside `build`** constructs a new controller on every hot reload (2 extra constructions over 2 reloads); `Get.put` keeps the first one, so state survives, but constructor side effects run again. watch_it `pushScope` in `build` did not re-run.

## Where Lucia loses

- **Editing an inline `Derived(() => ...)` formula needs a hot restart** (row "Lucia c derived": new logic **NO**, the value stayed ×2 after the edit). Selector-in-build libraries (BLoC `BlocSelector`, Provider `ProxyProvider`, Redux/async_redux selectors, GetX getters, watch_it, ValueNotifier) and Riverpod codegen show the new formula without a restart. Lucia ties with Riverpod (no codegen), MobX, signals, solidart, state_beacon and states_rebuilder here. The same applies to a `StoreRef(() => Store(arg))` factory closure: the app-wide instance is not recreated on hot reload (by design, that is what keeps state).
- Lucia has no case where it beats every other library: on state kept / listeners / restart all libraries pass. Lucia does better than Riverpod codegen (keeps state on store code edits), MobX without codegen and Bloc `on<>` handlers (store-method edits take effect), and GetX `Get.put` in build (no extra constructions).

## With `patches/hot_reload_derived.patch` (not applied to the live tree)

The patch makes hot reload recompute every live `Derived` once (debug only). Measured in the same harness:

| Lucia row | code: new logic | derived new formula at once | state kept |
|---|---|---|---|
| c derived, inline closure | **NO** | **NO** | yes |
| c derived, named function `Derived(luDoubled)` | yes | **yes** (was NO) | yes |
| c derived, Store getter `Derived(() => store.doubled)` | yes | **yes** (was NO) | yes |

An inline closure still runs its old code: Dart keeps a closure object's code until a hot restart, and no library can change that. With the formula in a named function or a getter, Lucia shows the new formula at once **and** keeps state. Only Riverpod codegen also shows it at once, and it resets state.

## 2026-12-19: why inline `Derived(() => ...)` lambdas cannot pick up an edit on hot reload

Checked on the bare Dart VM (Dart 3.14, `reloadSources` through the VM service, no Flutter): a program kept
three functions, `final inline = () => 2;` (a closure created once, like a top-level or field `Derived`),
`final tearOff = named;` (a tear-off of `int named() => 2;`) and `fresh() => () => 2` (a closure created
again on every call). After editing every `2` to `3` and reloading: `inline=2 tearoff=3 fresh=3`.
A closure object created before the reload keeps running the old code; the VM only swaps code for
functions looked up again (tear-offs of named functions, closures created after the reload). The
expression that created the closure (a top-level or field initializer) is not run again by hot reload,
so no library can obtain the new lambda: re-creating the `Derived` on reassemble would call the same old
closure, and the field that holds it still points at the old instance. This is why Riverpod (no codegen),
MobX, signals, solidart and state_beacon show the same NO.
Supported pattern (shows the new formula at once after hot reload since `hot_reload_derived.patch`): put
the formula in a named function or a getter, `Derived(cartTotal)` or `Derived(() => store.total)` with
`int get total => ...` in the store.

## 2026-12-23: inline `Derived(() => ...)` formulas now reload

Lucia now updates inline formulas too, state kept (debug builds only). After
a hot reload, `flutter_lucia`'s reassemble step asks the app's own VM service
for each live `Derived`'s closure, finds the same function literal in the
reloaded source (by the code before it on its line and its order), has the VM
compile the new text in the closure's scope (its library, or the object it
reads as `this`) and swaps it in. Code: `packages/lucia/lib/src/hot/`.

Checked with `packages/lucia/test/hot_inline_reload_test.dart`: a real
`reloadSources` through the Dart Development Service (as `flutter run`
does) on an edited copy of `test/fixtures/hot_inline_app.dart`:

| formula | before | after the edit and hot reload | state |
|---|---|---|---|
| top-level `Derived(() => count.state * 2)` → `* 3`, then `* 4` | 12 | 18, then 28 | kept |
| block body `return v + 100;` → `+ 200` | 106 | 206 | kept |
| store field `late final total = Derived(() => items.state * 10)` → `* 20`, then `* 30` | 30 | 60, then 90 | kept |
| named function `Derived(named)` (VM swap, as before) | 5 | 4 | kept |

A line added above every formula did not stop them being found, and the
swapped formulas keep following their sources. The test fails with the swap
turned off (values stay `12 106 4 30`). Still a hot restart: a literal that
reads local variables of an enclosing function, and literals the scanner
cannot isolate (a generic type with a comma, `Map<K, V>`, inside an arrow
body). Release and profile builds contain none of it (it runs inside an
`assert`; checked on a `dart compile exe` binary).

Row 19 stays a Tie: BLoC, Provider, GetX, Redux and ValueNotifier also show an
edited formula at once with state kept, and that is the top score.
A Flutter app check (`benchmarks/hot_reload/tool/drive.py`, `flutter run
--machine`) is pending on the bench Mac.
