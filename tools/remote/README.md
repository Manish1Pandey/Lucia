<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia benches and tests on the second Mac

Remote: `<user>@<bench-mac>` (M2 Pro, 10 cores, 16 GB). SSH options used everywhere:
`-o BatchMode=yes -o HostKeyAlias=<bench-mac>`.

Everything on the remote lives in `~/lucia-bench.noindex` (the `.noindex` suffix plus a
`.metadata_never_index` file keep Spotlight from indexing it); `~/lucia-bench` is a symlink to it, so
all paths below work unchanged:

| Path | What |
|---|---|
| `Desktop/<name>` | mirror of `~/Desktop/<name>` (same relative layout, so `../lucia/...` paths resolve) |
| `extra/netws/lucia` | mirror of the scratch lucia copy that `lucia-net-comparison/net_bench` depends on |
| `env.sh` | PATH and caches (copied from `./env.sh` on every sync) |
| `bin/` | helper scripts (copied from `./remote/`) |
| `pub-cache`, `gradle-home`, `android-home`, `avd` | caches kept inside `~/lucia-bench` |
| `android-sdk` | symlinks into the remote's own `~/Library/Android/sdk`, plus a copied android-36 arm64 system image |
| `bench.lock` | exists only while a `--bench` run is in progress |

Flutter: the remote's own SDK, `/Users/Development/flutter` (3.50.3 stable, Dart 3.14.3). The work Mac
has 3.50.1 / Dart 3.14.0, so compare only numbers measured on the same Mac.
JDK: Android Studio's JBR (`/Applications/Android Studio.app/.../jbr`, Java 25).

## Sync

    ./sync.sh             # mirror the bench folders, flowboard and lucia-e2e (13 s when nothing changed)
    ./sync.sh --pub-get   # plus pub get at the workspace root and in every app folder

The mirror skips `build/`, `.dart_tool/`, `test/_*/`, `tool/_*/`, `results/`, `*.pre_*`, `.gradle/`, `local.properties`,
generated Xcode files, `.idea/` and `lucia-size/webout/`; skipped paths are also never deleted on the remote,
and remote-generated `*.g.dart` files are protected. `--delete-after` acts only inside the remote target
folders. Concurrent syncs are serialised by a local lock (`.sync.lock`). Pubspecs with absolute
`~/...` paths are not rsynced; a rewritten copy is swapped in on the remote (atomic,
only when changed). The originals on the work Mac are never changed.

Known pub get failure (it fails on the work Mac too): `lucia-learnability/lucia_todo` (lucia_test
wants hosted flutter_lucia). `lucia_todo_rerun` works.

## Run

    ./run.sh [--bench] [--no-sync] <folder relative to ~/Desktop> <command...>

- syncs, runs `flutter pub get` (at `lucia/` for anything inside the workspace, else in the folder),
  runs the command in `~/lucia-bench/Desktop/<folder>`, streams the output, returns its exit code
- saves `command.txt`, `output.log`, `exit_code` and every file the command created or changed
  (not build/.dart_tool) in `results/<timestamp>_<folder>/`

Examples:

    ./run.sh lucia/packages/lucia flutter test
    ./run.sh --bench lucia-comparison flutter test test/granular_rebuild_bench_test.dart
    ./run.sh --bench lucia-router-comparison flutter test test/lucia_router_test.dart --plain-name bench

### Queue, locks and load control (remote side: `~/lucia-bench/bin/lb_exec.sh`)

- One FIFO ticket queue for tests and benches (`~/lucia-bench/queue`). Every run takes a ticket
  (atomic counter under a mkdir lock); runs are served in ticket order.
- `--bench`: runs alone. It starts when every earlier ticket has finished and the 1-minute load
  average has stayed <= 10 for 30 consecutive seconds (`LB_MAX_LOAD`, `LB_LOAD_STEADY_SECS`).
  The load at bench start and end (1/5/15-min) is printed (`LB_LOAD start=[..] end=[..]`) and saved
  in `results/<run>/load.txt`, so noisy runs can be spotted. Background load on this Mac comes mostly
  from macOS's own mediaanalysisd. `flutter test` gets `--concurrency=1`. Capped at 45 min wall time:
  the whole process group is killed, exit 124.
- Test run (no flag): up to 2 run together, never beside a running bench; a test never starts while an earlier ticket is still
  waiting (so it never jumps an earlier bench). `flutter test` gets `--concurrency=4` unless the
  command sets `--concurrency`/`-j` (wrapper `~/lucia-bench/bin/flutter`).
- Waiting in the queue gives up after 2 h: exit 75, "command NOT run".
- run.sh exits non-zero whenever the command did not run or finish (70 not started, 75 gave up,
  124 bench timeout, 3 sync failed, 4 folder missing), else the command's own exit code.
- Tickets whose owner PID is gone are dropped; a dropped SSH session kills the run's process group.
- At start, orphaned test Chrome processes are killed: only Chrome main processes whose parent is
  gone (ppid 1), whose `--user-data-dir` is under `flutter_tools.*` or the bench runner's `chr-*`
  temp profile, and that are older than 20 min. The owner's own Chrome is never touched.
- Remote env overrides: `LB_MAX_LOAD`, `LB_LOAD_STEADY_SECS`, `LB_WAIT_SECS`, `LB_BENCH_MAX_SECS`.
- Maintenance: `touch ~/lucia-bench/queue/PAUSE` stops new runs from starting; remove it to resume.
- Simulator/emulator/web runs use the same queue; use `--bench` for iOS/Android builds when
  benchmarks must not share the machine with them.

## Watching on the remote screen

- Every run's output is also appended to `~/lucia-bench/live.log`, which the remote screen shows
  in a Terminal running `tail -F ~/lucia-bench/live.log`. Each run starts with
  `======== <time> [test|bench] <folder> $ <command>` and ends with `======== exit <code>`.
  Queue waits are logged as `[queue] ...`. Rotated at 20 MB (`live.log.1`).
- Android: test runs start the emulator with a visible window; `--bench` runs use `-no-window`.
- iOS: the remote's Xcode 27.3 install has no Simulator.app (Contents/Developer/Applications is
  missing), so iPhone simulators run without a window. Showing them needs the owner to install
  the Simulator app or repair Xcode (needs his Apple ID).
- Chrome: `flutter test --platform chrome` is always headless (Flutter opens a visible window only
  with `--start-paused`). `flutter run -d chrome` (and `flowboard_show.sh`) opens a visible window.
- Benches: before a bench starts, lb_exec shuts down booted iOS simulators and the emulator, and
  boots them again (same window mode) when the bench ends. Exception: a bench that itself runs on
  the emulator (`run-android.sh --bench`, i.e. `run.sh --bench --emulator`) gets a headless
  `lucia_bench`: an already-running headless one is kept, otherwise any windowed one is paused and a
  headless one is booted (then `LB_EMU_SETTLE_SECS`, default 30 s, for post-boot work to settle);
  lb_exec shuts down the one it booted when the bench ends (also on timeout or a dropped session)
  and then restores what it paused. Before 2026-12-22 `run-android.sh --bench` booted the emulator
  before queueing and pause_devices then killed it, so `flutter drive/test -d emulator-5554` found
  no device.

## Simulators, emulator, web

    ./run-ios.sh     <folder> <command...>   # boots the iPhone 17 simulator; DEVICE = its UDID
    ./run-android.sh [--bench] <folder> <command...>   # AVD lucia_bench (visible; headless with --bench); DEVICE = emulator-5554
    ./run-web.sh     <folder> <command...>   # DEVICE = chrome

run-android.sh starts nothing itself: it passes `--emulator` to run.sh and lb_exec starts the
emulator when the run's turn in the queue comes (test run: visible window if none is running, a
leftover headless one is restarted with a window only when no other run is active; `--bench`: see
"Watching on the remote screen"), so a queued run never fights a bench over the device. Since
2026-12-22 the headless check no longer matches its own `grep` (it used to report every emulator
as headless).

    ./run-android.sh --bench Lucia/examples/flowboard/app ~/lucia-bench/bin/flowboard_it.sh DEVICE http://10.0.2.2:8099

In the command, write `DEVICE` (a whole argument) where the device id goes, e.g.

    ./run-ios.sh flowboard/app flutter test integration_test/app_test.dart -d DEVICE
    ./run-web.sh lucia/packages/lucia flutter test --platform chrome test/web_storage_test.dart

Flowboard integration test (starts its server on a temp DB, runs, stops it):

    ./run-ios.sh flowboard/app ~/lucia-bench/bin/flowboard_it.sh DEVICE
    ./run-android.sh flowboard/app ~/lucia-bench/bin/flowboard_it.sh DEVICE http://10.0.2.2:8099

Flowboard app kept open for watching (server + `flutter run`, default 600 s):

    ./run-android.sh flowboard/app ~/lucia-bench/bin/flowboard_show.sh DEVICE http://10.0.2.2:8099 300
    ./run-web.sh flowboard/app ~/lucia-bench/bin/flowboard_show.sh DEVICE http://127.0.0.1:8099 300

One-time AVD creation: `./setup-android.sh`. Shut the emulator down: `./stop-android.sh`.

## What runs where

Remote (this setup): all `flutter test` benches and tests (VM, `--platform chrome`, `--wasm`),
the iOS Simulator, the Android emulator, web builds and Chrome runs, `lucia-size` builds.

Work Mac only: anything on the real phones (they are plugged into the work Mac).

macOS desktop profile benches (`flutter run/drive -d macos --profile`) need a visible window on the
Mac that runs them. On the remote that means the owner's screen there must be on and unlocked; over
SSH alone they will not render frames.

See the bottom of this file for the measured status of each target.

## Status (2026-12-19, measured on the remote)

| Target | Status |
|---|---|
| Toolchain | Remote Flutter 3.50.3 / Dart 3.14.3 (`/Users/Development/flutter`); `flutter test` in packages/lucia: 674 tests pass |
| VM benches | work (e.g. lucia-comparison granular bench); the first runs were taken while other agents flooded the Mac, so they spread 15-85%. Use only `--bench` numbers from the queue era (load.txt) |
| Android emulator | AVD `lucia_bench` (android-36 arm64, Pixel 7) boots in ~26 s, visible window for tests; flowboard debug APK built (Gradle 169 s), installed and launched (Impeller/GLES) |
| Chrome | `flutter run -d chrome` of flowboard shows a visible window (flowboard_show.sh); `flutter test --platform chrome` is headless by design |
| packages/lucia on Chrome | the full suite does not compile for web: a test pulls in `lib/src/storage/app_folder_io.dart` (`dart:ffi`). Browser-only files such as `test/web_storage_test.dart` must be run by name |
| iOS Simulator | iPhone 17 (iOS 27.0) boots and runs builds without a window: Xcode 27.3 here has no Simulator.app. No CocoaPods installed (Flutter 3.50 uses Swift Package Manager) |
| lucia-learnability/lucia_todo | pub get fails (lucia_test path vs hosted flutter_lucia), same as on the work Mac |
| macOS desktop profile benches | need the remote screen unlocked (window must render) |

## Local tests (work Mac)
`./local_test.sh <folder> <cmd…>` runs plain tests here (max 3 at once). Benches, size builds and device runs stay on the bench Mac via run.sh.

## Local benches (work Mac)
`./local_bench.sh <folder> <cmd…>` runs one bench at a time here, holding all local test slots and waiting for a quiet CPU. Label numbers with the machine; confirm flipped rows on the bench Mac.
