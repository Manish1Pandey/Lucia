<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# lucia_router vs go_router vs GetX routing: the same app, measured

Date: 2026-12-19 (lucia_router numbers re-measured 03:06–03:28 IST after lucia_router changed). Flutter 3.50.1 (stable, Dart 3.14), macOS host, `flutter test`, plus a profile-mode macOS run (section 3b).

| Package | Version | Where from |
|---|---|---|
| lucia_router | 0.8.0 (path, `../lucia/packages/lucia_router`), changed on 2026-12-19 (see "Update" below) | not on pub.dev (API returns 404) |
| go_router | 18.2.1 | pub.dev, latest (published 2026-12-14) |
| get | 4.7.3 | pub.dev, latest (published 2025-11-24) |

## Update, 2026-12-22: `heroes: false` reference line for row 58

lucia_router got an optional `Tabs(heroes: false)` / `Shell(heroes: false)`
(default `true`, unchanged): those navigators get no hero controller, like
GetX's nested navigators, so no push or pop checks the page being left for
heroes. The fm app's `createApp({heroes})` passes it to its `Tabs`.
`profile_bench_fm_test.dart` keeps every line and adds, beside the default
`lucia_router_fm` line, `lucia_router_fm_norestore` with
`--dart-define=NORESTORE=true` and `lucia_router_fm_norestore_noheroes`
(restoration off + heroes off, the like-for-like line against GetX) with
`--dart-define=NOHEROES=true`. `profile_phases_fm_test.dart` shows the new
line as a fifth column.

Sanity run, work Mac (macOS app, profile, phases pass of
`profile_phases_fm_test.dart`, 10 warm-up + 40 timed pairs, one run, load
3.9 at start; the widget pass was cut by a 15-minute time limit), µs per
push or pop:

| phase | lucia | go_router | GetX | lucia, restoration off | lucia, restoration off + heroes off |
|---|---|---|---|---|---|
| push CALL | 123.8 | 227.6 | 281.3 | 114.0 | 105.0 |
| push BUILD | 1,625.7 | 2,165.9 | 1,471.5 | 1,650.3 | 1,466.6 |
| push POST_FRAME | 66.2 | 256.3 | 9.9 | 36.7 | 14.9 |
| push engine buildDuration | 2,681.1 | 3,292.5 | 2,799.6 | 2,719.2 | 2,618.5 |
| pop CALL | 58.3 | 413.5 | 175.2 | 59.0 | 61.7 |
| pop BUILD | 453.0 | 1,229.6 | 494.1 | 462.8 | 505.9 |
| pop POST_FRAME | 41.3 | 222.3 | 13.9 | 19.4 | 19.7 |

With heroes off the push frame's BUILD drops to GetX's (1,467 vs 1,472)
and the push's POST_FRAME to 15 µs; pop is within one run's noise. Not a
row 58 result: row 58 is measured on the bench Mac's emulator.

Bench Mac emulator command (lb_exec boots the headless `lucia_bench` AVD
inside the queued run, `--bench`), from the work Mac:

    cd ~/Desktop/Lucia/tools/remote && ./run-android.sh --bench Lucia/benchmarks/router \
      flutter drive --profile -d DEVICE --driver=test_driver/integration_test.dart \
      --target=integration_test/profile_bench_fm_test.dart \
      --dart-define=ROUNDS=8 --dart-define=N=40 --dart-define=DEEP_N=24 \
      --dart-define=NORESTORE=true --dart-define=NOHEROES=true

Run 2026-12-23 (results/row58_noheroes_benchmac.log; stopped by the run's
time limit in round 8, after every line's round 8 except default Lucia and
go_router). Push + pop µs per round:

| line | rounds | min / median / max |
|---|---|---|
| lucia, restoration off + heroes off | 8 | 7,059 / 7,591 / 10,282 |
| GetX | 8 | 6,972 / 8,066 / 8,505 |
| lucia, restoration off | 8 | 7,358 / 8,139 / 9,459 |
| lucia (default) | 7 | 7,481 / 7,785 / 9,654 |
| go_router | 7 | 3,719 / 9,752 / 10,622 |

The like-for-like line is faster than GetX in 5 of 8 rounds (sign test
p=0.36) and the ranges overlap: row 58 stays a Tie. go_router's 3,719
round is an outlier next to its other six (9,530-10,622).

Pass-paired run, 2026-12-23 (`--dart-define=PASSES=60 --dart-define=BLOCKS=6
--dart-define=N=12 --dart-define=DEEP_N=12 --dart-define=NOHEROES=true`):
every pass runs each router back to back (launch, 3 warm-up and 12 timed
push + pop pairs, the pass's median), start rotated per pass. The run hit
the 2 h limit after 50 passes (results/row58_passes_benchmac.txt;
`python3 ../comparison/tool/pass_paired_summary.py results/row58_passes_benchmac.txt`):

| line | median µs | vs GetX | vs go_router |
|---|---|---|---|
| lucia | 7,576 | faster 32/50 (p=0.06), 4/5 blocks | 45/50, 5/5 |
| lucia, restoration off + heroes off | 7,562 | faster 30/50 (p=0.2), 4/5 blocks | 42/50, 5/5 |
| GetX | 7,759 | | |
| go_router | 9,040 | | |

Pairing removes the emulator's slow spells; what is left is a 2-4% gap
inside push-to-push spread, so row 58 stays a Tie with GetX.

Long run after the back-signal fix, 2026-12-23: lucia_router now sends one
Android back signal per navigation batch (3 platform messages per push + pop
instead of 10, the same as GetX) and the snack-bar clearance no longer asks
for an extra frame. Two sessions of `PASSES=50 BLOCKS=5`, combined as 100
passes in 10 blocks (results/row58_long_benchmac.txt, session logs
row58_long_s1.log and row58_long_s2.log):

| line | median µs | vs GetX | vs go_router |
|---|---|---|---|
| lucia | 7,515 | faster 56/100 (p=0.3), 6/10 blocks | 85/100, 10/10 |
| lucia, restoration off + heroes off | 7,430 | faster 64/100 (p=0.007), 6/10 blocks | 90/100, 10/10 |
| GetX | 7,782 | | |
| go_router | 8,980 | | |

The like-for-like line passes the sign test but is behind GetX in 4 of 10
blocks, so row 58 stays a Tie. The one frame per transition that Lucia still
spends over GetX comes from Flutter's pages-API Navigator starting the route
animation during the build frame.

## Update, 2026-12-19 03:15 IST: lucia_router changed

After the first measurement, lucia_router was changed to close every gap in sections 3 to 6, and the lucia numbers below were measured again (sections 2 and 3). Changes:
- **Bug fixed:** the built-in `int`, `double` and `num` readers accept only canonical text, so `/list/0x10`, `/list/+5`, `/list/%205` and `/list/007` are now 404s (section 6).
- **Guards redirect to URLs:** `Destination.url('/login?x=1')` works as a guard answer and everywhere a destination does.
- **Back to the deep link after sign-in, by the guard:** `to.detour(login)` sends the user to `/login?from=<url>`, and the router returns there by itself as soon as the guards allow it. The lucia app now uses it: its login page only calls `auth.signIn`, and S4 still passes.
- **Leave guards:** `leave:` on a screen, or a `LeaveGuard` widget (go_router's `onExit`), asked for back, the edge-swipe and predictive-back gestures, browser back, `go`, `replace`, `backTo` and tab resets.
- **Tabs:** tab roots may take path parameters (`initialOf:`, `tabs.select(i, team(7))`), and `container:` replaces the `IndexedStack` (a `PageView`, or only the selected tab), with state kept and restored.
- **Typed query parameters:** `Query<int>('page', defaultValue: 1)`, lists, enums and nullable values, read with the same canonical readers and checked when a URL is matched.
- **Speed:** route matching walks a precompiled segment tree instead of testing every screen; a navigation rebuilds only the navigators whose screens changed (a push in a tab no longer rebuilds the tab bar or the other tabs' navigators; a tab switch no longer rebuilds any navigator); the router's own rebuild stops at a cached root widget; browser back keeps the screens that stay; the URL report sends one platform message instead of two; guards' lists are made once per screen; screen-view logging and analytics run with the next frame, not in the frame that shows the screen.

All 13 scenarios still pass for lucia_router. lucia_router's own suite went from 50 to 76 tests.

## First measurement

lucia_router was being edited by someone else while this ran: `lib/src/pages.dart`
(its own page routes, sheets and snack bars, with no material_ui dependency)
appeared at 02:02, and changed again during the final run. The final numbers
are from `router.dart` sha256 `3c9e238a8334…`, `screens.dart` `00114f6437ad…`,
`tree.dart` `63c6921bcb24…`, `views.dart` `1f6acb7e8e53…`, and `pages.dart`
`2ec1e4726812…` / `0bee3d1e78f5…`. All lucia scenarios passed both before and
after the rewrite.

## The app (the same in all three)

| File | Router |
|---|---|
| `lib/lucia_app.dart` | lucia_router |
| `lib/go_app.dart` | go_router |
| `lib/getx_app.dart` | GetX |

The app has:
- `/login?from=…`, a sign-in page;
- a two-tab shell: tab A is `/` → `/list` → `/list/:id?ref=…`, tab B is `/settings` (with a stateful tap counter) → `/settings/about`;
- an auth guard: signed out, any page goes to `/login?from=<original URL>`, and signing in goes back to that URL;
- signing out from anywhere goes to login;
- a 404 page;
- `id` is an `int` (`/list/abc` is a 404), and the detail page pops a `String` result back to the list.

Run one: `flutter run --dart-define=ROUTER=lucia|go|getx`.

GetX 4.7.3 still imports the deprecated `package:flutter/material.dart` (deprecated since Flutter 3.47), so its file uses that library. The other two use `material_ui`.

## 1. Behaviour

There is one test file per router: `test/lucia_router_test.dart`, `test/go_router_test.dart` and `test/getx_test.dart`. Each one gives a small adapter to the same scenarios in `test/support/harness.dart`, so every router gets identical steps and identical assertions:
- deep links come from the platform (`handlePushRoute`);
- back is the system back button (`handlePopRoute`);
- URL sync is what the app sends to the engine on `flutter/navigation` (`routeInformationUpdated`);
- browser back replays a stored history entry (`pushRouteInformation` with its state);
- process death is `restartAndRestore()` with a brand-new router.

A failing scenario is listed in the adapter's `knownFailures` with the reason, and it is skipped with that reason in its name. To see those failures, run `flutter test --dart-define=RUN_KNOWN_FAILURES=true`. All 9 were confirmed to fail.

Re-run on 2026-12-19 03:06 IST after the lucia_router changes: the same results (13/13, 10/13, 12/13, 8/13).

| Scenario | lucia_router | go_router (default) | go_router + `optionURLReflectsImperativeAPIs` | GetX |
|---|---|---|---|---|
| S1 signed out at `/` → login → sign in → home | pass | pass | pass | pass |
| S2 home → list → detail `/list/2?ref=list`, `int` id, result back to the caller | pass | pass | pass | pass |
| S2b router API reports the pushed location | pass | pass (`router.state.uri`) | pass | **fail**: `Get.currentRoute` only follows the root navigator |
| S3 tab shell keeps each tab's stack and widget state, system back inside a tab | pass | pass | pass | pass (written by hand) |
| S4 signed-out deep link `/list/7?ref=mail` → login → back to it, with parents (back → List → Home) | pass | pass | pass | pass (parents built by hand) |
| S5 404 for `/nope` and for `/list/abc` | pass | pass (with `:id(\d+)`) | pass | pass (see note) |
| S5b 404 page receives the unknown URL | pass | pass | pass | pass only through a workaround (see note) |
| S6 deep link by URL string into tab B, tab bar selects B, back → parent | pass | pass | pass | pass |
| S6b a deep link into tab A keeps tab B's stack | pass | pass | pass | **fail**: `Get.offAllNamed` rebuilds the frame |
| S7 web URL sync: every location reported, pushed screens included | pass | **fail**: `push` is not reflected | pass | **fail**: nested navigators report nothing |
| S8 signing out anywhere re-runs the guard → login | pass (no code) | pass (`refreshListenable`) | pass | pass (an `ever()` worker, written by hand) |
| S9 process death: both tabs' stacks restored | pass (one `restorationScopeId`) | **fail**: only the active branch comes back | **fail** | **fail**: no restoration support |
| S10 browser back to a history entry that had a pushed screen | pass | **fail**: no entry is made for `push` | pass | **fail** |
| **Passed** | **13/13** | **10/13** | **12/13** | **8/13** |

Notes:
- **GetX 404 (S5, S5b).** GetX's `unknownRoute` is never reached while a `/` page is registered. `ParseRouteTree.matchRoute` (`get-4.7.3/lib/get_navigation/src/root/parse_route.dart:37-58`) matches every prefix of the path and keeps the deepest one it finds, so `/nope` matches `/`. The `unknownRoute` page also gets `RouteSettings(name: '/404')`, so it cannot know the unknown URL. The GetX app shows a 404 only because its tab frame gets `/nope`, finds no tab page for it, and shows its own 404 page inside tab A.
- **GetX deep links into a tab frame.** A platform deep link in GetX is `pushNamed`, which stacks a second tab frame on top. `Get.nestedKey(id)` is one global key per id, so the two frames clashed with "Multiple widgets used the same GlobalKey". The GetX app works around it: each frame registers its own keys in `Get.keys`.
- **go_router S9.** The setup follows go_router's own `doc/state-restoration.md`: `restorationScopeId` on `GoRouter`, `MaterialApp.router`, the `StatefulShellRoute` and each branch, plus a `pageBuilder` with a `restorationId` page. A separate check showed that pushed screens in the **active** branch are restored. The **inactive** branch comes back as its root page, whether it was reached with `go` or with `push`.

## 2. Code size

Counted with `dart run tool/count.dart`: lines that are not blank and not `//` comments, after `dart format`, and `class` declarations.

| | App lines | App classes | Test adapter lines |
|---|---|---|---|
| **lucia_router** | **146** (was 150) | 10 | **30** |
| go_router | 196 | 10 | 55 |
| GetX | 241 | 12 | 47 |

The shared scenarios and timing harness are 311 lines.

- The page widgets are almost identical across the three files. The differences are the routing code.
- lucia went from 150 to 146 lines: the guard returns `to.detour(login)`, and the login page no longer reads `from` and navigates.
- go_router's extra 50 lines over lucia:
  - the nested `GoRoute` tree;
  - the restoration setup (a `pageBuilder` plus scope ids);
  - a hand-written `detailPath(int)` helper (typed paths need go_router_builder and build_runner);
  - `ref` passed by hand from `state.uri`.
- GetX's extra 95 lines over lucia:
  - a hand-written tab frame with two nested `Navigator`s;
  - `stackFor`/`routeFor` to rebuild parent pages for deep links;
  - URL parsing for the `int` id and the query;
  - the `PopScope` that sends system back to the nested navigator;
  - the sign-out worker;
  - the key workaround.
- GetX still fails 5 scenarios after all that.

## 3. Navigation cost

Each figure is µs per operation. What is timed:
- **Push + pop**: `push` detail, then pop it with a result. The result must arrive.
- **Deep link**: open a URL string, alternating `/list/2?ref=bench` (tab A, with parents) and `/settings/about` (tab B). That includes parsing, the guard, the parent pages and the tab switch.

### 3a. Debug mode, `flutter test` (the harness bench)

Every measurement does 20 warm-up runs, then takes 5 samples of at least 0.5 s of timed work each, and reports the median sample (`measure()` in the harness). What is timed is the router call plus the one frame that shows the result (`timedFrame`); the page transition is then finished untimed, so each router's default transition length does not count. The suite was run 3 times in a row, one file at a time.

**After the update** (2026-12-19, 03:06–03:10 IST, machine load 13–18; go_router and GetX measured in the same runs):

| Router | Push + pop, 3 runs (µs) | **Median** | Deep link, 3 runs (µs) | **Median** |
|---|---|---|---|---|
| lucia_router | 16 360 / 8 040 / 6 154 | **8 040** | 5 065 / 2 508 / 2 089 | **2 508** |
| go_router | 26 136 / 20 572 / 16 388 | **20 572** | 5 695 / 2 429 / 2 765 | **2 765** |
| GetX | 11 645 / 7 478 / 10 790 | **10 790** | 19 958 / 17 338 / 20 195 | **19 958** |

The first run of each file was slower for all three (the machine was busy), so the ranking was also checked with an **interleaved run** (`test/interleaved_bench_test.dart`, `flutter test --dart-define=INTERLEAVED=true test/interleaved_bench_test.dart`): 6 rounds, the three routers one after another in each round, so they share the same machine load. Sorted, µs:

| Router | Push + pop, 6 rounds | Deep link, 6 rounds |
|---|---|---|
| lucia_router | 4 353 / 4 573 / 5 247 / 5 895 / 7 339 / 17 438 | 1 882 / 2 200 / 2 300 / 2 725 / 2 777 / 4 947 |
| go_router | 12 170 / 12 355 / 13 651 / 14 442 / 14 764 / 23 620 | 2 447 / 2 500 / 2 681 / 2 846 / 3 157 / 4 254 |
| GetX | 5 188 / 5 741 / 5 915 / 6 289 / 6 369 / 8 783 | 15 403 / 16 262 / 16 523 / 16 822 / 18 609 / 24 372 |

lucia_router is ahead at every sorted position in both columns.

**First measurement** (before the update; lucia_router as it was then):

| Router | Push + pop, 3 runs (µs) | **Median** | Deep link, 3 runs (µs) | **Median** |
|---|---|---|---|---|
| lucia_router | 7 844 / 9 176 / 7 308 | **7 844** | 3 708 / 2 952 / 3 395 | **3 395** |
| go_router | 18 655 / 15 895 / 16 639 | **16 639** | 2 317 / 1 661 / 2 295 | **2 295** |
| GetX | 6 863 / 6 546 / 9 475 | **6 863** | 11 950 / 9 900 / 16 441 | **11 950** |

Work per navigation, counted as widget rebuilds in the lucia app: a push went from 418 to 245, then to 182 (GetX 216); a steady deep link from 364 to 150 (go_router 212).

**Rebuild counts, 2026-12-19** (`flutter test test/rebuild_count_test.dart --dart-define=REBUILDS=true`; all three routers in one process, 20 operations each after 5 warm-up, frames at 60 fps). "Rebuilds" are elements rebuilt (`debugOnRebuildDirtyWidget`); "builds" are every widget build (`debugProfileBuildsEnabled`). The first frame is the router's own work; "per animation frame" is the transition after it.

| Operation | Measure | lucia_router | go_router | GetX |
|---|---|---:|---:|---:|
| Push | rebuilds, first frame | **182** | 453 | 216 |
| Push | builds, first frame | **292** | 727 | 356 |
| Push | builds per animation frame | **57.4** | 75.4 | 59.3 |
| Pop | rebuilds, first frame | **93** | 398 | 107 |
| Pop | builds, first frame | **163** | 646 | 189 |
| Pop | builds per animation frame | **54.7** | 72.9 | 57.7 |
| Deep link | rebuilds, first frame | **150** | 212 | 943.5 |
| Deep link | builds per animation frame | **15.1** | 15.1 | 61.4 |

Totals over the whole transition are not compared: lucia_router and go_router use Flutter's Android transition (450 ms, 27 frames), GetX shortens it to 300 ms (18 frames), so its totals are lower by having fewer frames.

What changed in lucia_router:
- A navigator that rebuilds only because Lucia changed its pages no longer makes every route in it rebuild its scope (Flutter's `changedExternalState`). Lucia's pages are built from their own `Page`, so that rebuild changed nothing on screen. Rebuilds from the widgets above still reach the routes.
- The Android transition's backdrop rebuilds when the animation starts or stops, not on every frame.
- `nav.back()` asks for its frame at once, so the pop shows in the next frame (before, it showed one pump later in `flutter test`).

**Rebuild counts, re-measured 2026-12-19 ~16:20 IST on the bench Mac, with a counting fix.** Same command, run on the second Mac (`lucia-bench-remote/run.sh`). The "builds" counter used to count two kinds of timeline events that are not widget builds: the rendering layer's per-pipeline phases (`LAYOUT (root)`, `PAINT (root)`, `UPDATING COMPOSITING BITS (root)`, `SEMANTICS (root)`) and semantics work (`Semantics.updateChildren`, `Semantics.ensureGeometry`, `Semantics.ensureSemanticsNode`). That added about 10 events to every frame for every router, so "15.1 vs 15.1" was mostly the same framework events in both. The counter now skips them (`_isWidgetBuild` in `test/rebuild_count_test.dart`); "rebuilds" (dirty elements) were never affected. No lucia_router code changed for this table.

| Operation | Measure | lucia_router | go_router | GetX |
|---|---|---:|---:|---:|
| Push | rebuilds, first frame | **201** | 453 | 216 |
| Push | builds, first frame | **301** | 717 | 346 |
| Push | builds per animation frame | **4.6** | 65.4 | 49.3 |
| Pop | rebuilds, first frame | **89** | 398 | 107 |
| Pop | builds, first frame | **131** | 636 | 179 |
| Pop | builds per animation frame | **3.1** | 62.9 | 47.7 |
| Deep link, other tab | rebuilds, first frame | **150** | 212 | 943.5 |
| Deep link, other tab | builds, first frame | **237** | 333 | 1,481.5 |
| Deep link, other tab | builds per animation frame | 5.1 | 5.1 | 51.4 |
| Deep link, same tab (new) | rebuilds, first frame | **175** | 391 | 1,035 |
| Deep link, same tab (new) | builds, whole navigation | **376** | 606 | 2,558 |

How to read the per-frame rows:
- **Push and pop.** What lucia_router still builds per frame is Flutter's own `ModalRoute` scope: one `ListenableBuilder` per moving route (2 per frame), which every `ModalRoute` has; plus a few builds when the animation starts and stops. go_router and GetX rebuild their whole transition stack (`SlideTransition`, `FadeTransition`, `DualTransitionBuilder`, `SnapshotWidget`) every frame.
- **Deep link to the other tab: a tie that no router can break.** Per-widget breakdown (a throwaway probe, same app): in each frame both routers build the same 4 widgets, an `AnimatedBuilder` and a `Transform` for each of the app's two `NavigationDestination`s (Material's `NavigationIndicator` animating to the new tab), plus the same handful at the animation's start and end (`_StatusTransitionWidgetBuilder`, `Focus`). That is the app's own `NavigationBar`, the same widget in both apps; neither router builds anything per frame. Making it smaller would mean changing the app or not animating the indicator, which changes behaviour.
- **Deep link inside the tab already shown (new row).** `/list/2` and `/list/3` in turn, as a notification opening another item does. lucia_router plays the page transition (27 frames); go_router 18.2.1 swaps the page without a transition (1 frame), so per-frame numbers are not comparable and only totals are shown: lucia_router does fewer builds in total even though it animates. GetX rebuilds the tab frame (`offAllNamed`).

### 3a2. Profile mode, final run (2026-12-19, after the fixes below)

Same bench as 3b (`integration_test/profile_bench_test.dart`, 3 interleaved rounds, 10 warm-up + 24 timed steps, 0 missing frames); it now also prints the router call and the frame apart. Average µs per operation:

| Round | lucia push+pop | go push+pop | GetX push+pop | lucia deep link | go deep link | GetX deep link |
|---|---:|---:|---:|---:|---:|---:|
| 1 | **927** | 1,461 | 1,019 | **529** | 575 | 1,444 |
| 2 | **880** | 1,459 | 1,035 | **514** | 648 | 1,446 |
| 3 | **935** | 1,485 | 970 | **530** | 660 | 1,484 |

lucia_router wins both columns in every round. Router call alone: push 31–39 µs (go 63–72, GetX 60–73), deep link 35–38 µs (go 59–69, GetX 89–102). Push frame alone, median: lucia 654, GetX 661, go 837.

What changed since 3b:
- **Lucia core: profile builds use release defaults.** They were treated as development: every store change was logged at `trace` and took a stack trace for its method name, about 100 µs per navigation. `LUCIA_ENV=development` turns the details back on.
- **Running transitions are not rebuilt on every frame.** The navigator asks a route for its transitions on every animation tick; lucia_router returns the same widget while its inputs are unchanged (its transitions animate themselves). Builds over a whole push: 819 (GetX 1,424, go 2,762).
- **No platform message off the web.** `SystemNavigator.routeInformationUpdated` is ignored on every platform but the web (its documentation says so); lucia_router now sends it only in a browser. S7 and S10 are therefore checked for lucia_router with `--platform chrome` (13/13 pass) and skipped on the VM with that reason.
- `integration_test/profile_phases_test.dart` (new): per-phase and per-widget build time of a push frame, per router.

### 3b. Profile mode, macOS app (`flutter drive --profile`)

`integration_test/profile_bench_test.dart`, run with `flutter drive --profile -d macos --driver=test_driver/integration_test.dart --target=integration_test/profile_bench_test.dart` (App Nap off: `defaults write com.example.luciaRouterComparison NSAppSleepDisabled -bool YES`). AOT code, a real window and real frames. Each step is the router call plus the engine's own build time (`FrameTiming.buildDuration`) of every frame up to the one that shows the result, matched by frame number, so each pop's frame is timed too. 10 warm-up steps, then 24 timed steps, 3 rounds, routers interleaved; no frame was missing. Average µs per operation (2026-12-19, run ended 03:28 IST):

| Router | Push + pop, 3 rounds (sorted) | **Median** | Deep link, 3 rounds (sorted) | **Median** |
|---|---|---|---|---|
| lucia_router | 1 037 / 1 227 / 1 314 | **1 227** | 492 / 552 / 553 | **552** |
| go_router | 1 459 / 1 715 / 1 741 | **1 715** | 571 / 654 / 684 | **654** |
| GetX | 1 063 / 1 273 / 1 318 | **1 273** | 1 556 / 1 634 / 1 762 | **1 634** |

How to read these:
- **Deep link.** lucia_router is now fastest in both modes: about 10% ahead of go_router in debug mode and 16% in profile mode. GetX is 3–8× slower, and it also does different work: `Get.offAllNamed` throws away and rebuilds the whole tab frame, which is why it fails S6b.
- **Push + pop.** lucia_router is fastest in both modes. Against GetX the profile-mode lead is small (about 4% at the median, and within a few percent at every position), so call it "ahead, narrowly". go_router is about 1.4× slower than lucia in profile mode and 2–2.5× in debug mode.
- **Debug numbers and pops.** In `flutter test`, lucia's pop completes a microtask later (it goes through `maybePop`, see section 5), so its pop frame lands in the untimed settle and the debug push + pop number is mostly the push. The profile-mode bench does not have that gap, and the ranking there is the same.
- **Debug mode.** The 3a numbers are JIT numbers on a shared machine with run-to-run spread up to about 2×. Use them for ranking, not as absolute release-mode costs.
- **Earlier runs.** Runs before the `pages.dart` rewrite, when lucia still used Material routes, gave the first measurement's ranking at higher absolute numbers.

## 4. Features, checked in the sources

Sources:
- go_router: `~/.pub-cache/hosted/pub.dev/go_router-18.2.1/`
- get: `~/.pub-cache/hosted/pub.dev/get-4.7.3/`
- lucia_router: `~/Desktop/Lucia/packages/lucia_router/`

"Tested" means a scenario above measured it.

| Feature | lucia_router | go_router 18.2.1 | GetX 4.7.3 |
|---|---|---|---|
| **Typed routes without codegen** | Yes. `Screen1<int>('/x/:id', …)`, and `detail('7')` does not compile. Built-in readers accept only canonical text (`screens.dart:67`). Typed query parameters: `Query<int>('page', defaultValue: 1)`, `Query.list`, enums, nullable; listed in `query:` they are checked when a URL is matched (`screens.dart:107`). (Before the update: untyped `Map<String,String>`.) | No. Typed routes need `go_router_builder` + `build_runner` (`doc/type-safe-routes.md:2-9`). Without them paths are strings and `pathParameters` are `String`. A regex constraint `:id(\d+)` can reject bad ids. | No. `Get.parameters` is `Map<String,String?>` (`extension_navigation.dart:1251`), and `arguments` is `dynamic`. |
| **Guards / redirects** | Yes. `guard:` on `Nav` and on screens, returning a destination, `null` or `Nav.stay`. It re-runs by itself when a store it reads anywhere along the redirect chain changes (tested in S8). Redirects to a screen, to a URL (`Destination.url`, `screens.dart:262`), or by `to.detour(login)` (`screens.dart:247`), which returns to the original URL by itself once the guards allow it (S4, with no navigation in the login page). (Before the update: no URL redirects.) | Yes. `redirect` returns a `String` URL and re-runs on `refreshListenable` (`router.dart:212`). There is also `onEnter` to block, and `onExit` per route (`route.dart:462`). | Partly. `GetMiddleware.redirect` returns `RouteSettings` (`route_middleware.dart:105`). It runs only when navigating, and not for pushes inside nested navigators. Re-running needs a hand-written worker. |
| **Nested shells with their own state** | Yes. `Tabs` keeps one stack per tab, and `Shell` is a frame without separate stacks. Tab roots may take path parameters (`initialOf:`, `tabs.select(i, team(7))`, `screens.dart:678-741`), and `container:` replaces the default `IndexedStack` (`screens.dart:697`), keeping state and restoration. (Before the update: parameterless roots, `IndexedStack` only.) | Yes. `StatefulShellRoute` + `StatefulShellBranch` (`route.dart:932`), with a custom container through `navigatorContainerBuilder` (`route.dart:901`). | By hand. `Navigator(key: Get.nestedKey(id))` (`documentation/en_US/route_management.md:522-560`), with no parent rebuild, URL or back handling. |
| **Deep links** | Yes. Platform links and `nav.goUrl`, with parent screens built (S4, S6). | Yes. `go(url)` builds the parents of nested routes (S4, S6). | Partly. `Get.toNamed`/`offAllNamed` build only the one page. Parents and tabs are by hand, and a platform link pushes on top. |
| **Web URL sync / browser history** | Yes. The whole tree, pushed screens included, is in each history entry (`router.dart:718`, `tree.dart:360`; S7, S10). | Partly. By default `push` is not reflected (`router.dart:371-389`, and `doc/navigation.md:26-27` says imperative navigation "is known to cause issues with the browser history"). With `optionURLReflectsImperativeAPIs = true`, S7 and S10 pass, although the docs advise against that option. | Root navigator only. There is a Navigator 2 API (`GetDelegate`, `GetRouterOutlet` in `nav2/`) that the route-management docs barely cover; it was not used here. |
| **Return values from pages** | Yes. `nav.push<T>` completes with `nav.back(v)` or `Navigator.pop`. It completes with `null` if `go`/`replace`/a guard removes the page (checked). Also `nav.dialog`/`nav.sheet`. | Yes. `push<T>` (`router.dart:497`) completes with `pop(v)`. | Yes. `Get.toNamed<T>` completes with `Get.back(result:)` (needs `id:` when nested). Also `Get.dialog`/`Get.bottomSheet`. |
| **Route-level state scoping** | Yes. `stores:` on a screen: created when it is shown, readable by the screens above it, disposed after it leaves (`screens.dart:198-201`, `views.dart:100-121`). Not exercised by this app. | No (`metadata` only). | Yes. `GetPage(binding:/bindings:)` (`routes/get_route.dart:21-22`), with disposal through SmartManagement. Not exercised by this app. |
| **Transitions** | `platform` (its own Cupertino / fade-forwards / zoom implementations in `pages.dart`), `fade`, `slide`, `slideUp`, `scale`, `none` and `custom` (`screens.dart:133-163`), per screen or as a default. | Any `Page`: `CustomTransitionPage`, `NoTransitionPage` (`pages/custom_transition_page.dart:11,160`), Material/Cupertino pages. | 20+ `Transition` values (`routes/transitions_type.dart:3`) plus `customTransition`. |
| **404** | Yes. `notFound: (uri) => …`, also for an unparsable typed id (S5, S5b). | Yes. `errorBuilder` / `errorPageBuilder` / `onException` (`router.dart:166-168`), and `state.uri` gives the URL. | Broken in practice. `unknownRoute` (`root/get_material_app.dart:63`) is unreachable when `/` is registered, and gets no URL (see the S5 note). |
| **Leave guard** | Yes. `leave:` on a screen (`screens.dart:464`) or a `LeaveGuard` widget (`views.dart:281`), async allowed; asked for back, the iOS edge swipe, Android predictive back, browser back, `go`, `replace`, `backTo` and a tab reset. Not exercised by this app; tested in lucia_router's suite. (Before the update: `PopScope` only.) | Yes. `onExit` per route (`route.dart:462`). | No router-level one: Flutter's `PopScope` covers back only. |
| **Restoration** | Yes. One `restorationScopeId` on `MaterialApp.router` restored both tabs' stacks (S9). | Partly. Ids are needed on the router, shell, branches and a page builder (`doc/state-restoration.md`). The active branch is restored, the inactive one is not (S9). | No. There is no `restoration` anywhere in `lib/`, and `GetMaterialApp` has no `restorationScopeId`. |

**Feature count over all three lists** (2026-12-19, details and per-row statuses in `lucia/ROUTER_PARITY.md` section 2b). "42/42 vs 42/42" was go_router's own list, a tie by construction. Against go_router's 42, GetX's 17 and the 7 features only lucia_router has:

| Rows | lucia_router | go_router 18.2.1 | GetX 4.7.3 |
|---|---|---|---|
| go_router's list (42) | 42 | 42 | 17 Y, 8 P, 17 N |
| GetX's list (17) | 17 | 8 Y, 4 P, 5 N | 17 |
| lucia_router only (7) | 7 | 0 | 0 |
| **Union (66)** | **66** | **50 Y, 4 P, 12 N** | **34 Y, 8 P, 24 N** |

Without the 7 lucia-only rows (which favour it by definition), the other two lists together (59) give lucia_router 59, go_router 50 Y + 4 P, GetX 34 Y + 8 P. go_router and GetX statuses were read from their sources, not run one by one.

## 5. Where lucia_router loses, or isn't better

After the 2026-12-19 update, every item of the first list below is closed; what is left is in the second list.

Closed by the update (first measurement's findings):
- ~~Deep-link speed: go_router about 1.5× faster.~~ lucia is now ahead in all three measurements of section 3.
- ~~Push + pop speed: GetX about 13% faster.~~ lucia is now ahead in all three measurements of section 3. The cause was as described: every navigator and the tab frame rebuilt on every navigation; now only the navigator whose screens changed rebuilds.
- ~~Guards cannot redirect to a URL.~~ `Destination.url(...)`, and `to.detour(login)` returns to the original deep link by itself.
- ~~No leave guard.~~ `leave:` and `LeaveGuard`.
- ~~Fixed tab container, parameterless tab roots.~~ `Tabs(container:)`, `initialOf:`, `tabs.select(i, dest)`.
- ~~Untyped query parameters.~~ `Query<T>`, without code generation.

Still true:
- **Maturity.** lucia_router 0.8.0 is not published on pub.dev, and its internals changed again for this update. go_router is maintained by the Flutter team.
- **Pop timing in `flutter test`.** `nav.back` goes through `Navigator.maybePop` (so `PopScope` and leave guards can answer), which completes a microtask later; in the `flutter test` bench the pop's frame lands in the untimed settle, so lucia's push + pop number there is mostly the push. The profile-mode bench in section 3 times the frame that actually shows each pop, for all three routers.
- **Screen-view reports one frame later.** lucia sends `Lucia.screen` (log line, analytics, breadcrumb) with the frame after the one that shows the screen, by design; go_router logs nothing by default. A widget test that checks analytics needs `pumpAndSettle()` or two `pump()`s.

## 6. lucia_router bugs found

1. **The built-in `int` reader accepts URLs that are not canonical.** Fixed in the 2026-12-19 update: the `int`, `double` and `num` readers keep a value only when it is written back as the same text, and refuse `NaN` and infinities. All four URLs below are now 404s, and `Query` parameters use the same readers (tests: `packages/lucia_router/test/router_more_test.dart`, group "canonical path parameters").
   - Where: `packages/lucia_router/lib/src/screens.dart:31`, which uses `int.tryParse` without a round-trip check. The `double` and `num` readers (lines 32-36) have the same problem: `double.tryParse` also accepts `1e3`, `NaN` and padded text. The `bool` reader is strict.
   - Repro: with `Screen1<int>(':id', …)` under `/list`, `nav.goUrl(x)` for each of these opens a detail page and keeps the odd URL as the location:

     | URL | Opens | Location kept |
     |---|---|---|
     | `/list/0x10` | Detail 16 | `/list/0x10` |
     | `/list/+5` | Detail 5 | `/list/+5` |
     | `/list/%205` | Detail 5 | `/list/%205` |
     | `/list/007` | Detail 7 | `/list/007` |

   - Effect: one screen gets many URLs. `nav.push(detail(16))` produces `/list/16`, which is not "the same location" as `/list/0x10` to `_fill` (which compares `uri`), so the history has duplicate entries.
   - Fix: accept a value only when `format(parse(s)) == s`, or match `^-?\d+$` first.
2. **Doc mismatch.** The task pointed at a routing section in `doc/guide.md`; it has none. Routing is in `doc/routing.md`.

No crash or wrong navigation was found in lucia_router. All 13 scenarios passed, and so did these extra checks: re-selecting a tab returns it to its first screen; back on tab B's first screen goes to tab A; `Navigator.pop` and the app bar back button deliver results; pushing a screen of a tab that was never opened; `replace`; and a deep link that only changes the query.

## Files

- `lib/{lucia,go,getx}_app.dart`: the three implementations. `lib/main.dart` picks one.
- `test/support/harness.dart`: the shared scenarios and the timing harness.
- `test/{lucia_router,go_router,getx}_test.dart`: the per-router adapters and known failures.
- `tool/count.dart`: the line and class counter.
- `test/interleaved_bench_test.dart`: the same timings for all three routers in one process, in alternating rounds (`--dart-define=INTERLEAVED=true`); writes `results/interleaved.json`.
- `integration_test/profile_bench_test.dart` + `test_driver/integration_test.dart`: the profile-mode bench on macOS (`flutter drive --profile -d macos ...`).
- `results/bench_*.json`: the last benchmark run.
