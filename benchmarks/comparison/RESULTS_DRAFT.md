<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# DRAFT: Lucia vs 17 state-management options, every result from 2026-12-19

Draft put together on 2026-12-19 (about 02:15 IST) from the result files that agents wrote
today. Nothing here is new measurement, with three exceptions, all re-run once to check
them: the expert scenario tests, the testability tests and the web smoke test (see
"Re-checked for this draft"). `RESULTS.md` is unchanged. Some studies were still running
while this was written. Their numbers may change, and they are marked **provisional** or
**pending**.

Flutter 3.50.1 / Dart 3.14.0 · Lucia 0.8.0 (path) · package versions as in `RESULTS.md`
and in each study's own RESULTS.md.

**Legend.** **Bold** = best value in the row. "(tie)" = several share the best value, or
the gap is inside the noise stated by the source. "–" = not measured or not applicable.
"pending" = study still in progress. Each row names its source in the last column. Source
keys are listed under the table.

**Version used per library (the best one, "expert" where it was better).** Lucia: current
`lib/lucia_shop.dart` (60 lines, 1 class). Riverpod: expert (`lib/expert/riverpod_shop.dart`).
Riverpod gen: original. BLoC (event `Bloc`): original. BLoC Cubit: expert
(`lib/expert/bloc_shop.dart`, a `Cubit`). GetX, Provider, signals, MobX, Redux: expert. The
MobX expert uses MobX's core API, **without codegen**. All the others are the single version
that exists. The engine, device, scale and testability rows use the **original** shop files
and holders, because the experts were not benchmarked.

## 1. Master table

Library columns: Lucia (Lu) · Riverpod (Rp) · Riverpod gen (RpG) · BLoC (Bl) · BLoC Cubit (Cu) ·
GetX (Gx) · Provider (Pv) · MobX (Mx) · signals (Sg) · Redux (Rx) · get_it+watch_it (GI) ·
solidart (So) · state_beacon (Be) · Flutter ValueNotifier baseline (VN) · async_redux (AR) ·
states_rebuilder (SR) · flutter_hooks (Hk) · stacked (St)

### 1a. Same shop screen: behaviour and code

| Dimension | Lu | Rp | RpG | Bl | Cu | Gx | Pv | Mx | Sg | Rx | GI | So | Be | VN | AR | SR | Hk | St | Source |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|---|
| Behaviour checks (debounce 1 request + search, cart, latest-wins, error, retry) (tie) | **6/6** | **6/6** | **6/6** | **6/6**¹ | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | S1 S2 S3 S4 S5 |
| Lines of code | **60** | 84 | 88 | 116 | 91 | 67 | 89 | 70 | 75 | 127 | 82 | 72 | 69 | 87 | 127 | 73 | 82 | 93 | S1 S2 S3 S4 S5 |
| Classes you write | **1** | 3 | 4 | 11 | 3 | 3 | 3 | 2 | 3 | 6 | 4 | 3 | 3 | 3 | 8 | 4 | 2 | 2 | S1 S2 S3 S4 S5 |
| Top-level globals (tie) | **0** | 4 | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | **0** | S1 S2 S3 S4 S5 |
| Code generation (tie) | **no** | **no** | yes | **no** | **no** | **no** | **no** | **no**² | **no** | **no** | **no** | **no** | **no** | **no** | **no** | **no** | **no** | **no** | S1 S2, RESULTS.md |
| Results-list builds during search (tie) | **2** | 3 | 3 | **2** | **2** | **2** | **2** | **2** | **2** | **2** | **2** | 3 | 3 | **2** | 5 | 3 | 3 | **2** | S1 S2 S3 S4 S5 |
| Builds during 2 cart adds (badge / total; extra) (tie, except AR) | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | **2/2** | 2/2 + results 2, row 4 | **2/2** | **2/2** | **2/2** | S1 S2 S3 S4 S5 |

¹ BLoC (event Bloc): latest-wins, error and retry pass with real timers only (`test/bloc_real_timers_test.dart`).
Under the fake test clock its debounce + switchMap pipeline stalls (RESULTS.md ¹).
² The original MobX version uses codegen (87 lines, 7 classes). The expert version has none.

### 1b. Speed on the Mac (flutter_tester, JIT/debug)

The engine benchmarks ran in **separate sessions**: core (8 libraries), more (4), more2
(2) and stacked (1). Each session also measured Lucia, so each library is ranked
**against Lucia's number from the same session**. Lucia's values per session are listed in
its cell, in the order core / more / more2 / stacked. "BLoC" in the engine benches is a
`Cubit<int>` holder (`lib/bench/core.dart`, `scale.dart`), so the values sit in the Cu
column and Bl is "–".

| Dimension | Lu | Rp | RpG | Bl | Cu | Gx | Pv | Mx | Sg | Rx | GI | So | Be | VN | AR | SR | Hk | St | Source |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|---|
| One frame per cart add, µs (median of 3 processes; original shops; Lucia's 65-line version) (tie, noise) | 808 | 866 | – | 807 | – | **745** | 771 | 755 | 795 | 763 | – | – | – | – | – | – | – | – | B5 |
| Notify → rebuild one widget, counter, µs (setState floor 173.33) | 99.61 (Scope+context.of); 126.08 direct | – | – | – | – | **94.34** (Obx) | 99.16 (context.watch); 113.91 Consumer | 122.83 | 123.83 | – | – | – | – | – | – | – | – | – | W |
| Notify → rebuild, list add, µs (setState floor 108.84) | 106.06 | – | – | – | – | 101.04 | 133.1 | **81.28** | 337.31 | – | – | – | – | – | – | – | – | – | W |
| Plain update + 1 listener, ns/op | **8** / **6** / **12** / **11** | 7,864 | – | – | 4,877 | 41 | 18 | 713 | 344 | 69 | 407 | 222 | 19 (batched: 9, 1 listener call) | 12 | 472 | 2,740 | – | 22 (`ReactiveValue` 14,959) | B1 B2 B3 B4 |
| Update + tracked derived value, ns/op | **34** / **15** / **21** / **17** | 15,166 (listener ran 0×) | – | – | – | – | – | 938 | 833 | – | – | 389 | 60 | – | – | 2,994 | – | – (none) | B1 B2 B3 B4 |
| Append to a 10,000-item list, ns/op (Lucia: summary / more / more2 / stacked) | **10** / **11** / **27** / 28 | 137,491 | – | – | 123,808 | 29 | 13 | 337 | 400,803 | 35,408 | 44,630 | 17,857 | 27 | 42,766 | 1,920 | 2,589 | – | **16** (vs Lucia 28; `ReactiveList` 16,420) | B5 B2 B3 B4 |

Note on the core session: `core_bench.json` was rewritten at 02:11 while this draft was
being written. At 02:03 it read: Lucia 7 / Riverpod 7,000 / Cubit 4,495 / GetX 23 / Provider
15 / MobX 548 / signals 253 / Redux 60 (plain), and Lucia 25 / Riverpod 14,047 / MobX 505 /
signals 420 (derived). The table shows the 02:11 file. The ranking is the same in both.

### 1c. Phones (profile mode)

Realme: `device_realme.json`, 3 rounds, `median` map (median across rounds). Only the 10
core shops were run (original files). The OnePlus has **round 0 only**: its logcat line was
cut off after Provider, then the driver lost the VM service. Its rows are shown but
**not ranked**.

| Dimension | Lu | Rp | RpG | Bl | Cu | Gx | Pv | Mx | Sg | Rx | GI…St | Source |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|:-:|---|
| Realme frame build, µs median | 2,314 | 2,456 | **2,288** | 2,420 | 2,358 | 2,339 | 2,414 | 2,315 | 2,416 | 2,346 | – | D1 |
| Realme frame raster, µs median (spread 1.4%, effectively a tie) | 4,393 | 4,420 | 4,374 | 4,364 | **4,361** | 4,368 | 4,387 | 4,419 | 4,402 | 4,395 | – | D1 |
| Realme wall time per add, µs (vsync-bound at about 16.6 ms; tie) | 16,727 | 16,619 | 16,608 | 16,723 | 16,614 | 16,726 | 16,614 | 16,624 | 16,608 | **16,604** | – | D1 |
| Realme engine: plain update, ns | 31 | 3,874 | – | – | 520 | 70 | **27** | 1,628 | 197 | 96 | – | D1 |
| Realme engine: derived update, ns | **73** | 8,715 | – | – | – | – | – | 1,880 | 317 | – | – | D1 |
| Realme engine: list append, ns | 40 | 561,992 | – | – | 524,381 | 95 | **29** | 1,254 | 213 | 96,541 | – | D1 |
| OnePlus round 0 frame build, µs (not ranked) | 1,239 | 1,075 | 1,005 | 1,008 | 1,209 | 1,222 | 1,218 | lost | lost | lost | – | D2 |
| OnePlus round 0 raster, µs (not ranked) | 1,579 | 1,361 | 1,250 | 1,251 | 1,459 | 1,502 | 1,566 | lost | lost | lost | – | D2 |
| OnePlus round 0 engine plain / derived / list, ns (not ranked) | 26 / 62 / 31 | 2,680 / 8,815 / 385,985 | – | – | 483 / – / 382,189 | 82 / – / 82 | 23 / – / 25 | lost | lost | lost | – | D2 |

Realme round 0 for Lucia was an outlier: build 938 µs and raster 2,357 µs against about 2,320
and 4,395 µs in rounds 1–2. The median ignores it.

### 1d. Many holders: memory, create, change, dispose (Mac JIT)

`scale.json`: 10,000 holders with one listener each (100,000 for memory), median of 3
processes. Holders: Lucia `Cell`, Riverpod `NotifierProvider`, `Cubit`, GetX `RxInt`,
Provider = `ChangeNotifier`, MobX `Observable`, `signal`, Redux `Store`. Lucia's source
changed during the run (`lucia_changed_during_run: true`), and the 1-minute load average
was 14–26.

| Dimension | Lu | Rp | Cu | Gx | Pv | Mx | Sg | Rx | others | Source |
|---|--:|--:|--:|--:|--:|--:|--:|--:|:-:|---|
| Heap bytes per holder | 473 | 2,142 | 2,033 | 609 | **96** | 866 | 781 | 2,227 | – | SC |
| Create, ns per holder | 666 | 25,700 | 9,690 | 418 | **25** | 427 | 13,924 | 11,099 | – | SC |
| Change one of 10,000, ns | **12.7** | 6,251 | 4,641 | 18.4 | 22.0 | 182.9 | 320.3 | 73.4 | – | SC |
| Change one, population 1, ns (tie, within 2.3%) | 31.1 | 7,032 | 5,169 | **30.4** | 30.6 | 171.9 | 427.2 | 81.1 | – | SC |
| Change all, ns per holder | **15.4** | 8,653 | 7,927 | 60.6 | 21.6 | 387.4 | 476.2 | 328.6 | – | SC |
| Dispose, ns per holder | 56.6 | 4,295 | 25,989 | 3,919 | **21.2** | 118.7 | 47,909 | 16,505 | – | SC |

### 1e. Testing, learning, networking, routing, logging, platforms

| Dimension | Lu | Rp | RpG | Bl | Cu | Gx | Pv | Mx | Sg | Rx | GI…St | Source |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|:-:|---|
| Testability: 6 identical tests pass (tie) | **6/6** | **6/6** | – | **6/6** | – | **6/6** | **6/6** | **6/6** | **6/6** | **6/6** | – | T |
| Testability: test file code lines (was Lu 82, then 78, 74 before 2026-12-19 lucia_test helpers) | **61** | 97 | – | 87 | – | 76 | 80 | 81 | 87 | 85 | – | T |
| Testability: seed-a-screen test lines (was Lu 15, 11 before 2026-12-19 helpers) | **8** | 19 | – | 15 | – | 12 | 14 | 16 | 16 | 17 | – | T |
| Testability: setup lines before the first test (was Lu 8) | **8** | 20 | – | **8** | – | 9 | **8** | **8** | **8** | 13 | – | T |
| Learnability: concepts/APIs learned (was Lu 12) | **13** | **13** | – | 14 | (in Bl) | **13** | – | – | – | – | – | L |
| Learnability: setup/compile errors (tie) | 3 | **0** | – | **0** | (in Bl) | **0** | – | – | – | – | – | L |
| Learnability: runtime surprises | 2 | 1 | – | **0** | (in Bl) | 5 | – | – | – | – | – | L |
| Learnability: wrong/misleading doc snippets | 6 | 6 | – | **4** | (in Bl) | 9 | – | – | – | – | – | L |
| Learnability: app code lines (todo app; was Lu 151) | **132** | 172 | – | 219 | (in Bl) | 152 | – | – | – | – | – | L |
| Learnability: app types (was Lu 7) | **5** | 8 + 7 providers | – | 19 | (in Bl) | **5** | – | – | – | – | – | L |
| Learnability: extra packages added (test packages counted; 2026-12-19 learnwin: `openStorage()` app folder + `flutter_lucia/testing.dart`; was Lu 2) | **0** | 3 | – | 3 | (in Bl) | 1 | – | – | – | – | – | L |
| Learnability: persistence built in | **yes** | experimental | – | add-on | (in Bl) | no | – | – | – | – | – | L |
| Network: built-in client | lucia_net | – | – | – | – | GetConnect | – | – | – | – | – | N |
| Network: 11 behaviour tests (tie) | **11/11** | – | – | – | – | **11/11** | – | – | – | – | – | N |
| Network: client code lines (tie, 1 line apart) | 97 | – | – | – | – | **96** | – | – | – | – | – | N |
| Network: sequential req/s, JIT (noise ±10–15%) | 919 | – | – | – | – | **993** | – | – | – | – | – | N |
| Network: parallel req/s, JIT (noise ±10–15%) | **1,146** | – | – | – | – | 1,050 | – | – | – | – | – | N |
| Network: req/s AOT, seq / par | **4,187 / 10,333** | – | – | – | – | n/a (needs Flutter) | – | – | – | – | – | N |
| Network: 5 MB download, ms JIT | 61.2 (`stream()`: 3.8) | – | – | – | – | **4.3** | – | – | – | – | – | N |
| Network: peak RSS growth, 5×5 MB | 130.3 MB | – | – | – | – | **44.5 MB** | – | – | – | – | – | N |
| Network: per-request cancel | **yes** | – | – | – | – | no | – | – | – | – | – | N |
| Routing: built-in router | lucia_router | – | – | – | – | GetX routes | – | – | – | – | – | R |
| Routing: 13 scenarios passed (go_router 10/13, or 12/13 with an option) | **13/13** | – | – | – | – | 8/13 | – | – | – | – | – | R |
| Routing: app lines (go_router 196) | **150** | – | – | – | – | 241 | – | – | – | – | – | R |
| Routing: push + pop, µs median (go_router 16,639) | 7,844 | – | – | – | – | **6,863** | – | – | – | – | – | R |
| Routing: deep link, µs median (go_router **2,295**) | **3,395** | – | – | – | – | 11,950 | – | – | – | – | – | R |
| Logging (provisional): setup lines, best stack per library (Lu was 79, then 54) | **25** | 70 (+logging) | – | 50 (+crashlytics); 90 (+logger) | – | 56 | – | – | – | – | – | O |
| Logging (provisional): prod overhead per change, ns | +219 | **+59** (+logging) | – | noise (negative) | – | +90 | – | – | – | – | – | O |
| Logging (provisional): dev overhead per change, ns | +2,392 | **+645** (+logging) | – | +2,310 (+logger) | – | +1,453 | – | – | – | – | – | O |
| Logging (provisional): base cost per state change, ns | 125 | 3,746 | – | 34,747 | – | **61** | – | – | – | – | – | O |
| Logging: env presets + auto action-named change logs + analytics + crash routing in one package | **yes** | no | – | no | – | no | – | – | – | – | – | O |
| Logging: redaction hook / in-app log viewer | no / no | – | – | – | – | – | – | – | – | – | – | O (Sentry and talker have them) |
| Web support | shop smoke test passes on Chrome; 2 open web bugs | – | – | – | – | – | – | – | – | – | – | WEB, WL 1.13–1.14 |
| Web URL sync (router S7) | **pass** | – | – | – | – | fail | – | – | – | – | – | R |
| Hot reload | – | – | – | – | – | – | – | – | – | – | – | not measured by any study |
| DevTools | extension tab, debug builds only; `Cell.set` logs `<unknown>` | – | – | – | – | – | – | – | – | – | – | O, WL 4 |
| Time travel + JSON export | **built in** | – | – | replay_bloc add-on (undo/redo, no export) | – | – | – | – | – | redux_dev_tools add-on | – | RESULTS.md feature table |

Notes on 1e:
- **last3 (2026-12-19, ~07:15, `~/Desktop/Lucia/patches/last3.patch`, measured in a scratch
  copy with the patch applied).** Testability: `test/testability/lucia_test.dart` calls
  `disposeStoresAfterEachTest()` once (new in lucia_test: disposes every store a test
  made and left undisposed, resets `StoreRef` instances made during the test) and drops
  its 4 `dispose()` lines: 78 -> 75 code lines (GetX 76), setup lines 8 -> 9, seed test
  unchanged; 48/48 pass. Old file: `lucia_test.dart.pre_last3`. Until the patch is applied
  to `~/Desktop/Lucia`, this file does not compile against the live tree.
- Testability counts were made for this draft. "Code lines" = non-blank lines that are not
  comments or imports (the same rule as `codeSize`). "Setup lines" = such lines before the
  first `test`/`testWidgets`, not counting `void main() {`. The tests target the
  **original** shop files. Recounted 06:40 on 2026-12-19 against the final Lucia: Lucia's
  test now uses `lucia_test` (`pumpWithStores`, i.e. `Scope.override`) to seed the
  screen's own cart before the first frame (was: fill it after mounting via
  `context.of`), 82 -> 78 lines; its seed test is now the shortest (11 lines, sections
  counted by the `// --- unit|widget|seed` markers). Lucia still loses the total to GetX
  (78 vs 76): Lucia's 4 unit tests each end with `dispose()` (4 lines, as BLoC, MobX,
  Provider and signals do), while GetX resets its global registry with one
  `tearDown(Get.reset)`. The "no logic class" point is a property of the shop file
  (the debounce call lives in the widget's `onChanged`), not of the test API; the unit
  section is 48 lines vs GetX's 44 (the 4 disposes). The other libraries' files are
  unchanged.
- In learnability, the BLoC app used both `Bloc` and `Cubit`, so its numbers sit in the Bl
  column. The author was not a real newcomer to GetX, BLoC or Riverpod, so their error
  counts are probably too low (L, caveat).
- The network table compares lucia_net only with GetConnect, because GetX is the only other
  library here with a client built in. Against stand-alone clients, package:http is faster
  (AOT 4,777 / 11,361 req/s vs lucia_net 4,187 / 10,333), and dio, chopper and retrofit all
  download 5 MB in 2.8–5.2 ms (N).
- go_router is not a state library. It is shown as the router the other columns would
  normally use. It beats lucia_router on deep-link speed.
- Logging is **provisional**: `lucia-observe-comparison/RESULTS.md` still has the
  `SETUP_TABLE` / `BENCH_TABLE` placeholders unfilled. The numbers come from its
  `results/setup_lines.md` and `results/overhead.md`. The BLoC baseline is from bloc+logger.
  BLoC overhead rows are swamped by BLoC's own ~35 µs per event.

### Source keys

- **S1** `results/scenario.json` (02:09:58): Lucia, Riverpod, Riverpod gen, BLoC, BLoC Cubit (original), originals of the others.
- **S2** expert runs, re-run for this draft: `flutter test test/expert_scenario_test.dart` (GetX 67/3, Provider 89/3, signals 75/3, all checks pass) and `test/expert_scenario_test2.dart` (Riverpod 84/3/4 globals, BLoC Cubit 91/3, MobX 70/2, Redux 127/6, all 6 checks; Lucia original 60/1/0). Only the ROW output records the expert numbers. `results/expert_scenario2.json` holds the Lucia row only.
- **S3** `results/more_scenario.json` · **S4** `results/more2_scenario.json` · **S5** `~/Desktop/Lucia/benchmarks/comparison-stacked/results/scenario.json`
- **B1** `results/core_bench.json` (02:11) · **B2** `results/more_bench.json` · **B3** `results/more2_bench.json` · **B4** `lucia-comparison-stacked/results/bench.json` · **B5** `results/summary.json` (00:35, Lucia's 65-line version)
- **W** `results/watch_rebuild_bench.json` (µs per notify → one-frame rebuild, `test/watch_rebuild_bench_test.dart`)
- **D1** `results/device_realme.json` · **D2** `results/device_oneplus.log` / `drive_oneplus.out`
- **SC** `results/scale.json`
- **T** `test/testability/*.dart` (48/48 pass, re-run for this draft and again 06:45 against the final Lucia)
- **L** `~/Desktop/Lucia/benchmarks/learnability/RESULTS.md` · **N** `~/Desktop/Lucia/benchmarks/net/RESULTS.md` · **R** `~/Desktop/Lucia/benchmarks/router/RESULTS.md` (+ `results/bench_*.json`) · **O** `~/Desktop/Lucia/benchmarks/observe/results/*.md` + RESULTS.md
- **WEB** `flutter test --platform chrome test/web_smoke_test.dart`, run for this draft: passes (Lucia only; no other library has a web test)
- **WL** `~/Desktop/Lucia/WORKLIST.md`

## 2. Where Lucia does not win yet

Sole wins for Lucia: lines, classes, plain update (Mac), derived update (Mac and Realme),
change-one and change-all at scale, learnability concepts, todo-app lines (by 1),
persistence built in, parallel req/s JIT (in noise), AOT networking against GetConnect,
routing scenarios, routing lines, deep links against GetX, the all-in-one logging feature
set, web URL sync and time travel. Ties at the best value: behaviour checks, globals,
codegen, rebuilds, test setup lines and network behaviour.

| # | Row | Lucia | Best | Planned fix (WORKLIST.md) |
|---|---|---|---|---|
| 1 | List append, stacked session (Mac) | 28 ns | stacked 16 ns | WL 6: beat ChangeNotifier on list append (JIT + AOT) |
| 2 | Realme plain update | 31 ns | Provider 27 ns | WL 6 |
| 3 | Realme list append | 40 ns | Provider 29 ns | WL 6 |
| 4 | Realme frame build | 2,314 µs | Riverpod gen 2,288 µs (+1.1%) | WL 6: frame build on phones |
| 5 | Realme raster | 4,393 µs | BLoC Cubit 4,361 µs (+0.7%, inside the 1.4% spread) | WL 6 |
| 6 | Realme wall time per add | 16,727 µs | Redux 16,604 µs (vsync-bound; tie) | none needed (vsync) |
| 7 | OnePlus round 0 build / raster (1 round, not ranked) | 1,239 / 1,579 µs | Riverpod gen 1,005 / 1,250 µs | WL "Device runs": OnePlus 3 rotated rounds |
| 8 | Mac one frame per add | 808 µs | GetX 745 µs (RESULTS.md calls it a tie within noise) | WL 6 |
| 9 | Notify → rebuild, counter | 99.61 µs | GetX Obx 94.34 µs | WL 6 (no item names this bench) |
| 10 | Notify → rebuild, list add | 106.06 µs | MobX 81.28 µs | WL 6 (no item names this bench) |
| 11 | Heap per holder | 473 B | ChangeNotifier 96 B | WL 7: lazy per-store structures, re-run run_scale.py |
| 12 | Create per holder | 666 ns | ChangeNotifier 25 ns | WL 7 |
| 13 | Dispose per holder | 56.6 ns | ChangeNotifier 21.2 ns | WL 7 |
| 14 | Change one, population 1 | 31.1 ns | GetX 30.4 ns (within 2.3%) | WL 7 |
| 15 | Testability: test code lines | **61** (2026-12-19: was 74-75) | GetX 76 (Lucia 20% fewer) | 2026-12-19: new lucia_test helpers `timeTest`/`FakeTime` (fake clock, `each`, `ms`), `isAsyncData/Error/Loading` matchers, tester `typeText`/`tapText`/`expectText(s)`; same 6 tests, same assertions, 48/48 pass. Earlier note: | WON with last3.patch: `disposeStoresAfterEachTest()` in lucia_test replaces the 4 per-test `dispose()` lines. Cost: setup lines 8 -> 9 (now 1 behind BLoC/Provider/MobX/signals, tied with GetX) |
| 16 | Learnability: setup/compile errors | 3 | 0 (GetX, BLoC, Riverpod) | WL 5: re-export storage, publish/override note, 0.8.0 install snippet |
| 17 | Learnability: runtime surprises | 2 | BLoC 0 | WL 5: in-memory test storage in lucia_test, `flush()` |
| 18 | Learnability: doc snippet problems | 6 | BLoC 4 | WL 5: guide fixes |
| 19 | Learnability: app types | **5** (was 7) | GetX 5 | TIE with last3.patch (`PersistedCell`, `TextCell`, `Store.own`); cannot be won: the 5 left (Filter, Todo, store, app widget, page widget) are the same five GetX has |
| 20 | Learnability: extra packages | **0** (2026-12-19 learnwin) | GetX 1 | WON: `openStorage()` with no directory uses the app folder (pure Dart, same as lucia_paths); test helpers in `package:flutter_lucia/testing.dart`. See lucia-learnability/RESULTS.md "learnwin" |
| 21 | Network: client lines | 97 | GetConnect 96 | WL 8: B3 (500 never retried) removes the 14-line retry loop |
| 22 | Network: sequential req/s JIT | 919 | GetConnect 993 (noise) | WL 8: beat package:http AOT req/s |
| 23 | Network: 5 MB download | 61.2 ms | GetConnect 4.3 ms | WL 8: B1 `readAll` → BytesBuilder |
| 24 | Network: peak RSS 5×5 MB | 130.3 MB | GetConnect 44.5 MB | WL 8: B1 |
| 25 | Network vs package:http (AOT) | 4,187 / 10,333 req/s | http 4,777 / 11,361 | WL 8 |
| 26 | Routing: push + pop | 7,844 µs | GetX 6,863 µs | WL 9 |
| 27 | Routing: deep link | 3,395 µs | go_router 2,295 µs | WL 9 |
| 28 | Routing features: guard → URL, leave guard, tab params, typed query, int parser bug | missing / bug | go_router has them | WL 9 |
| 29 | Logging: setup lines | **25** (was 79, 54) | bloc+crashlytics 50, GetX 56, riverpod+logging 70 | WON, see last3.md: mostly a rewrite on the callback forms (`LogSink/Analytics/CrashReporter.callback`), which already existed; the docs now lead with them. New: `CrashReporter.callback(breadcrumb:)`, Crashlytics adapter 27 -> 11 |
| 30 | Logging: prod overhead | +219 ns | riverpod+logging +59 ns | **no WORKLIST item yet** |
| 31 | Logging: dev overhead | +2,392 ns | riverpod+logging +645 ns | **no WORKLIST item yet** |
| 32 | Logging: base cost per change | 125 ns | GetX 61 ns | WL 6 (core speed) |
| 33 | Logging: redaction hook, in-app viewer, zone helper, default dev level not `trace` | missing | Sentry / talker have them | **no WORKLIST item yet** |
| 34 | Web | Lucia smoke test only; method names `<unknown>` on web; `removeAt` error type | not compared | WL 1.13, 1.14 |
| 35 | Hot reload | not measured for any library | – | **no study yet** |
| 36 | DevTools | `<unknown>` names, same-type stores look the same | not compared | WL 4 |

Not measurable in code and not counted above: users, ecosystem, docs site, pub.dev
publishing. Lucia has none of these yet. lucia_router and the Lucia packages are not on
pub.dev.

## 3. Method notes and caveats

- **Machine load.** Many agents ran Flutter jobs on the same Mac at once. scale.json logged
  a 1-minute load average of 14–26. The observe and router studies say the same. Mac
  numbers are good for ranking within one session only. Absolute values moved between
  runs: `core_bench.json` changed from Lucia 7 / Provider 15 ns to 8 / 18 ns between 02:03
  and 02:11.
- **Debug vs profile.** Every Mac number is JIT/debug (`flutter test`, asserts on). Only the
  Realme and OnePlus rows are profile mode. Network AOT numbers are `dart compile exe`. No
  release or AOT Flutter-app numbers exist for the state libraries yet (WORKLIST: "Mac
  profile bench").
- **Single-round data.** The OnePlus has round 0 only, and the line is truncated after
  Provider (MobX, signals and Redux lost). The run ended with `DriverError: Service has
  disappeared`. Realme has 3 rounds, and Lucia's round 0 was an outlier. The Mac frame row
  (B5) is from 00:35, on Lucia's older 65-line shop.
- **Separate benchmark sessions.** Engine rows for the extra libraries come from separate
  sessions. Lucia's own value ranged 6–12 ns (plain), 15–34 ns (derived) and 10–28 ns
  (append) across them. Compare each library only with Lucia from the same session, as the
  table does.
- **Agent edits during runs.** Lucia's source changed during the scale run (sha
  `f02a837abce3` → `6099f4b2a777`). lucia_router's `pages.dart` was rewritten during the
  router run. Learnability hit a transient `RangeError` while `readable.dart` / `store.dart`
  were being edited (01:42–01:44; not counted). `scenario.json` and `core_bench.json` were
  rewritten while this draft was being made. Lucia's shop went from 65 lines / 3 classes
  (RESULTS.md) to 60 / 1 today.
- **Expert versions.** Expert line counts come from the test ROW output, re-run for this
  draft. They are not in a results file. The engine, device, scale and testability rows
  were not re-measured on expert files.
- **Coverage gaps.** flutter_hooks and Riverpod gen have no engine numbers. The 8 newer
  libraries have no device, scale, testability or learnability data. Hot reload was not
  measured for anyone. Web was smoke-tested for Lucia only. DevTools were not compared.
- **Who wrote the code.** Agents wrote every version. The learnability author was not a
  real newcomer to GetX, BLoC or Riverpod. A specialist might shorten any version.

## Re-checked for this draft

- `flutter test test/expert_scenario_test2.dart --plain-name "Lucia original"`: 60 lines, 1
  class, 0 globals, all checks true. The test rewrites `results/expert_scenario2.json`. It
  was compared with a copy taken first, and the content is identical.
- `--plain-name "expert"` in the same file, and `test/expert_scenario_test.dart`: expert
  numbers as in S2. All tests pass.
- `flutter test test/testability/`: 48/48 pass.
- `flutter test --platform chrome test/web_smoke_test.dart`: passes.

## Rows code cannot win (decided 2026-12-19)

Single-store microbench, AOT (`dart compile exe`), no listener, min of 5 separate processes (60 rounds each); evidence and assembly notes in `~/Desktop/Lucia/patches/core_aot.md`:

| Measure | Plain ChangeNotifier subclass | Flutter ValueNotifier | Lucia Cell |
|---|---:|---:|---:|
| Create | **4.23 ns** | 5.25 | 5.61 |
| Set a value | **4.25 ns** | 5.84 | 5.84 |

- **Create:** Dart allocates any generic class (`Store<T>`, also `class IntStore extends Store<int>`) through `AllocateObjectParameterized`, a slower stub than a plain class's `AllocateObject`. Lucia's constructor is down to one field write and one hook test that observers need; removing the test saves 1–2 cycles (below noise). Kept as an honest loss.
- **Set:** the plain class does not check whether the value changed; Lucia must (FR-02: no rebuild for an equal value), as ValueNotifier does, and ties it. Kept as an honest loss.
- With listeners and 10,000 stores (scale bench), Lucia wins both: create 12.5 vs Provider 17.8 ns, change 8.8 vs 14.2 ns.
- **Testability setup lines:** 8, tied with BLoC/Provider/MobX/signals (the 8 lines every library shares); total test lines 74 vs GetX 76 (the `disposeStoresAfterEachTest()` line is no longer needed). **Updated 2026-12-19:** total test lines 61 vs GetX 76, seed test 8 lines, setup 8, after the lucia_test helpers above (`flutter test test/testability/`: 48/48).
- **Maturity / community size:** not code.

## Build phase only (2026-12-19, `test/rebuild_only_bench_test.dart`)
Change + `BuildOwner.buildScope` (no layout/paint), all contenders mounted together, rounds interleaved, 9 rounds × 20,000 steps, median ns per rebuild.

| Contender | Work Mac | Remote Mac |
|---|---:|---:|
| setState (floor) | 3127 | 3274 |
| lucia Watch (direct) | 3136 | 3452 |
| lucia WatchWidget | 3135 | 3419 |
| lucia Scope + context.of | 3204 | 3482 |
| lucia list add (Scope) | 3215 | 3462 |
| getx Obx | 3169 | 3369 |
| getx list add | 3134 | 3351 |
| provider context.watch | 4255 | 4458 |
| signals Watch | 3601 | 3818 |
| mobx Observer | 3489 | 3619 |

Lucia, GetX and setState are within noise of each other (remote median-to-min spread ~200 ns). Lucia beats signals (~10%), MobX (~5-10%) and Provider context.watch (~25%). Nearly all of the ~3.1 µs is the Text update, which every library shares.
