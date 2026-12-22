<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia on the web: 10,000-store scale bench (dart2js and dart2wasm)

Date 2026-12-19. Flutter 3.50.1 (Dart 3.14), Chrome headless (new), macOS. Lucia = snapshot of packages/lucia 0.8.0 taken 2026-12-19 (copy in `snapshot/lucia`, packages untouched).
Same holders and phases as `lucia-comparison/lib/bench/scale.dart` + `test/scale_bench_test.dart` ("scale ops"): each library holds an int with ONE listener; create 10,000, change one store 10,000 times, change every store once, dispose all. Listener-call counts are checked every run.

## Method

| Libraries | How built | Why |
|---|---|---|
| Lucia, Riverpod (`riverpod`), BLoC (`bloc`), MobX, signals (`signals_core`), Redux | `dart compile js -O4 -Ddart.vm.product=true` and `dart compile wasm -O2 -Ddart.vm.product=true` (`bin/bench_pure.dart`) | pure Dart |
| GetX, Provider (ChangeNotifier) | `flutter build web --release -O4` and `--wasm -O2` (`flutter_main/main.dart`: bench runs in `main()` before any widget, no `runApp`) | they import `package:flutter`, which `dart compile` cannot build |
| Lucia again (cross-check) | same Flutter build as GetX/Provider | ties the two methods together: Lucia gives the same numbers either way (within noise) |

* `flutter test --platform chrome` was NOT used: `flutter build web` gives the same -O4/-O2 optimisation as the pure builds, which a test build does not.
* Each library = its own page load in a fresh headless Chrome (fresh profile, driven over the DevTools protocol by `runner/run.mjs`; Node was not needed). 5 page loads per library per target; inside each load: warm-up (20 runs or 0.5 s) then 7 measured runs. Cell = median of the 5 per-load medians, and the best single run in brackets. Unit: milliseconds for the whole 10,000-store operation (`performance.now()`, 5 us resolution).
* `-Ddart.vm.product=true` is what a Flutter release web build sets. It is required: without it Lucia runs its debug path (see "Other finding").
* Between phases the harness yields with a MessageChannel hop (not `setTimeout(0)`: Chrome clamps nested timers to ~4-5 ms, which swamped every cell in the first attempt). An empty yield costs ~0.00 ms, so nothing hides in it. BLoC stream events are delivered inside that yield, as in the VM bench.
* Run all: `./build.sh` then `runner/all.sh` (raw lines in `results/raw.txt`), aggregate with `runner/agg.py`.

## Results: ms for 10,000 stores (lower is better; median, best run in brackets)


### JS (ms for 10,000 stores; median of per-load medians, (best single run))

| Library | method | create | change one (10k sets) | change all | dispose | empty flush |
|---|---|---|---|---|---|---|
| Lucia | dart compile | 0.06 (0.04) | 0.07 (0.05) | 0.07 (0.05) | 0.03 (0.02) | 0.00 (0.00) |
| Riverpod | dart compile | 15.38 (12.62) | 4.56 (4.21) | 5.33 (4.49) | 13.15 (10.50) | 0.01 (0.00) |
| BLoC | dart compile | 0.29 (0.27) | 0.29 (0.26) | 0.34 (0.32) | 2.45 (2.33) | 0.00 (0.00) |
| GetX | flutter build web | 1.50 (1.48) | 0.12 (0.11) | 0.12 (0.12) | 1.70 (1.67) | 0.00 (0.00) |
| Provider | flutter build web | 0.22 (0.21) | 0.07 (0.07) | 0.07 (0.06) | 0.03 (0.02) | 0.00 (0.00) |
| MobX | dart compile | 1.31 (1.24) | 1.22 (1.17) | 1.26 (1.20) | 0.46 (0.40) | 0.00 (0.00) |
| signals | dart compile | 0.66 (0.42) | 0.34 (0.31) | 0.38 (0.35) | 0.26 (0.22) | 0.00 (0.00) |
| Redux | dart compile | 1.03 (0.98) | 0.14 (0.12) | 0.19 (0.16) | 2.09 (1.97) | 0.00 (0.00) |
| Lucia (cross-check) | flutter build web | 0.10 (0.07) | 0.08 (0.06) | 0.08 (0.06) | 0.04 (0.02) | 0.00 (0.00) |

### WASM (ms for 10,000 stores; median of per-load medians, (best single run))

| Library | method | create | change one (10k sets) | change all | dispose | empty flush |
|---|---|---|---|---|---|---|
| Lucia | dart compile | 0.04 (0.03) | 0.10 (0.09) | 0.09 (0.08) | 0.04 (0.03) | 0.00 (0.00) |
| Riverpod | dart compile | 15.24 (13.64) | 1.77 (1.73) | 2.22 (2.02) | 4.67 (3.00) | 0.00 (0.00) |
| BLoC | dart compile | 0.20 (0.19) | 0.31 (0.29) | 0.37 (0.36) | 1.85 (1.70) | 0.00 (0.00) |
| GetX | flutter build web | 0.46 (0.43) | 0.20 (0.19) | 0.25 (0.24) | 0.98 (0.95) | 0.00 (0.00) |
| Provider | flutter build web | 0.15 (0.12) | 0.08 (0.07) | 0.08 (0.07) | 0.04 (0.03) | 0.00 (0.00) |
| MobX | dart compile | 1.11 (0.78) | 0.71 (0.67) | 0.79 (0.72) | 0.42 (0.30) | 0.00 (0.00) |
| signals | dart compile | 0.58 (0.33) | 0.36 (0.34) | 0.39 (0.36) | 0.21 (0.19) | 0.00 (0.00) |
| Redux | dart compile | 0.79 (0.67) | 0.16 (0.14) | 0.20 (0.17) | 1.60 (1.37) | 0.00 (0.00) |
| Lucia (cross-check) | flutter build web | 0.05 (0.03) | 0.12 (0.08) | 0.12 (0.08) | 0.05 (0.03) | 0.00 (0.00) |

Readings of 0.03-0.10 ms are a few timer ticks (5 us each), so the same cells were also measured at 100x scale (below).

## Magnified (ns per set; change one = 2,000,000 sets on one store, change all = 100 passes over 10,000 stores; median of 3 loads, best in brackets)

| Library | JS change one ns/set | JS change all ns/set | WASM change one ns/set | WASM change all ns/set |
|---|---|---|---|---|
| Lucia | 5.3 (5.1) | 5.2 (5.0) | 10.0 (9.1) | 11.0 (10.8) |
| Riverpod | 560.4 (543.6) | 637.1 (592.6) | 402.6 (365.8) | 502.4 (465.3) |
| BLoC | 46.0 (38.8) | 35.6 (34.1) | 78.5 (65.1) | 89.3 (74.9) |
| GetX | 11.4 (11.1) | 11.8 (10.1) | 20.3 (20.0) | 26.4 (26.2) |
| Provider | 5.6 (5.6) | 6.9 (6.7) | 5.8 (5.5) | 6.2 (6.1) |
| MobX | 111.7 (108.1) | 113.4 (109.0) | 74.2 (69.9) | 89.3 (84.6) |
| signals | 30.0 (28.6) | 33.3 (30.1) | 41.0 (39.8) | 45.0 (43.5) |
| Redux | 10.9 (10.5) | 14.3 (13.8) | 18.0 (17.5) | 22.0 (21.4) |
Lucia via flutter build (fjs): one 6.1 all 6.0
Lucia via flutter build (fwasm): one 10.2 all 10.9

## Verdict

Wins (outright, every ratio far above noise): Lucia is the fastest library in every cell except those named below. On JS it is 2x-65x ahead of Riverpod, BLoC, MobX, signals, Redux and GetX in change one / change all (e.g. 5 ns per set vs 11 GetX, 11 Redux, 30 signals, 46 BLoC, 112 MobX, 560 Riverpod); create is 4x-250x ahead of everything including Provider (0.06 ms vs 0.22); dispose is 9x-440x ahead of all but Provider.

Ties (not losses): JS change one / change all / dispose vs Provider: 0.07 / 0.07 / 0.03 ms for both at 10,000 scale; at 100x scale Lucia is ahead (5.3 vs 5.6 ns one, 5.2 vs 6.9 ns all). wasm dispose vs Provider 0.04 vs 0.04.

LOSSES (only these, both wasm, both against Provider/ChangeNotifier):

| Cell | Lucia | Provider | Gap |
|---|---|---|---|
| wasm change one (10k sets) | 0.10 ms (10.0 ns/set at 100x) | 0.08 ms (5.8 ns/set) | Lucia 1.7x slower |
| wasm change all (10k stores) | 0.09 ms (11.0 ns/set) | 0.08 ms (6.2 ns/set) | Lucia 1.8x slower |

Lucia is still 2x-40x ahead of every other library in those two cells (GetX 20-26 ns, Redux 18-22 ns, signals 41-45 ns).

## Cause of the wasm loss (measured, `bin/micro.dart`, `results/micro_wasm.json`)

CPU profile of the wasm build (names kept with `--no-strip-wasm`, `results/lucia_wasm.cpuprofile`): 50% in `LuciaHolders.set` (the inlined `Cell.set` fast path), 24% harness loop, GC 3.6% (the Provider profile has 1.9% GC). Nothing else: no stack capture, no dispatch through Zones, no allocation other than the boxed int. The fast path is already small, so the cost is in how dart2wasm treats a value held in a generic `T` slot:

* `Cell<int>` keeps the value in `T _value` and sets it through `set(T)`. In dart2wasm a generic slot is a reference, so every distinct int is a heap-allocated `BoxedInt`, plus a type test and unbox to compare with the previous value (`previous is int && value is int`). Provider's `_ScaleModel` has a plain `int value` field: unboxed i64, no allocation. dart2js has no such cost (ints are JS numbers), which is why Lucia wins or ties there.
* Micro-experiment, 20M sets with one listener, same set logic (wasm, ns/set): plain `int` field 0.40; Lucia-shaped generic `T` slot with the `is int` fast compare 4.1; plain `==` 4.1; `identical()` first 4.3; `Object?` + `is int` 3.9; equality through a function 4.1; adding Lucia's `_clock.now++` 4.3 (so the clock costs only ~0.2). The same logic with an unboxed `int` slot (value boxed lazily, only when `state` is read) 0.84. So the generic slot costs ~3.3 ns/set; the version counter, the clock and the listener call are cheap. All equality variants cost the same, which says the compare is not the cost: the generic slot (box on set, cast on read) is.
* Caveat: Provider's counter is idiomatic (an int field); a ChangeNotifier holding a generic `T` would pay the same box. The loss is therefore a property of "generic store of int on wasm", and Lucia is generic by design.

## Fix proposal (not applied: Lucia packages are being edited by others)

Make `Cell<int>` (and ideally any `Store<int>`) keep an unboxed int on the hot path:

1. In `store.dart`/`extras.dart` add a private `_IntCell extends Cell<int>` (returned by a `factory Cell(...)` when `T` is exactly `int`, selected once at construction with `T == int`; costs nothing on VM/JS). It overrides `set(int)` with: `if (_iv == v) return; _iv = v; _bits += _versionStep; _dirty = true; _notifyUnbatched();` and overrides the `state`/`peek` getters to do `if (_dirty) { _value = _iv; _dirty = false; }` before returning. Writes never allocate; boxing happens once per read-after-write, and listener-only workloads (like this bench, and most `Watch` rebuilds which read once per change) allocate at most once per change instead of once per set. Expected wasm cost per set: ~0.8-1.5 ns of set logic instead of ~4 ns of boxing, i.e. Lucia's 10 ns -> about 6 ns, level with Provider's 5.8 ns. Micro-benchmark above is the evidence for the slot cost; the end-to-end gain was not measured because the packages must not be edited.
2. Same trick is cheap for `Cell<double>` and `Cell<bool>` (bool is i31, probably already free: verify before adding).
3. Do not spend effort on `_clock.now++` or the equality branch: measured at ~0.2 ns and ~0 ns respectively.

## Other finding: non-release web builds are slow in Lucia (not a cell loss)

Without `-Ddart.vm.product=true` (plain `dart compile js`, and likewise a debug `flutter run -d chrome`) Lucia takes ~370 ms for 10,000 sets (~37 us each, 5000x slower than release). Profile (`results/lucia_js_nonproduct.cpuprofile`): 52% `printString`, 8% `StackTrace.current`, 7.5% `toString`, plus `_callerNameIn` and a RegExp (`^at (?:new )?(.+?) \((.+)\)$`): `captureMethodNames` (default on when not product/profile, observer.dart:231) captures and regex-parses a JS stack trace on every change made outside a named store method (a bare `Cell.set`). Release and profile builds do not do this, so shipped apps are unaffected, but anyone benchmarking or demoing in debug on the web sees it. Proposal: on web (`identical(0, 0.0)`) default `captureMethodNames` to false, or resolve the name lazily only when a log/observer/DevTools consumer is actually attached (`_reporting`/`_crumbing`), or memoise the caller name per `_StoreCore` instance.

## Files

`pubspec.yaml`, `lib/holders_pure.dart` + `lib/holders_flutter.dart` (the VM bench's holder classes split by Flutter dependency), `lib/harness.dart`, `bin/bench_pure.dart`, `bin/micro.dart`, `flutter_main/main.dart`, `build.sh`, `runner/{run.mjs,all.sh,agg.py,agg_mag.py,top.py}`, `results/*` (raw lines, tables, CPU profiles), `snapshot/lucia` (the Lucia copy measured), `out/` (built bundles).
Memory was not part of this dimension (VM-only measure; the web has no heap-after-GC probe without DevTools).

## Update 2026-12-19 (afternoon): unboxed int cell, quiet debug, fast-path experiments

Lucia change shipped in `packages/lucia`: on dart2wasm only, `Cell<int>` without `equals` is a private `_IntCell` (unboxed int slot, boxed lazily on read; `runtimeType` still `Cell<int>`; no public API change; absent from VM/AOT/JS builds). Also `_report` skips method-name capture when only trace logging is on and no sink or crash reporter would receive the line.

Measured on the work Mac before the "no benches here" rule (100x scale, ns per set, change one / change all):

| | before | after |
|---|---|---|
| Lucia wasm | 10.0 / 11.0 | 7.5 / 8.1 |
| Provider wasm | 5.9 / 6.2 | 5.9 / 6.4 |
| Lucia JS | 5.3 / 5.2 | 5.1 / 5.3 (unchanged: `_IntCell` is not used on JS) |
| Provider JS | 5.6 / 6.9 | 5.6 / 6.9 |

Lucia is still about 27% slower than Provider on wasm change one/all; JS is a 9% / 23% lead, not a large margin. AOT create/set/equality (coreperf, min of 7): 4.61/5.82/2.38 ns with the change vs 4.63/5.82/2.38 without. Per-store memory 48.3 B.

Debug web build (no product define), 10,000 sets: default logger 0.075-0.095 ms (was ~370 ms with the old trace default); trace logger with no sink 0.1 ms (was 94 ms); trace logger with a real sink ~100 ms (unchanged: that consumer needs method names, which need a stack trace per set).

Fast-path experiments (scratch copy only, not shipped). Wasm change-one ns/set on the bench Mac, round 1 of an interleaved run (machine shared with other test runs, so treat as indicative): current `_IntCell` 9.2, direct listener call without `_callListener`'s try/catch 7.6, Provider 6.7. That variant drops the error isolation a listener exception must keep (reported to the zone, set still completes), so it cannot ship as is. Removing `_clock.now++`, comparing against an `_iv` mirror, or both, gave no consistent gain (within +-0.5 ns run to run). Variants that kept a try/catch around a direct listener call in the fast path never printed a result on wasm (page idle until the 120 s watchdog); not diagnosed.

Not done: memoising the method name per call site (capture, not parsing, is the cost, and no call-site identity is available without risking naming correctness); a JS-specific fast path (the dart2js numbers are within 10-25% of Provider's floor of one closure call; no variant measured).

Runner note: the bench Mac has no node, so `runner/run.py` (standard library only) replaces `run.mjs` there; it has a per-page watchdog (`PAGE_TIMEOUT`, default 120 s) that kills Chrome's process group. A stuck page earlier was a broken experimental variant, not Chrome.

## Row 27 paired (2026-12-23)

Page-to-page and GC timing swings were bigger than the Lucia / Provider gap,
so dispose is now also measured paired inside one page:
`lib/harness.dart` `runPaired` (`?pair=Lucia,Provider,GetX&pp=40`) runs 5
warm-up and 40 timed passes. Every pass builds 30 x 10,000 stores of each
library (untimed) and times disposing them, the libraries back to back,
start rotated by one per pass. One Flutter wasm build, 6 page loads, each
in a fresh headless Chrome, with snapshot/lucia = the current packages/lucia:

    PP=40 DR=30 zsh tool/r27_paired.sh 6
    python3 ../../comparison/tool/pass_paired_summary.py results/results_r27p_benchmac.txt

| Mac | Lucia median | Provider median | Lucia faster | Page loads ahead | GetX median |
|---|---|---|---|---|---|
| bench Mac (Flutter 3.50.3) | 0.88 ms | 0.95 ms | 201/240 (p=2e-27) | 6/6 | 49.2 ms |
| work Mac (Flutter 3.50.1) | 0.78 ms | 0.82 ms | 173/240 (p=6e-12) | 6/6 | 42.6 ms |

Win under the paired rule of rows 16 and 88-97 on both Macs.
