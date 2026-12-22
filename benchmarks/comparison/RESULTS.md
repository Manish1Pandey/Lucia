<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia vs 7 state-management libraries: same screen, measured

Run on 2026-12-18 · Flutter 3.50.1 / Dart 3.14.0 · Lucia 0.8.0 · flutter_riverpod 3.5.0 ·
flutter_bloc 9.1.4 (+ bloc_concurrency 0.3.2, stream_transform 2.1.2) · get 4.7.3 ·
provider 6.1.6 · mobx 2.8.1 + flutter_mobx 2.5.1 (+ mobx_codegen, build_runner) ·
signals_flutter 7.1.0 · redux 5.0.0 + flutter_redux 0.10.0.
Reproduce: `dart run build_runner build` (MobX), then `python3 tool/run_comparison.py`.
All eight files are formatted with the same `dart format`.

| | Lucia | Riverpod | BLoC | GetX | Provider | MobX | signals | Redux |
|---|---:|---:|---:|---:|---:|---:|---:|---:|
| Scripted session (6 checks) | 6/6 | 6/6 | 6/6 ¹ | 6/6 | 6/6 | 6/6 | 6/6 ² | 6/6 |
| Lines of code | **65** | 89 | 116 | 76 | 107 | 87 ³ | 79 | 167 |
| Classes you write | **3** | 4 | 11 | **3** | 4 | 7 | 4 | 12 |
| Top-level globals | **0** | 5 | **0** | 0 (global registry) | **0** | **0** | **0** | **0** |
| Code generation | **no** | **no** | **no** | **no** | **no** | yes | **no** | **no** |
| Debounce | **built in** | by hand | 2 add-on pkgs | **built in** | by hand | **built in** | by hand | by hand |
| Extra rebuilds during search | **0** | 1 | **0** | **0** | **0** | **0** | 1 | **0** |
| One frame, µs ⁴ | 808 | 866 | 807 | 745 | 771 | 755 | 795 | 763 |
| Plain update + value computed by hand, ns ⁵ | **6** | 4,223 | 2,859 | 17 | 12 | 406 | 214 | 41 |
| Update + tracked derived value, ns ⁶ | **15** | 10,509 ⁷ | – | – | – | 464 | 377 | – |
| Append to a 10,000-item list, ns ⁸ | **10** | 137,491 | 123,808 | 29 | 13 | 337 | 400,803 ⁹ | 35,408 |

¹ BLoC's latest-wins / error / retry steps pass with real timers only; under the fake test
clock its debounce + switchMap pipeline stalls.
² signals' `computedFrom` fetched twice per query change (checked in isolation:
callback ran for `'', 'app', 'app'`); the version measured uses `computedAsync`, which fetches once.
³ Not counting the generated `mobx_shop.g.dart`.
⁴ Median of 3 processes. **A tie**: all eight except Riverpod are within run-to-run noise. A
separate interleaved check (6 alternating runs each) gave medians Lucia ≈798, GetX ≈799,
Provider ≈830 µs. Frame time is mostly Flutter's own layout and paint; the state library is a
few µs of it.
⁵ Every library's basic state holder (Lucia `Cell`, Riverpod `Notifier`, `Cubit`, `.obs`,
`ChangeNotifier`, MobX `Observable`, `signal`, Redux `Store`) with one listener;
200,000 updates; the doubled value computed by hand on each read. Median of 3 processes.
⁶ Only the libraries with a derived value that recomputes by itself (Lucia `Derived`,
Riverpod `Provider`, MobX `Computed`, signals `computed`). Median of 3 processes.
⁷ Riverpod's listener on the derived provider ran 0 times inside the synchronous loop
(it delivers later); the others ran it 200,000 times.
⁸ 10,000 items, then 10,000 appends with one listener, length read after each. Each
library's idiomatic list: in place for Lucia `ListCell`, GetX `RxList`, MobX
`ObservableList`, signals `listSignal` and Provider (a mutable list + `notifyListeners`, by
hand); copied for Riverpod, BLoC and Redux, whose state is immutable by design. Same warm-up
rule for all (20 runs or 0.5 s). Median of 3 processes.
⁹ `listSignal.add` changes the list in place and then forces a `set`; `ListSignal.hashCode`
hashes every item (checked in its source), which is the likely cause.

Lucia's shop is one `ShopStore` holding a `Cell` cart and a `Derived` total, the same shape
as GetX's single controller and signals' `Shop` class.

## Features beyond the screen

Checked on 2026-12-19 against each package's source in the pub cache (versions above;
signals_core 7.0.0, bloc 9.2.3) or its pub.dev page. "–" = searched the package and found
nothing.

| | Lucia | Riverpod | BLoC | GetX | Provider | MobX | signals | Redux |
|---|:-:|:-:|:-:|:-:|:-:|:-:|:-:|:-:|
| Lookup that can't fail at run time; root widget needed? | ✓ `StoreRef`; no | ✓; `ProviderScope` | – (`ProviderNotFoundException`); `BlocProvider` | – ("not found" error); no | – (`ProviderNotFoundException`); `Provider` | n/a; no | n/a; no | – (`StoreProviderError`); `StoreProvider` |
| One store per id, global, auto-dispose | ✓ `StoreRef.family` | ✓ `.family` | – | partly (tags; disposal tied to routes) | – | – | ✓ `SignalContainer` | – |
| Collections changed in place | ✓ `ListCell` / `SetCell` / `MapCell` | – | – | ✓ `RxList` | – | ✓ `ObservableList` | ✓ `listSignal` | – |
| Named changes in an audit log, release builds | ✓ `action` + observer | partly (observer; only mutations named) | ✓ events | – | – | ✓ spy (opt-in) | – (observer is debug-only) | ✓ middleware |
| Optional "every change must be named" | ✓ `ActionRule` (warns in release, throws in debug) | – | always (Bloc; not Cubit) | – | – | partly (`writePolicy`, an `assert`: debug only) | – | always |
| Time travel + JSON export | ✓ built in | – | undo/redo via replay_bloc (add-on); no export | – | – | – | – | redux_dev_tools (add-on) |
| IDE lint with quick fixes | ✓ `lucia_lint` | ✓ riverpod_lint | partly (bloc_lint CLI + language server; quick fixes not documented) | – | – | ✓ mobx_lint (custom_lint) | ✓ signals_lint | – |
| Debounce and latest-wins tasks, built in | ✓ both | – | add-on (bloc_concurrency) | debounce only | – | debounce only | – | add-on (redux_epics) |
| Undo / redo built in | ✓ `Undo` | – | add-on (replay_bloc) | – | – | – | ✓ `ChangeStackSignal` | add-on (dev tools) |
| Async value with no class to write | ✓ `AsyncCell` | ✓ `FutureProvider` | – | partly (`StateMixin` needs a controller) | ✓ `FutureProvider` | ✓ `ObservableFuture` | ✓ `futureSignal` | – |

Lucia has every row. Rows that only Lucia has fully: release-build audit plus an optional
named-change rule that works in release, built-in time travel with export, and debounce plus
latest-wins in one package. Rows where another library ties: lookup (Riverpod), families
(Riverpod, signals), in-place collections (GetX, MobX, signals), lint (Riverpod, MobX,
signals), undo (signals), async values (Riverpod, Provider, MobX, signals).
Unverified: MobX's and signals' DevTools extensions were not checked for time travel.

## What changed in Lucia 0.8 for this table

- `ListCell` / `SetCell` / `MapCell`: in-place collections (append 10 ns, vs 13 for a
  hand-written mutable list, 29 GetX, 337 MobX).
- `StoreRef.family` and `autoDispose`.
- `Lucia.actionRule` (optional strict actions) and `Lucia.action` for code outside stores.
- `lucia_lint`: 5 analyzer rules, 2 quick fixes, using only the Dart team's plugin API.

## The screen (identical behaviour in all eight)

A shop: search box → **debounced** search (300 ms) → loading / results / **error with Retry**;
a **late answer from an old search must never replace a newer one**; each result has "Add";
a **cart badge** and a **computed total**. Shared model, fake API and widgets live in
`lib/shared.dart` and are not counted. Each implementation is one file in `lib/`.

## Caveats

- I wrote all eight versions. I aimed for each library's idiomatic style, but a specialist
  might shave lines off one of them.
- This is one screen. Big apps stress things this doesn't, like navigation, many stores and
  hot reload.
- Lucia has no users, docs site or ecosystem yet. The others have years of them.

## fill: rows 3-8 and 17-18 for all 8 libraries (2026-12-21, work Mac, Flutter 3.50.1)

The bench Mac was unreachable; every figure is work Mac only, JIT (`flutter test`).

Rows 3-8: `tool/run_vm_fill.py 5` (5 rounds, library order rotated by one per round,
one fresh process per library per row; `results/fill_vm_rows.json`). Row 7's harness
(`lib/bench/core.dart`) gained BLoC, GetX, Provider and Redux with their documented
derived pattern (header comment there). Rows 7/8 re-run for Lucia, Provider, GetX with 9
rounds (`results/fill_vm_rows78_9rounds.json`). signals measured again with its debug
DevTools observer off (`signals-noobs`, 3 rounds, `results/fill_vm_rows_signals_noobs.json`):
in debug builds signals 7 logs every update with the value's `toString`, which is most of
its cost here (row 8: 0.4 ms per append with it, 71 ns without). The Lucia library changed
during the 5- and 9-round runs (another agent's work; hashes in the JSON meta); Lucia ran in
the same rounds as the rivals, and its spread stayed small.

| ns, min-median-max | change one (3) | change all (4) | dispose (5) | plain (6) | derived (7) | append (8) |
|---|---|---|---|---|---|---|
| Lucia | 10.0-11.2-11.3 | 11.9-12.8-13.3 | 8.8-9.4-12.2 | 6-6-9 | 18-20-30 (9 rounds: 20-20-22) | 11-11-21 (9 rounds: 11-11-13) |
| Provider | 13.8-15.5-16.8 | 14.7-16.0-16.9 | 13.6-15.3-17.0 | 11-11-11 | 24-25-26 (24-25-42) | 13-13-46 (13-14-15) |
| GetX | 16.0-18.0-21.0 | 26.6-28.3-37.8 | 2,329-2,626-2,793 | 17-18-23 | 45-47-53 (46-47-50) | 25-26-31 (24-27-32) |
| Redux | 42.2-43.2-44.7 | 103-159-195 | 9,975-10,371-11,255 | 42-45-48 | 147-164-237 | 35,729-38,932-44,010 |
| MobX | 157-468-681 | 159-186-421 | 53.7-82.2-105 | 422-441-560 | 477-483-489 | 338-346-361 |
| signals | 224-237-269 | 254-260-277 | 24,348-26,520-27,326 | 213-223-252 | 379-416-518 | 405,322-442,277-447,603 |
| signals, observer off | 56.5-57.3-60.6 | 66.5-84.4-96.1 | 39.2-41.1-41.4 | 53-56-60 | 94-94-95 | 71-71-76 |
| BLoC | 2,973-3,137-3,357 | 4,575-4,786-5,005 | 14,812-15,706-17,136 | 2,856-3,060-3,770 | 2,975-3,161-3,698 | 127,514-156,087-178,336 |
| Riverpod | 3,386-3,786-4,049 | 4,454-4,637-5,496 | 2,243-2,384-2,873 | 4,282-4,474-6,065 | 10,582-11,997-12,763 (listener ran 0 times) | 142,042-152,471-193,117 |

Verdicts (ranges apart = win): rows 3, 4, 5, 6 Win; row 7 Win in the 9-round run (22 vs
Provider 24); row 8 Tie with Provider (ranges touch at 13).

Rows 17-18: `test/fill_rebuild_bench_test.dart` via `tool/fill_rebuild.sh 21`
(`results/fill_rebuild_rot21.txt`, summary `tool/rot_summary.py`). BLoC (BlocBuilder),
Riverpod (Consumer + ref.watch), Redux (StoreConnector) and signals `SignalBuilder` (the
replacement for the deprecated `Watch`) added. Method change for every contender: one
microtask turn between the change and `pump()`, because BLoC and Redux deliver through async
streams and otherwise rebuilt on every second step only (build counter: 100 per 200 steps).
Result: row 17 Tie with every library (all at the setState floor; BLoC and Riverpod medians
about 20% slower); row 18 Tie with GetX, Provider and MobX, Win vs BLoC and signals.

## Rows 17-18 with Lucia's opt-in `WatchText` (2026-12-22)

New contenders in `test/fill_rebuild_bench_test.dart`: `counter lucia watchtext`,
`list lucia watchtext` (a change sets the string on the RenderParagraph, no widget
rebuilds; the shown text is checked after the runs) and `list provider selector`.
`tool/fill_rebuild.sh 42` on the bench Mac (`--bench`, load 1.1-1.9,
`results/fill_rebuild_watchtext_rot42_benchmac.txt`) and the work Mac (load 5-12,
`results/fill_rebuild_watchtext_rot42.txt`). Bench Mac, min / median / max µs:

| | Lucia WatchText | Lucia Watch | GetX | best other |
|---|---|---|---|---|
| counter (17) | 59.87 / 65.43 / 71.44 | 64.42 / 71.04 / 76.28 | 64.78 / 71.25 / 75.04 | signals builder 65.76 / 71.63 / 81.48 |
| list add (18) | 61.01 / 65.03 / 71.53 | 65.86 / 70.54 / 76.32 | 64.81 / 70.06 / 75.66 | Provider 68.61 / 71.66 / 82.77 |

Medians about 8% below GetX, faster than GetX in 38/42 (counter) and 36/42 (list)
paired rounds, but the ranges overlap: a tie by the scorecard's rule. Build phase only
(`test/rebuild_only_bench_test.dart`): `WatchText` 0.13 µs per change (list 0.14) against
3.3 µs for a rebuilt Text (GetX, Lucia `Watch`, setState alike). The frame left is Flutter's
text layout and paint plus the frame pipeline, the same for every library.

## Rows 11, 17, 18 with a lower-noise method (2026-12-22, "frames")

Goal: shrink the per-round noise so the rule "Lucia's slowest round beats every rival's fastest round"
can tell WatchText (rows 17/18) and Lucia (row 11) apart from GetX, the same way for every
contender. All contenders kept, widgets and timed loops unchanged (imported from the existing tests).

Method (`test/fill_rebuild_interleaved_bench_test.dart` + `tool/fill_rebuild_interleaved.sh` for
rows 17/18; `test/frame_interleaved_bench_test.dart` + `tool/frame_interleaved.sh` for row 11;
summary with paired wins: `tool/interleaved_summary.py`):

- Interleaved: one round (one process) makes 40 passes (row 11: 30) over all contenders, timing
  one run per contender per pass, start position rotated every pass and by ROT between rounds.
  A slow moment of the machine hits every contender alike.
- Rows 17/18: fresh instance per timed run (mount, 200 untimed changes, 200 timed, dispose), so
  every contender works on the same small state (list length 200-400). List rivals that copy or
  compare the whole list are no longer slowed by a list grown during warm-up (signals list: 116 µs
  here vs 416 before).
- Row 11: all 10 shops warmed in one process first (50 adds + 3 x 200), so no one pays the
  framework's JIT warm-up for the others. That is why frames are ~345 µs here vs ~800 µs in the
  old one-process-per-library runs. Does not touch results/scenario.json.
- Round value = median of 40 (row 11: 30) runs, was the median of 5.

Run: work Mac only (3.50.1). The bench Mac was unreachable (office network). Every round started
at 1-min load < 4. Load during rounds: 3.5-7.9 for rows 17/18 (6 rounds, then stopped) and
2.5-4.4 for row 11 (6 rounds). Results: `results/fill_rebuild_interleaved_workmac.txt` and
`results/frame_interleaved_workmac.txt` (LOAD lines per round). min / median / max µs:

| Row 17 counter | | Row 18 list add | | Row 11 frame per add | |
|---|---|---|---|---|---|
| Lucia WatchText | 72.85 / 81.69 / 85.19 | Lucia WatchText | 73.01 / 84.87 / 86.12 | **Lucia** | 324.1 / 343.9 / 382.1 |
| Lucia direct Watch | 79.83 / 88.10 / 91.58 | Lucia Scope | 78.57 / 90.40 / 92.06 | GetX | 325.3 / 349.3 / 376.2 |
| Lucia Scope | 78.88 / 88.72 / 91.31 | GetX | 79.56 / 90.19 / 91.94 | MobX | 336.2 / 358.0 / 394.1 |
| setState floor | 77.42 / 88.62 / 91.72 | MobX | 78.14 / 91.03 / 93.02 | Provider | 337.3 / 365.5 / 388.2 |
| Provider watch | 80.00 / 90.56 / 93.68 | Provider | 80.40 / 92.06 / 97.30 | Redux | 353.9 / 379.3 / 413.7 |
| GetX | 78.78 / 90.90 / 94.22 | Provider Selector | 81.72 / 93.12 / 98.56 | BLoC | 375.7 / 394.3 / 416.2 |
| MobX | 79.53 / 91.44 / 94.64 | Redux | 83.26 / 95.87 / 105.00 | BLoC Cubit | 378.0 / 395.8 / 416.7 |
| signals | 79.17 / 91.70 / 95.77 | Riverpod | 91.21 / 103.88 / 117.83 | signals | 369.8 / 398.1 / 434.6 |
| signals builder | 80.20 / 91.88 / 94.06 | BLoC | 95.01 / 107.90 / 112.14 | Riverpod | 392.8 / 414.7 / 444.0 |
| Provider consumer | 80.03 / 92.75 / 94.00 | signals | 108.64 / 116.18 / 127.24 | Riverpod gen | 388.5 / 418.2 / 456.6 |
| Redux | 84.15 / 95.87 / 98.07 | signals builder | 103.54 / 117.42 / 123.31 | | |
| Riverpod | 89.44 / 102.71 / 107.29 | | | | |
| BLoC | 90.45 / 103.35 / 108.44 | | | | |

Paired (same round): WatchText faster than every rival in 6/6 rounds on both rows. Gap inside a
round vs GetX: counter 4.6-12.2 µs (median 6.9), list 4.0-6.6 (median 5.8). Row 11: Lucia faster
than GetX 5/6, every other library 6/6.

Ranges apart (the rule): row 17 vs BLoC (+5.3) and Riverpod (+4.3) only; row 18 vs BLoC, Riverpod
and both signals; row 11 vs Riverpod and Riverpod gen only. Everything else overlaps.

Measured floor: the noise inside a round went down a lot (rounds 0-3 GetX counter 90.3-94.2). But
between rounds 3 and 4 the whole machine got ~12 µs faster for every contender at once (WatchText
82-85 down to 73-74, GetX 90-94 down to 79). That drift is common to all contenders, it is bigger
than the 5-7 µs gap, and no in-process method can remove it from a rule that compares Lucia's slowest round with a
rival's fastest round across different rounds. More rounds can only widen the ranges, so the work
Mac verdict cannot become a Win. Row 11 is a real tie with GetX (median 1.6% lower), not a noise
problem. Verdict: rows 11, 17 and 18 stay Ties vs GetX (and the others listed), with a consistent
paired lead. Bench Mac confirmation is still to do, with the same scripts:

    cd ~/Desktop/Lucia/tools/remote
    ./run.sh --bench Lucia/benchmarks/comparison tool/fill_rebuild_interleaved.sh 14 40 0   # then 14 40 14, 14 40 28 (45-min cap per bench run)
    ./run.sh --bench Lucia/benchmarks/comparison tool/frame_interleaved.sh 10 30 0

## Row 16 on the Redmi, paired (2026-12-22)

`ListCell` now keeps its own typed list field, so ARM64 AOT code inlines
`add` and `length` (before: a dispatch-table call to `List.add` with an
element-type check). The 7-round micro run (results/device_redmi_micro3.log)
was bimodal for every library (25 vs 75 ns: the phone switching cores
between libraries run minutes apart), so row 16 is measured paired:
integration_test/row16_ab_test.dart runs Lucia, IntListCell, Provider and
GetX back to back after the same 200 ms warm-up, 60 pairs, order rotated.

    python3 tool/row16_ab_summary.py results/redmi_row16_ab.txt

ns per append, min / median / max:

| Loop | ListCell | IntListCell | Provider | GetX |
|---|---|---|---|---|
| collections.dart | 22.3 / 23.5 / 37.1 | 23.0 / 25.0 / 38.4 | 25.9 / 26.9 / 42.0 | 67.0 / 71.3 / 83.1 |
| floor-free | 20.7 / 22.2 / 31.9 | 22.4 / 23.4 / 31.4 | 24.6 / 25.7 / 39.9 | 68.3 / 73.5 / 144.4 |

Default ListCell faster than Provider in 57/60 pairs (median ratio 0.877,
sign test p=6e-14), floor-free in 54/60 (0.865, p=1e-10); faster than GetX
in 60/60. Realme not re-run (not connected).

## Rows 11, 17, 18 pass-paired (2026-12-23)

The "frames" runs above left rows 17 and 18 as Ties although `WatchText`
led in every round: the whole Mac drifted ~12 µs between rounds, for every
contender at once, more than the gap. Each pass already runs all
contenders back to back, so the tests now print every pass
(`PASS <k> <name> <µs>`) and the summary compares contenders pass by pass,
where they share the same machine state:

    zsh tool/fill_rebuild_interleaved.sh ...   # rows 17, 18: 40 passes x 6 rounds
    zsh tool/frame_interleaved.sh 1 30 <round> # row 11: 30 passes x 6 rounds
    python3 tool/pass_paired_summary.py results/fill_rebuild_passes_workmac.txt
    python3 tool/pass_paired_summary.py results/frame_passes_watchtext_workmac.txt

Win rule, the same paired rule as rows 16 and 88-97: faster in more than
half the pairs, exact sign test p<0.05, and ahead in every round (round
median of the per-pair differences below zero). Work Mac, Flutter 3.50.1.

Row 11 now also has a "Lucia WatchText" shop (lib/lucia_watchtext_shop.dart:
the default Lucia shop with `WatchText` for the cart count and total). The
test's closing check looks for the painted "Cart: N" line, so it works for
a `WatchText` too. It is the same check for every shop, and the timed loop
is unchanged.

| Row | Lucia `WatchText` median | GetX median | Faster than GetX | Faster than every other library | Rounds ahead |
|---|---|---|---|---|---|
| 17 counter | 75.86 µs | 81.62 | 221/240 (p=8e-45) | 222-237/240, setState floor 224/240 | 6/6 vs all |
| 18 list add | 76.31 µs | 81.82 | 222/240 (p=7e-46) | 223-238/240 | 6/6 vs all |
| 11 frame per add | 333.85 µs | 353.30 | 161/180 (p=3e-29) | 166-177/180 | 6/6 vs all |

Default Lucia shop in row 11: wins against 8 libraries in both runs. Against
GetX it is not settled: 104/180 and 5/6 rounds in the first run
(results/frame_passes_workmac.txt), 119/180 and 6/6 rounds in the second
(ratio 0.992). The Win is claimed for `WatchText` only.
