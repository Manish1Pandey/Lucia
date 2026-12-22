<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# flowboard

A new Flutter project.

## Soak (Android emulator, bench Mac)

    tools/remote/run-android.sh Lucia/examples/flowboard/app ~/lucia-bench/Desktop/Lucia/e2e/flowboard_soak/soak_android.sh 60

`integration_test/soak_test.dart` (loop through every screen), `test_driver/soak_driver.dart` (VM service
watcher), runner `e2e/flowboard_soak/soak_android.sh` (server on a temp DB, `flutter drive --profile`,
`dumpsys meminfo` every 30 s into a 15-column `meminfo.tsv`). Log lines in `drive.log`:

- `SOAK` per minute (RSS, frames, loops, errors); `SOAK_VM` Dart heap per minute; `SOAK_HEAP`/`SOAK_GROW`
  full-GC class growth (`SOAK_BASE_MIN`, `SOAK_EVERY_MIN`, `SOAK_RETAIN=Class,...`).
- `SOAK_MAPS` every `--dart-define=SOAK_MAPS_EVERY=2` minutes: /proc/self/smaps read by the app, Pss per
  mapping name (`[anon:scudo:*]` = native malloc, `[anon:dart-*]`/`[anon]` = Dart heap pages, `/dev/goldfish*`
  = emulator GPU buffers, `libflutter.so`, ...); `SOAK_IMG` image cache.
- `SOAK_PROC` / `SOAK_RASTER` every `SOAK_PROC_EVERY_MIN=2` minutes (driver env): the VM's
  getProcessMemoryUsage tree (Dart VM heap, timeline, zones, malloc) and the engine's raster cache estimate.

The runner ends with first -> last per `SOAK_MAPS`/`SOAK_PROC` label (also in `breakdown.txt`). The harness
clears `TestTextInput.log` every loop (`SOAK_CLEAR_LOG`) and dart:io's HTTP profile every minute, which
otherwise grow the Dart heap.
