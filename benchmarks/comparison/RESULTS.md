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
