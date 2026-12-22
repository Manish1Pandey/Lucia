<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# What each state-management library adds to a shipped app

## 2026-12-21 22:2x IST (widgets-size agent, work Mac, Flutter 3.50.1; bench Mac not used)

One session, same commands for every app (`tools/work_size.sh <tag> baseline lucia_wszpre lucia provider signals`: `flutter build apk --release --split-per-abi
--analyze-size --target-platform android-arm64`, AOT = leaves of `libapp.so (Dart AOT)`, APK content = all leaves;
`flutter build web --release` main.dart.js bytes and `gzip -9c`; `flutter build web --release --wasm`). "before" =
app `lucia_wszpre` on `_snap_wszpre/` (today's core plus the Watch files as they were before this change); its numbers
equal the core agent's earlier run today to the byte, so the snapshot is faithful. Load 3-7 (other agents' runs);
byte counts are deterministic.

| App | AOT delta | APK content | Web JS delta | Web gzip | Wasm delta | Wasm gzip |
|---|---:|---:|---:|---:|---:|---:|
| baseline (totals) | 4,485,824 | 16,215,464 | 2,515,031 | 738,742 | 2,033,501 | 760,090 |
| lucia before | +18,944 | +19,002 | +7,983 | +2,792 | +2,876 | +5,365 |
| **lucia after** | **+18,640** | **+18,698** | **+7,867** | **+2,655** | **+2,785** | **+5,256** |
| provider | +31,328 | +31,390 | +9,126 | +2,792 | +10,975 | +7,163 |
| signals | +25,216 | +25,331 | +10,893 | +3,598 | +7,837 | +6,045 |

Edits in flutter_lucia (watch.dart, watch_widget.dart), each measured alone on web gzip (dump-info build of
`lucia`): read-check flag moved inside the assert (-22 raw / -10 gz); web reads `SchedulerBinding.instance`
directly, VM keeps its cache behind `kIsWeb` (-43 / -18); `TrackedCore.run` not generic, no call stub (-36 / -9);
tracker built in the constructor instead of a lazy initializer (0 / -54); that field `late` not `late final`, no
assignment check (-20 / -6); `_WatchState` builds its core in `initState` instead of a lazy initializer (+5 / -40).
Tried and dropped: try/finally in `run` (-19 raw but +19 gz). What is left in the minimal app (dump-info): core.dart
3,842 B (owned by the core agent; largest: `_notifyNow` 381, `_touchSlow` 340, `_removeObserver` 266, the
`trackWith` generic stub ~45), Watch ~1,250 B.


## 2026-12-20 01:0x IST (webdeps, remote Mac, tag `webdeps2`)

Baseline unchanged (byte-identical). lucia: AOT +19,120, APK content +19,178, web JS +8,062, web gzip +2,775, wasm +7,236
(gz +6,175). Provider (tag `webdeps0`, same day): web JS +9,126, gzip +2,768. At 00:45 (`webdeps0`) lucia had grown to
+8,425 / +2,902: a held-notification change kept `_releaseHeld`, `_pendingNotify`, `_untrackedOuter` live through
`Tracker._end` (dump-info diff final -> webdeps0). Cut by routing that call through `_releaseHeldHook`, set only where a hold
starts (−363 B). My trial dispose flag cost +48 B and was dropped. Web gzip is now a 7 B tie with Provider; no further
cut found without removing behaviour (all remaining core/Watch code is on the live path). Dump-info: `webout/websize/webdeps{0,1}/`.

## 2026-12-19 22:50 IST (websize, remote Mac) — web regression found and removed

Run `final` (tools/drive_size.sh, one batch, remote Flutter 3.50.3 / Dart 3.14.3). "before" = lib snapshot of
lucia + flutter_lucia taken 19:08 (`_snap_before/`, apps `lucia_before`, `lucia_scope_before`), built with the
current app code; "after" = lib as on disk now (my cuts plus the size3 agent's later flutter_lucia/Cell.value edits).
Web = main.dart.js of the `--dump-info` release build minus its 39-byte sourceMappingURL line, gzip -9.
Baseline (setState app): AOT 4,488,864, APK content 16,218,776, web 2,515,275, web gz 738,857, wasm 2,033,754, wasm gz 760,129.

| App | AOT delta | APK content | Web JS delta | Web gzip | Wasm delta | Wasm gzip |
|---|---:|---:|---:|---:|---:|---:|
| lucia (global cells) before | +20,240 | +20,240 | +13,451 | +4,604 | +8,524 | +6,320 |
| **lucia after** | **+18,224** | **+18,282** | **+8,034** | **+2,744** | **+6,504** | **+6,229** |
| lucia_scope (Scope DI) before | +31,632 | +31,632 | +17,341 | +5,874 | +11,956 | +7,344 |
| **lucia_scope after** | **+29,568** | **+29,626** | **+11,628** | **+4,092** | **+9,720** | **+7,449** |
| provider (size3_a) | +31,344 | +31,406 | +9,126 | +2,768 | – | – |
| signals (size3_a) | +25,232 | +25,347 | +10,893 | +3,572 | – | – |

Web vs rivals: plain Lucia wins web JS (−1,092 B vs provider, −2,859 vs signals) and gzip (−24 B vs provider: a tie
inside noise). The Scope DI variant still loses web JS to provider by 2,502 B. Wasm gzip of lucia_scope moved +105 B (noise).

What grew (source-map + dump-info attribution, 15:30 build vs 19:28 build, `tools/smap.py`, `tools/dinfo.py --diff`,
`tools/whyheld.py`): the corefix1 edit to `Lucia._coreLogger` (15:50–16:05,
`_logger ?? (_crashes != null ? logger : null)`) made dart2js inference see the `logger` getter, so `_logger` became
possibly non-null and the whole reporting stack was linked: services.dart 26 -> 1,465 B (`_brief` 696, `_report` 380,
`_serviceTransition`, `LogRecord.toJson/toString`, `_jsonSafe`, `_typeName`) plus dart:core `DateTime.toIso8601String`,
`_sixDigits`, `padRight`, `.take`, `Zone.[]`, JSON fuse. Smaller leaks: the `_customEquals` Expando check kept `_vet`;
`_storeHooksUsed` / `_persistUndoUsed` were set from a shared `_optIn` so hook calls stayed; the `_overrides` int kept
`_useOverride` / `_overrideFor`; `Lucia._actionRule` compared against a value kept the action-rule paths.

What was cut (no API or behaviour change; patterns proven by `exp/` dart2js experiments, a/b/c/d keep code, a2–d3 drop it):
- observer.dart: crash logger is a hook set only by the `crashes` setter (`_crashLogger`); `_actionRule` is null for
  the default; `_observerSet` getter gates observer calls in store.dart.
- hooks.dart / persist.dart / extras.dart: `_optIn` calls a uniquely named opt-in per mixin (`_persistOptIn`,
  `_undoOptIn`, `_hooksOptIn`), so the "used" flags are only set when the mixin is live; `_equalsGiven` replaces the
  Expando test in `_vetting`.
- store.dart / collections.dart / reactive_extras.dart: `_actionRule != null`, `_persists` / `_undoable` check the flag first.
- flutter_lucia scope.dart: overrides live in a `_Overrides` object built only by `Scope._override` (test path).
- dump-info diff lucia before -> after: core.dart 7,616 -> 3,807 B; `_brief`, `_report`, `_serviceTransition`,
  `LogRecord`, `_vet`, `_jsonSafe`, `_typeName` gone; `_setSlow` 571 -> 105; `_storeCreated` 259 -> 96; scope.dart −214.
- Not reachable without behaviour change: what is left in core.dart is the reactive core (`_notifyNow`, Tracker,
  TrackedCore, Watch). TrackedCore._onStale is 540 B AOT; no further cut found.

Tools (lucia-size/tools): smap.py, smap_names.py (source-map per file/function), dinfo.py (dump-info per library/member,
`--diff`), whyheld.py (reverse holding chains), size_remote.sh + drive_size.sh (one batched remote run: web/info/wasm/apk).
Raw outputs: webout/websize/{before,it2,final}/<app>/.

## 2026-12-19 (size3, remote Mac) — current numbers

All rows built on the remote Mac (apple@.16, Flutter 3.50.3 / Dart 3.14.3) with `tools/size_remote.sh`, runs
`size3_a` (baseline, lucia, provider, signals), `size3_b` (getx, bloc, mobx, redux, riverpod) and `size3_c`
(lucia, lucia_scope, baseline again: baseline identical to the byte, builds are deterministic). Same method as below:
AOT = sum of leaves of `libapp.so (Dart AOT)` in `--analyze-size` JSON (android-arm64 release); APK content = sum of
all leaves; web = `flutter build web --release` main.dart.js bytes and gzip -9. Lucia source as on disk at the
size3_c sync (2026-12-19 evening).

| Library | Dart AOT delta | APK content delta | Web main.dart.js delta | Web gzip delta |
|---|---:|---:|---:|---:|
| baseline (setState) | 4,488,864 total | 16,218,776 total | 2,515,275 total | 738,857 total |
| **Lucia** | **+18,240** | **+18,298** | **+8,038** | **+2,757** |
| signals | +25,232 | +25,347 | +10,893 | +3,572 |
| lucia_scope (Lucia with `Scope` DI, extra row) | +29,568 | +29,626 | +11,632 | +4,107 |
| provider | +31,344 | +31,406 | +9,126 | +2,768 |
| mobx | +41,216 | +43,123 | +18,481 | +6,492 |
| redux | +45,792 | +45,902 | +15,793 | +4,474 |
| getx | +46,400 | +46,560 | +10,002 | +3,509 |
| bloc | +62,272 | +62,404 | +15,402 | +4,823 |
| riverpod | +136,016 | +136,414 | +52,256 | +17,149 |

Result: Lucia is smallest on all four columns. AOT: 7.0 KB under signals. Web JS: 1.1 KB under provider.
Web gzip: 11 B under provider. That is a tie inside noise; a one-word change anywhere moves it.

### Fairness audit (what changed in the apps, and why)
Every app draws the same `ui.dart` (counter + todo list). The state glue is compared:
- signals: two top-level `signal`s, a `List<Todo>` replaced on every change, two `SignalBuilder`s, no DI.
- mobx: two plain store objects made in `main`, `Observer`s, no DI. getx: `Get.put` + `Obx`.
- provider, bloc, riverpod, redux: their DI widget (MultiProvider / MultiBlocProvider / ProviderScope / StoreProvider).
- Every rival except getx keeps the list immutable (`[...old, new]`). getx uses its `RxList` in place.

Old Lucia app: `ListCell<Todo>` (an in-place reactive List, FR-73) inside two classes provided by `Scope` + `Builder`.
That did more than signals/mobx: a reactive collection with per-call notifications, plus DI with lifecycle and disposal.
Changes:
1. `lucia/`: now the exact shape of the signals app and of Lucia's own README hero example
   (`final count = 0.cell;` + `Watch`). Two top-level cells, `final todos = <Todo>[].cell;`, list replaced like
   signals/provider/bloc, two `Watch`es, no DI. ListCell is still a real List and still in the library. It is just
   not used where no rival uses a reactive collection.
2. `lucia_scope/` (new extra row): the DI version, for the DI rivals (provider, bloc, riverpod). Same two classes in
   `Scope(create: [Counter.new, Todos.new])`, read with `context.of<T>()` inside each `Watch`, like provider's
   `Consumer`. It uses a plain list cell too, not ListCell (same reason).
   Result: AOT beats provider (−1.8 KB) but loses to signals (+4.3 KB). Web loses to provider (+2.5 KB).
3. Old ListCell + Scope app, for the record (remote, 17:58 build): AOT +43,968, web +22,838.

### Library changes in this round (no public API or behaviour change)
- `Cell.value` setter is out of line (`vm:never-inline` / `dart2js:never-inline`). `cell.value = x` used to inline the
  whole `set` fast path at every assignment. Now it is one call. `set()` itself stays inlined, and all the core
  benches use `set()`. Saved about 1.3 KB of app code here (`Todos` 3,302 → 2,447 B, `Counter` 1,341 → 904 B).
- flutter_lucia: `TrackedCore._rebuildAfterFrame` is a method, not a late closure field (−0.1 KB).
  `Scope._byTag` map is late, built only for tagged refs (−41 B per scope ctor). `Scope.read` how-to-fix text is
  debug-only. Tried and reverted, because the measurement showed growth: splitting `_create` into a non-generic
  `_build` (+150 B), and index loops for `_entries`/`_resolve` (±0).
- ListCell (lead 1): no saving without a semantics change. Every eager member already delegates to the inner list.
  What is left from `ListMixin` is the lazy members (`where/map/skip/getRange/cast...`). They track on iteration of
  the cell itself, and delegating them would move tracking and break FR-73 behaviour. The `Sort` copy (1.9 KB) is the
  sort `ListCell.sort` needs. It is linked whenever any `List.sort` call site is reachable.
- Strings (lead 4): Lucia's message strings in the release AOT binary are only about 115 B (`strings` diff of
  libapp.so). The "@unknown RO String" bucket is function/class names kept for stack traces, which scale with code.
  Nothing left to move into asserts.

---

## Earlier (2026-12-19 morning, work Mac, Flutter 3.50.1) — superseded


Flutter 3.50.1 stable, Dart 3.14. One baseline (plain setState) and the same counter + todo screen in each library
(shared UI file `lib/ui.dart` in every project; only the state glue differs). Versions as in `~/Desktop/Lucia/benchmarks/comparison/pubspec.yaml`:
get 4.7.3, provider ^6.1.6, flutter_riverpod 3.5.0 (no codegen), flutter_bloc 9.1.4, mobx ^2.8.1 + flutter_mobx ^2.5.1 (codegen), signals_flutter ^7.1.0,
redux ^5.0.0 + flutter_redux ^0.10.0, Lucia via path deps (flutter_lucia + lucia, lucia override). Date 2026-12-19, Lucia source as on disk at build time.

## Table (sorted by Dart AOT delta, smallest first)

| Library | Dart AOT delta (bytes) | APK content delta (bytes) | Web main.dart.js delta | Web gzip delta | Packages added in pubspec.lock |
|---|---:|---:|---:|---:|---:|
| baseline (setState) | 4,485,824 AOT total | 16,215,464 total | 2,515,031 total | 738,729 total | 31 total |
| signals | +25,216 | +25,331 | +10,893 | +3,598 | +3 |
| provider | +31,328 | +31,390 | +9,126 | +2,792 | +2 |
| mobx | +41,120 | +43,027 | +18,481 | +6,533 | +42 (build_runner dev tree; runtime only +2) |
| redux | +45,760 | +45,870 | +15,793 | +4,535 | +2 |
| getx | +46,432 | +46,592 | +10,002 | +3,518 | +2 |
| bloc | +62,176 | +62,308 | +15,402 | +4,828 | +4 |
| **Lucia** | **+76,080** | **+76,080** | **+24,404** | **+8,131** | **+2 (both are Lucia itself, 0 third-party)** |
| riverpod | +135,920 | +136,318 | +52,256 | +17,134 | +6 |

Result: Lucia is NOT the smallest. It is 7th of 8 on APK and 7th of 8 on web (only Riverpod is larger). Provider/signals add 2-3x less. Absolute cost is tiny
(76 KB = 0.47% of a 16.2 MB APK; 24 KB = 1% of main.dart.js) but it is a lost row. Lucia does win on "third-party packages added" (zero).

## Method
- APK: `flutter build apk --release --split-per-abi --analyze-size --target-platform android-arm64`. "Dart AOT delta" = sum of every symbol inside `libapp.so (Dart AOT)` in the
  size-analysis JSON (the node's own `value` is rounded up to 64 KB pages, so I summed leaves). "APK content delta" = sum of all leaves of the whole analysis. Raw JSONs: `json/<lib>.json`.
- Web: `flutter build web --release -o webout/<lib>`; delta of `main.dart.js` bytes, and gzip -9 of it. (Built to a custom output dir; no per-class web analysis exists, the AOT JSON is the per-class evidence.)
- Packages: count of entries in each `pubspec.lock` (dev dependencies included), minus baseline (31, includes material_ui etc.).
- Every build ran under the shared `bench.lock`. Apps are 1 build each, builds are deterministic so no repeats. Sources: `<lib>/lib/main.dart`; scripts `build.sh`, `runall.sh`, `analyze.py`, `top.py`.
- Caveat: AOT deltas include app-code differences (6.2-10.4 KB per app; Lucia's own app code is 8.8 KB, MobX 10.4 KB, others 6.6-7.4 KB) and a few KB of unrelated flutter-internal churn (mixin dedup), so treat +-3 KB as noise.

## Where Lucia's 76 KB goes (AOT symbol analysis, delta vs baseline)
Lucia-owned code is about 41 KB (package:lucia 29.6 KB + package:flutter_lucia 11.7 KB); the other ~35 KB is dart:core/_internal/strings that Lucia pulls in, plus 8.8 KB app code.

| Cost | Bytes | What exactly |
|---|---:|---|
| `ListCell` (core.dart) | 9,093 | 32 methods kept: setRange 1.2K, removeLast 0.7K, remove 0.7K, _addSlow, _setAtSlow, forEach, add, []=, sublist, iterator... Because `ListCell extends Store<List<E>> with ListMixin<E>`, it IS a `List`, so every List override is reachable by virtual dispatch from any Flutter/SDK code calling a List method. |
| `ListMixin` side effects in dart:_internal | ~4,170 | `Sort` 1.9K (ListCell.sort), `TakeIterable`/`TakeIterator`/`EfficientLengthTakeIterable` 1.5K, `SubListIterable` 0.5K, `UnmodifiableListBase` 0.3K |
| `DateTime` formatting in dart:core | ~8,170 | `toString`, `toIso8601String`, `_computeUpperPart`, `_fourDigits`... reached through `LogRecord.toJson/toString` (`time.toIso8601String()` in services.dart:94,107, log.dart:82) plus `padRight` 0.6K. |
| Logger / LogRecord / ConsoleSink / MemorySink / LuciaEnv | ~3,400 | `Lucia.logger` getter does `_logger ??= Logger.forEnv(env)` (observer.dart:282); the store core's error/observer paths reference it, so the whole logging stack is kept in an app that never logs. |
| Top-level observer plumbing in core.dart | 4,803 | `_brief` 1.5K (builds the change description string), `_serviceTransition`, `_callObserver`, `_guardObserver`, `_updateReporting`, `_typeName`: run on every store write, even with no observer installed. |
| `_Base` / `Tracker` / `_StoreCore` | 7,596 | The reactive core (observer lists add/remove, dependency tracking, `_notifyNow`, `_touchSlow`, `_setSlow`). This is the essential part; signals' whole core is ~7 KB. |
| `flutter_lucia` scope.dart | 8,735 | `_ScopeState._single` 0.8K, `init:_entries` 0.7K, `_missing` (error text builder) 1.4K, dispose, `_readyAfterFrame`, `_resolve`... Scope = DI + lifecycle + readiness. |
| `flutter_lucia` watch.dart | 2,991 | Essential (Watch). |
| Strings in rodata (`@unknown > String`) | 5,408 (7.2K with object pool/dispatch) | Mostly long error/diagnostic messages (`_missing`, `_brief`, assertion text). |

## Proposal to cut it (not applied; Lucia packages untouched)
Expected saving about 25-30 KB AOT (76 -> about 48-50 KB), which would put Lucia level with redux/getx/mobx but still above provider and signals unless step 1 is also done.

1. **Make logging opt-in and out of the core path (about 11-12 KB).** Do not reference `Logger`/`LogRecord`/`ConsoleSink`/`LuciaEnv` from store/observer code. Make `Lucia.logger` a nullable hook set by an explicit `Lucia.logger = Logger(...)` or `Lucia.enableLogging()` placed in a separate library that apps import only when they want it (e.g. `package:lucia/logging.dart`), instead of a lazy default `Logger.forEnv`. Core error paths should call `Lucia.onError?.call(...)`. Store raw `time` as `int` micros and format it only inside the sink, so `DateTime.toIso8601String/toString/padRight` (about 8.8 KB) are not in apps that do not log.
2. **Stop `ListCell` being a `List` (about 13 KB).** Drop `with ListMixin<E>`; expose the explicit mutating methods (`add`, `addAll`, `removeAt`, `[]=`, `length`, `insert`, `clear`, `sort`) plus `.state`/`.items` returning an unmodifiable view, and a lazy extension for the rest (`forEach/where/map` on `.state`). No virtual List surface means tree-shaking drops everything the app does not call (setRange, sublist, take, sort and their dart:_internal helpers). Alternative if API compatibility matters: keep ListMixin but move `ListCell`/`SetCell`/`MapCell` to an opt-in library (`package:lucia/collections.dart`) so plain `Cell`/`Derived` apps do not pay.
3. **Make observer plumbing conditional (about 3-4 KB).** Guard `_brief`, `_serviceTransition`, `_callObserver`, `_guardObserver` behind one `if (Lucia._observed)` check on a static bool (a plain field read), and build the `_brief` description string only inside the observer call. This also helps runtime speed on every write. Keep these functions small and non-inlined so a no-observer app strips their callees.
4. **Shorten and centralise error text (about 3-4 KB).** `_missing` in scope.dart alone is 1.4 KB plus about 5.4 KB of strings overall: move long messages into one `assert`-only helper (`assert(() { throw ...; }())`) so they exist only in debug builds, and keep a short release message.
5. **Scope trimming (about 2-3 KB).** `_ScopeState._single` and `init:_entries` handle several creation modes (list, family, ready-after-frame). Split rarely-used modes (readiness, families) into separate classes selected at the call site, so a plain `Scope(create: [...])` does not retain them.

Next measurement after applying 1-3: rerun `./build.sh lucia && python3 analyze.py` in `~/Desktop/Lucia/benchmarks/size`.
Web follows the same classes (dart2js tree-shakes the same members), so the same cuts should shrink main.dart.js; Lucia's +24.4 KB vs provider +9.1 KB is the gap to close.
