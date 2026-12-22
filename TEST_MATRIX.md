<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="doc/assets/lucia-mask-tricolor-dark.png">
    <img src="doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia test matrix and end-to-end runs (2026-12-19)

All runs were on the remote test Mac: Flutter 3.50.3, Dart 3.14.3, iPhone 17 Simulator,
Android AVD `lucia_bench` (emulator-5554) and macOS. They went through
`~/Desktop/Lucia/tools/remote/run*.sh`. Nothing ran on the work Mac apart from `dart analyze`.

## 1. Package suites: VM, Chrome, Chrome + wasm

These are the results of the final full run at 19:18, after every fix below.
`+n` means tests passed, `~n` skipped, `-n` failed.

| Package       | VM                | Chrome (`--platform chrome`) | wasm (`--platform chrome --wasm`) |
| ------------- | ----------------- | ---------------------------- | --------------------------------- |
| lucia         | +714 -1 (see 1a)  | +691 pass                    | +691 pass                         |
| flutter_lucia | +185 pass         | +182 ~6 pass                 | +182 ~6 pass                      |
| lucia_test    | +59 pass          | +58 pass                     | +58 pass                          |
| lucia_net     | +203 pass         | +90 pass                     | +90 pass                          |
| lucia_router  | +137 ~1 pass      | +137 ~1 pass                 | +137 ~1 pass                      |
| lucia_paths   | +34 pass          | +3 pass                      | +3 pass                           |
| flowboard/app | +28 pass          | cannot run (1b)              | cannot run (1b)                   |

The web runs have fewer tests because `@TestOn('vm')` files are skipped there: process,
file, ffi and VM-service tests. Skips:

- The 6 skips on the web in flutter_lucia are the beginner-message tests. They read VM
  stack traces, which is VM-only by design.
- The 1 skip in lucia_router was there before this work.

**1a. The one VM failure.** `fr33_query_devtools_test.dart (setUpAll)`:
`LateInitializationError: isolateId`. Another agent added this test file at 18:52. Its
`call('getVM')` used the `late isolateId` before getVM had returned it. Fixed:
`String? isolateId` plus `'isolateId': ?isolateId`. The fixed file is queued for a re-run
(see section 5).

**1b. Flowboard on the web.** Flowboard's unit and widget tests start the real Flowboard
server inside the test process (dart:io plus sqlite3 over dart:ffi), so they cannot compile
for a browser. The e2e coverage for the web is the kitchen sink suite (section 3).

### Before the fixes (first runs)

| Package       | VM               | Chrome                                                         | wasm                                       |
| ------------- | ---------------- | -------------------------------------------------------------- | ------------------------------------------ |
| lucia         | +714 pass        | did not compile (dart:ffi via io_storage_test; dart:io in v11 test) | stalled on the same compile error     |
| flutter_lucia | +177 -3          | +170 -10                                                       | after the fixes: +173 ~6                   |
| lucia_test    | +59              | +58 -1                                                         | +58                                        |
| lucia_net     | +194             | did not compile (engine_io_test), then +85 -5 (real bug 2.1)   | +90 (wasm has 64-bit ints, so 2.1 cannot happen there) |
| lucia_router  | +135 ~1          | +135 ~1                                                        | +135 ~1                                    |
| lucia_paths   | +34              | 30 failures (VM-only tests)                                    | after the fixes: +3                        |
| flowboard     | +28              | did not compile (sqlite3 ffi)                                  | same                                       |

## 2. Bugs found and fixed

### 2.1 Library bugs (real, user-facing)

**1. lucia_net on the web: every response body was refused when there was no size limit.**
- Cause: `_unlimited = 1 << 52`. On the JS web compilers `<<` works on 32 bits, so this
  was **0**.
- Effect: any call with `maxResponseBytes: null`, and every `stream()` without a per-call
  limit, failed with `NetTooLarge: response body larger than 0 bytes`.
- Fix: write the value out, `0x10000000000000` (`lib/src/net.dart`). No API change.
- Proof: the 5 tests that failed on Chrome now pass. I found no other large shifts in any
  package's `lib/`.

**2. lucia_router: `Restore` / `RestoreStores` inside routed screens never restored.**
- Cause: Lucia's navigators had no `restorationScopeId`, and its pages had no
  `restorationId`, so screens got no restoration bucket. A probe showed empty drafts after
  `restartAndRestore` in both a tab and a root screen.
- Fix:
  - each navigator gets a scope id: `lucia_nav` for the root, `lucia_tab_<i>` for tabs,
    `lucia_shell` for shells;
  - each page gets a restoration id that is unique in its navigator and stable across a
    restart: location plus a count of the same location below it, so the same screen
    pushed twice keeps two drafts.
- No API change. Files: `views.dart`, `tree.dart`.
- New regression test: `packages/lucia_router/test/restore_in_screens_test.dart` (tab, root
  screen, same location twice). It passes on VM, Chrome and wasm.

### 2.2 Test-suite fixes (the suites now compile and pass on the web)

- **lucia `io_storage_test`**: it imported `src/storage/app_folder_io.dart`, which uses
  dart:ffi, so the whole web bundle failed. It now goes through `test/app_folder_shim.dart`,
  a conditional export with a web stub.
- **lucia `v11_default_storage_test`**: the "in a program" group (Process.run, Platform)
  moved to the new `v11_default_storage_program_test.dart` (`@TestOn('vm')`). The original
  file has no dart:io any more.
- **lucia_net `engine_io_test`**: a `SecurityContext` type mismatch broke the web compile.
  Fixed with an `engine_client_shim.dart` conditional export.
- **flutter_lucia `docs_test`**: added `@TestOn('vm')`. Doc test snippets are now written
  under `tool/_doc_snippets/test/`, so `@visibleForTesting` (`Scope.override`) is allowed
  there (FR-36).
- **flutter_lucia `beginner_messages_test`**: 6 stack-based tests skip on the web (VM-only
  by design).
- **flutter_lucia `watch_widget_test`, LuciaScreen**: on the JS web compilers `'${400.0}'`
  prints `400`. A probe showed LuciaScreen itself is right on the web. The test now uses
  `toStringAsFixed(1)`.
- **lucia_test `start_doc_test`**: the test that reads files from disk is `testOn: 'vm'`.
- **lucia_paths**: the native/desktop test file is `@TestOn('vm')`, since it uses temp
  folders. The new `lucia_paths_web_test.dart` covers the web behaviour, which had no test:
  UnsupportedError from the folder functions, and `storageInAppData()` returning WebStorage
  that keeps values.
- **lucia `fr33_query_devtools_test`**: see 1a.
- **Audit**: every test file in all six packages was checked. The only things that broke
  the web bundle were dart:ffi reached through imports, and io-only types. A plain
  `import 'dart:io'` still compiles for the web. Every remaining dart:io test file is
  `@TestOn('vm')`, or is a helper imported only by such files (`dart_exe.dart`,
  `fixtures/devtools_app.dart`).

### 2.3 Not reproducible

In the first VM run, two flutter_lucia `data_widgets_test` tests failed: "RefetchOnResume"
and "PagedCell in a ListView". They passed in the verify run and in the final run. The
WORKLIST "simple" entry records another agent's in-progress `src/data` work at that time.

### 2.4 Bench and harness problems found (root causes)

- **`lucia-bench-remote/sync.sh`**: it mirrors with `--delete-after`, so every sync (from
  any agent) deleted the remote's generated `Flutter/ephemeral/` (SwiftPM plugin packages)
  and the plugin registrants, sometimes mid-build. This caused:
  - iOS: "Use of undeclared identifier 'IntegrationTestPlugin'";
  - macOS: "Could not resolve package dependencies" / "FlutterFramework.swift not found".

  Those paths are now excluded from transfer and delete.
- **`flutter test` on a device uninstalls the app when it ends**, which deletes its files.
  The part A of every restart test now runs with `--no-uninstall`. Without it, Android
  zero-setup B found 0 saved visits.
- **Inside a `testWidgets` body, frames run in the test zone**, so Lucia (by design) gives
  the test an in-memory storage. On iOS this made the todo restart test see
  `Lucia.storage == null`. The zero-setup and todo restart tests therefore do the first
  saved read in the root zone, as a phone app does. The app code is unchanged and has no
  storage line.
- One of my wasm tickets hung compiling Flowboard and blocked the shared queue for about
  an hour. I stopped it.

### 2.5 Bugs in the e2e apps and tests (mine)

- **Kitchen sink**:
  - a one-argument screen-store factory is a family (now `DetailStore.new`);
  - dart:io refuses the reserved close code 1012 (the server now uses 4000);
  - 10,000 rows are beyond `scrollUntilVisible`'s 50 drags (it now drags, then jumps);
  - `restart_a` checked the count on the wrong tab;
  - the paged list called `loadMore` in build (now `loadMoreNear(i)`);
  - `type()` now matches a key that sits on the EditableText itself.
- **Flowboard e2e**:
  - drag to Done when Done is off screen (hold at the edge to auto-scroll);
  - the accent colour was read before the theme rebuilt.

## 3. End-to-end suites

### 3.1 Flowboard (`~/Desktop/Lucia/examples/flowboard/app/integration_test/`)

- `app_test` (original): sign up, plan, drag, search, focus, insights, profile, sign out.
- `e2e_test`:
  - sign in/up checks and server errors;
  - board create/edit/checklist (swipe)/status, the delete dialog closed by system back,
    drag to Done with the snack above the tab bar, Undo, delete;
  - search;
  - focus timer to the end, with insights counting it;
  - deep links, the guard on sign-out, and a restart that keeps the session, accent and name;
  - offline banner and retry;
  - 60-task board;
  - size and rotation;
  - predictive back (Android).
- `restart_a` / `restart_b`: kill and relaunch. Still signed in, task and accent kept.
- Runner: `tool/device_suite.sh <device> <host>`. It starts the real server on a temp DB.

### 3.2 lucia_kitchen_sink (`~/Desktop/Lucia/e2e/lucia_kitchen_sink/`)

SDK-only, plus Lucia packages by path. It talks to a local dart:io server
(`tool/server.dart`), which the Android emulator reaches at 10.0.2.2.

Scenarios (`test/scenarios.dart`, run by `integration_test/ks_test.dart` and on the web by
`test/web_e2e_test.dart`):
- tabs and undo/redo;
- push/pop with results, screen stores, dialog screens, system back with dialogs and sheets
  open;
- deep links, and a guard that follows a store;
- all 8 router transitions;
- forms: validation, server 409, success, a leave guard with a discard dialog;
- lucia_net: loading, error, retry, the retry policy;
- 10,000-row ListCell with SetCell undo, and a PagedCell list;
- NetSocket: echo, server kick, auto-reconnect, queued sends;
- translations: en/hi/pt/pt_BR, fallback, plurals;
- dark mode: system and saved choice;
- SnackClear and the snack queue;
- LuciaLogOverlay: level and text filter, share, clear;
- PersistedCell/Persist through CipherStorage over FileStorage (IndexedDB on the web):
  reopen from disk, wrong key, `clearPersisted`;
- Restore/RestoreStores with `restartAndRestore`;
- size and real rotation;
- predictive back (Android);
- lucia_paths: real folders, files written there.

Restart and zero-setup tests:
- `restart_a` / `restart_b`: kill and relaunch.
- `zero_setup_a` / `zero_setup_b`: no storage setup at all. They check that:
  - `Lucia.storage` becomes a FileStorage;
  - the saved file is at `appDataDirectory()/lucia_state.json`, with the platform path
    checked;
  - a new process reads it back.

  They also report the first-read time and the first-frame build time.
- `test/web_zero_setup_test.dart`: localStorage is picked, and the values are there when the
  storage is reopened.

### 3.3 lucia_todo_rerun (no storage line)

`integration_test/todo_restart_{a,b}_test.dart` with `tool/device_restart.sh <device>`:
mark an item done, kill, relaunch, and check the done count came back from disk.

### 3.4 Results per target

| Target            | Flowboard                                                             | Kitchen sink                                  | Zero-setup storage                                                                        | Todo restart  |
| ----------------- | --------------------------------------------------------------------- | --------------------------------------------- | ----------------------------------------------------------------------------------------- | ------------- |
| Android emulator  | pending rerun                                                         | first run: 4 real bugs (2.5), rest cascaded; rerun pending | A pass: first read **6.6 ms**, first frame build 0.003 ms, file `/data/user/0/dev.lucia.e2e.lucia_kitchen_sink/files/lucia_state.json`; B failed before the `--no-uninstall` fix, rerun pending | **pass** (done=1 back after restart) |
| iOS Simulator     | app_test pass, restart a/b **pass**, e2e +6 ~1 -2 (2 test bugs, fixed; rerun pending) | build broken by the sync bug (fixed), rerun pending | rerun pending                                                                             | rerun pending |
| macOS             | pending rerun                                                         | build broken by the sync bug, rerun pending   | rerun pending                                                                             | **pass**      |
| Chrome            | n/a (1b)                                                              | 12 pass, 2 skip (Android/paths), 4 fail (the same 4 app bugs, fixed) | **pass**: localStorage, first read 1.7 ms                                                 | not run (no browser driver for a real reload) |

Rerun of everything: `run-android.sh lucia-e2e tool/all_devices.sh` (in the shared queue,
see section 5).

## 4. What could not run, and why

- **No chromedriver or node on the test Mac.** Web e2e runs as `flutter test --platform
  chrome` (widget tests in a real browser, a real HTTP server, real localStorage and
  IndexedDB). A true page reload could not be scripted, so the web restart check reopens
  the storage instead of reloading.
- **Flowboard's unit tests on Chrome and wasm**: they embed the dart:io + sqlite3 server
  (1b).
- **Owner's phones** (the Realme on the work Mac, the iPhone): not touched, as required.
  Nothing was signed.
- **macOS runs** need the remote Mac's screen unlocked ("Failed to foreground app" was seen
  once).

## 5. Pending reruns (shared bench queue)

The shared queue was full of long benches (one ran for more than 55 minutes). A waiting
ticket gives up after 30 minutes and joins the back again, so the device reruns after the
fixes had not started by 20:30. Two jobs keep re-queuing by themselves:

- `run-android.sh lucia-e2e tool/all_devices.sh`. On iOS, Android, macOS and Chrome it runs
  the kitchen sink suite (including zero-setup A/B and restart A/B), the todo restart and
  Flowboard. Log: `/private/tmp/claude-502/s/987936340861/scratchpad/e2e/all1.log`; look for
  the `######## summary` lines.
- `run.sh lucia/packages/lucia flutter test --no-pub test/fr33_query_devtools_test.dart`.
  Log: `/private/tmp/claude-502/s/987936340861/scratchpad/matrix/fr33.log`.
