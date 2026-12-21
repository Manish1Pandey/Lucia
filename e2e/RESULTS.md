# lucia-e2e results: startup, memory and stability (bench Mac, 2026-12-19)

All numbers measured on the second Mac (M2 Pro, Flutter 3.50.3 / Dart 3.14.3) through `~/Desktop/Lucia/tools/remote`
(`lucia-e2e/scripts/lrun.sh` is `run.sh` with a 4-hour queue wait). No Lucia library code was changed.
Raw data: `startup/results/*.jsonl` (one JSON line per launch), `startup/results/summary.json`; reproduce with
`startup/scripts/startup_bench.py` and `startup/scripts/aggregate.py`.

## Part 1. Cold start and memory, 8 libraries + baseline

Apps: `startup/apps/<lib>`, copies of the `lucia-size` apps (same counter + todo screen, same `ui.dart`; only the
state glue differs). Added to every app the same way: `lib/bench_hook.dart`, called from the shared `ui.dart`.
After the first frame is rasterized the app writes `LB_FIRST_FRAME wall_us=<epoch>` (print, plus a marker file in
its temp dir), waits 6 s (`LB_SETTLED`), makes exactly 10,000 state changes through the library's own callbacks
(9,780 increments, 20 todo adds, 200 toggles; 50 per frame over 200 frames) and settles 6 s again. Launch order is
shuffled every round (seeded), so libraries are interleaved. One untimed warm-up launch per app first.

- Android: emulator `lucia_bench` (android-36 arm64, headless), release APK (arm64), `am force-stop` then
  `am start -W` TotalTime; PSS from `dumpsys meminfo` (TOTAL PSS) when settled and 6 s after the 10,000 changes.
  12 rounds (5 with memory): 108 launches. Bench run alone (load 4.9 at start, 2.4 at end).
- iOS Simulator (iPhone 17, iOS 27, headless): Flutter has no profile/release mode on the simulator, so these are
  **debug (JIT) builds**; time = app's first-frame wall clock minus the host's clock just before `simctl launch`
  (same machine clock). Memory: `footprint` of the app process (1 MB resolution). 10 rounds (4 with memory).
- macOS: release builds (ad-hoc signed, no developer identity), started directly from the host; same clock method.
  `footprint` (1 MB resolution). 10 rounds (4 with memory).
- Chrome: headless Chrome, fresh profile every launch (cold cache), local server with COOP/COEP; the
  `flutter-first-frame` event time (ms after navigation start) and JS heap (`performance.memory.usedJSHeapSize`
  after `gc()`), JS (dart2js) and wasm (dart2wasm) release builds. 6 rounds (2 with memory) per build, plus one warm-up
  launch per app (counted in n for the JS build).

Verdict rule: Lucia's median vs the best other library's median, two-sided Mann-Whitney U; p < 0.05 decides Win or
Loss, else Tie. Differences below the tool's resolution (1 MB for `footprint`) are Ties whatever p says.


### android (108 launches)

cold start (am start -W TotalTime) (ms): Lucia rank 4 of 8 (1 = smallest); best other: bloc; Lucia vs bloc Mann-Whitney p = 0.773 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 12 | 177 | 188 | 207 |  |
| bloc | 12 | 176 | 184 | 220 | -4.5 |
| provider | 12 | 184 | 190 | 218 | +1.5 |
| mobx | 12 | 176 | 190 | 212 | +2.0 |
| **Lucia** | 12 | 168 | 191 | 222 | +3.0 |
| riverpod | 12 | 176 | 191 | 208 | +3.0 |
| signals | 12 | 168 | 191 | 221 | +3.0 |
| redux | 12 | 176 | 194 | 229 | +6.0 |
| getx | 12 | 171 | 197 | 211 | +9.0 |

PSS settled (MB): Lucia rank 7 of 8 (1 = smallest); best other: getx; Lucia vs getx Mann-Whitney p = 0.076 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 5 | 65.6 | 65.7 | 66.5 |  |
| getx | 5 | 65.4 | 65.5 | 65.7 | -0.2 |
| signals | 5 | 65.3 | 65.5 | 65.6 | -0.2 |
| redux | 5 | 65.5 | 65.5 | 65.6 | -0.2 |
| mobx | 5 | 65.5 | 65.6 | 65.8 | -0.1 |
| bloc | 5 | 64.5 | 65.7 | 65.9 | -0.0 |
| provider | 5 | 65.6 | 65.7 | 66.0 | +0.0 |
| **Lucia** | 5 | 65.5 | 65.8 | 65.8 | +0.1 |
| riverpod | 5 | 65.5 | 66.0 | 66.2 | +0.3 |

PSS after 10,000 changes (MB): Lucia rank 6 of 8 (1 = smallest); best other: redux; Lucia vs redux Mann-Whitney p = 0.028 -> Loss

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 5 | 69.4 | 69.6 | 70.0 |  |
| redux | 5 | 67.2 | 67.3 | 67.5 | -2.2 |
| signals | 5 | 67.2 | 67.4 | 67.5 | -2.1 |
| getx | 5 | 67.3 | 67.4 | 67.7 | -2.1 |
| mobx | 5 | 67.4 | 67.5 | 68.0 | -2.0 |
| bloc | 5 | 67.4 | 67.6 | 67.8 | -2.0 |
| **Lucia** | 5 | 67.5 | 67.6 | 67.7 | -1.9 |
| provider | 5 | 67.4 | 67.7 | 67.9 | -1.9 |
| riverpod | 5 | 67.3 | 67.9 | 68.1 | -1.6 |

10,000 changes over 200 frames (ms): Lucia rank 1 of 8 (1 = smallest); best other: mobx; Lucia vs mobx Mann-Whitney p = 0.452 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 5 | 3337 | 3348 | 3359 |  |
| **Lucia** | 5 | 3337 | 3340 | 3346 | -8.0 |
| mobx | 5 | 3337 | 3340 | 3349 | -8.0 |
| provider | 5 | 3338 | 3344 | 3346 | -4.0 |
| signals | 5 | 3338 | 3344 | 3350 | -4.0 |
| redux | 5 | 3338 | 3344 | 3351 | -4.0 |
| bloc | 5 | 3336 | 3345 | 3353 | -3.0 |
| riverpod | 5 | 3342 | 3346 | 3352 | -2.0 |
| getx | 5 | 3344 | 3347 | 3352 | -1.0 |


### ios_sim_debug (90 launches)

time to first frame (debug, simulator) (ms): Lucia rank 7 of 8 (1 = smallest); best other: bloc; Lucia vs bloc Mann-Whitney p = 0.028 -> Loss

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 10 | 1187 | 1206 | 1220 |  |
| bloc | 10 | 1200 | 1214 | 1219 | +7.8 |
| getx | 10 | 1208 | 1214 | 1233 | +8.3 |
| signals | 10 | 1162 | 1216 | 1227 | +9.5 |
| redux | 10 | 1205 | 1216 | 1253 | +9.8 |
| mobx | 10 | 1183 | 1217 | 1236 | +10.6 |
| provider | 10 | 1206 | 1218 | 1240 | +11.7 |
| **Lucia** | 10 | 1205 | 1218 | 1227 | +12.2 |
| riverpod | 10 | 1213 | 1243 | 1261 | +36.5 |

footprint settled (MB): Lucia rank 3 of 8 (1 = smallest); best other: redux; Lucia vs redux Mann-Whitney p = 0.137 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 4 | 143.0 | 143.5 | 146.0 |  |
| redux | 4 | 142.0 | 143.0 | 145.0 | -0.5 |
| signals | 4 | 143.0 | 143.5 | 145.0 | +0.0 |
| **Lucia** | 4 | 144.0 | 144.0 | 147.0 | +0.5 |
| mobx | 4 | 143.0 | 144.0 | 144.0 | +0.5 |
| getx | 4 | 144.0 | 144.5 | 145.0 | +1.0 |
| provider | 4 | 143.0 | 144.5 | 145.0 | +1.0 |
| bloc | 4 | 145.0 | 145.5 | 147.0 | +2.0 |
| riverpod | 4 | 150.0 | 150.5 | 153.0 | +7.0 |

footprint after 10,000 changes (MB): Lucia rank 5 of 8 (1 = smallest); best other: getx; Lucia vs getx Mann-Whitney p = 0.081 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 4 | 166.0 | 167.0 | 169.0 |  |
| getx | 4 | 165.0 | 165.5 | 169.0 | -1.5 |
| bloc | 4 | 164.0 | 166.0 | 169.0 | -1.0 |
| mobx | 4 | 163.0 | 166.5 | 170.0 | -0.5 |
| signals | 4 | 163.0 | 166.5 | 173.0 | -0.5 |
| **Lucia** | 4 | 167.0 | 169.0 | 173.0 | +2.0 |
| provider | 4 | 167.0 | 169.5 | 171.0 | +2.5 |
| redux | 4 | 169.0 | 170.0 | 172.0 | +3.0 |
| riverpod | 4 | 178.0 | 183.0 | 186.0 | +16.0 |

10,000 changes over 200 frames (ms): Lucia rank 3 of 8 (1 = smallest); best other: provider; Lucia vs provider Mann-Whitney p = 0.773 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 4 | 3421 | 3480 | 3506 |  |
| provider | 4 | 3398 | 3426 | 3440 | -54.5 |
| riverpod | 4 | 3413 | 3430 | 3446 | -50.5 |
| **Lucia** | 4 | 3403 | 3432 | 3448 | -48.0 |
| redux | 4 | 3400 | 3433 | 3480 | -47.5 |
| getx | 4 | 3398 | 3434 | 3483 | -47.0 |
| mobx | 4 | 3417 | 3436 | 3449 | -44.0 |
| bloc | 4 | 3435 | 3442 | 3450 | -38.5 |
| signals | 4 | 3410 | 3455 | 3502 | -25.5 |


### macos (90 launches)

time to first frame (release) (ms): Lucia rank 5 of 8 (1 = smallest); best other: provider; Lucia vs provider Mann-Whitney p = 0.940 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 10 | 230 | 240 | 257 |  |
| provider | 10 | 224 | 238 | 261 | -1.5 |
| signals | 10 | 228 | 238 | 263 | -1.3 |
| redux | 10 | 233 | 240 | 254 | +0.5 |
| getx | 10 | 223 | 241 | 255 | +1.7 |
| **Lucia** | 10 | 225 | 241 | 246 | +1.7 |
| riverpod | 10 | 225 | 241 | 252 | +1.8 |
| mobx | 10 | 234 | 243 | 254 | +3.2 |
| bloc | 10 | 228 | 244 | 257 | +4.3 |

footprint settled (MB): Lucia rank 3 of 8 (1 = smallest); best other: mobx; Lucia vs mobx Mann-Whitney p = 0.040 -> Loss

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 4 | 59.0 | 59.5 | 60.0 |  |
| mobx | 4 | 58.0 | 58.0 | 59.0 | -1.5 |
| riverpod | 4 | 58.0 | 58.5 | 61.0 | -1.0 |
| **Lucia** | 4 | 59.0 | 59.0 | 60.0 | -0.5 |
| getx | 4 | 59.0 | 59.0 | 59.0 | -0.5 |
| bloc | 4 | 58.0 | 59.0 | 59.0 | -0.5 |
| provider | 4 | 59.0 | 59.0 | 59.0 | -0.5 |
| signals | 4 | 58.0 | 59.0 | 59.0 | -0.5 |
| redux | 4 | 58.0 | 59.0 | 60.0 | -0.5 |

footprint after 10,000 changes (MB): Lucia rank 7 of 8 (1 = smallest); best other: provider; Lucia vs provider Mann-Whitney p = 0.046 -> Loss

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 4 | 73.0 | 73.5 | 75.0 |  |
| provider | 4 | 73.0 | 73.0 | 73.0 | -0.5 |
| mobx | 4 | 73.0 | 73.0 | 73.0 | -0.5 |
| signals | 4 | 73.0 | 73.0 | 73.0 | -0.5 |
| redux | 4 | 73.0 | 73.0 | 74.0 | -0.5 |
| getx | 4 | 73.0 | 73.5 | 84.0 | +0.0 |
| riverpod | 4 | 73.0 | 73.5 | 76.0 | +0.0 |
| **Lucia** | 4 | 73.0 | 74.0 | 77.0 | +0.5 |
| bloc | 4 | 72.0 | 74.0 | 77.0 | +0.5 |

10,000 changes over 200 frames (ms): Lucia rank 6 of 8 (1 = smallest); best other: getx; Lucia vs getx Mann-Whitney p = 0.384 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 4 | 1669 | 1674 | 1730 |  |
| getx | 4 | 1667 | 1670 | 1723 | -3.5 |
| redux | 4 | 1664 | 1670 | 1732 | -3.5 |
| bloc | 4 | 1670 | 1673 | 1728 | -1.0 |
| mobx | 4 | 1666 | 1673 | 1736 | -1.0 |
| provider | 4 | 1668 | 1674 | 1721 | -0.5 |
| **Lucia** | 4 | 1668 | 1675 | 1731 | +1.0 |
| riverpod | 4 | 1672 | 1675 | 1734 | +1.0 |
| signals | 4 | 1668 | 1676 | 1735 | +2.5 |


### web_js (63 launches)

flutter-first-frame (ms after navigation start) (ms): Lucia rank 1 of 8 (1 = smallest); best other: redux; Lucia vs redux Mann-Whitney p = 0.565 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 7 | 333 | 341 | 347 |  |
| **Lucia** | 7 | 334 | 339 | 346 | -1.9 |
| redux | 7 | 336 | 340 | 360 | -1.2 |
| bloc | 7 | 324 | 340 | 356 | -0.7 |
| signals | 7 | 331 | 342 | 361 | +0.7 |
| provider | 7 | 318 | 343 | 354 | +1.4 |
| mobx | 7 | 322 | 343 | 358 | +1.6 |
| riverpod | 7 | 332 | 345 | 358 | +3.4 |
| getx | 7 | 314 | 346 | 353 | +4.5 |

JS heap settled (after gc()) (MB): Lucia rank 5 of 8 (1 = smallest); best other: signals; Lucia vs signals Mann-Whitney p = 0.050 -> Loss

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 3 | 14.3 | 14.3 | 14.3 |  |
| signals | 3 | 14.3 | 14.3 | 14.3 | +0.1 |
| getx | 3 | 14.3 | 14.3 | 14.3 | +0.1 |
| provider | 3 | 14.3 | 14.3 | 14.4 | +0.1 |
| mobx | 3 | 14.4 | 14.4 | 14.4 | +0.1 |
| **Lucia** | 3 | 14.4 | 14.4 | 14.4 | +0.1 |
| redux | 3 | 14.4 | 14.4 | 14.4 | +0.1 |
| bloc | 3 | 14.4 | 14.4 | 14.4 | +0.1 |
| riverpod | 3 | 14.6 | 14.6 | 14.6 | +0.3 |

JS heap after 10,000 changes (after gc()) (MB): Lucia rank 4 of 8 (1 = smallest); best other: getx; Lucia vs getx Mann-Whitney p = 0.050 -> Loss

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 3 | 20.8 | 20.8 | 20.9 |  |
| getx | 3 | 20.1 | 20.1 | 20.1 | -0.8 |
| signals | 3 | 20.1 | 20.1 | 20.1 | -0.8 |
| provider | 3 | 20.1 | 20.1 | 20.1 | -0.8 |
| **Lucia** | 3 | 20.1 | 20.1 | 20.1 | -0.8 |
| redux | 3 | 20.1 | 20.1 | 20.1 | -0.7 |
| mobx | 3 | 20.1 | 20.1 | 20.1 | -0.7 |
| bloc | 3 | 20.2 | 20.2 | 20.2 | -0.7 |
| riverpod | 3 | 20.4 | 20.4 | 20.5 | -0.5 |


### web_wasm (54 launches)

flutter-first-frame (ms after navigation start) (ms): Lucia rank 6 of 8 (1 = smallest); best other: mobx; Lucia vs mobx Mann-Whitney p = 0.078 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 6 | 273 | 281 | 283 |  |
| mobx | 6 | 262 | 275 | 285 | -5.5 |
| getx | 6 | 270 | 279 | 284 | -2.3 |
| signals | 6 | 274 | 279 | 285 | -2.3 |
| bloc | 6 | 277 | 280 | 283 | -1.2 |
| redux | 6 | 265 | 280 | 301 | -0.7 |
| **Lucia** | 6 | 278 | 281 | 286 | -0.1 |
| riverpod | 6 | 270 | 282 | 287 | +0.6 |
| provider | 6 | 272 | 282 | 284 | +0.6 |

JS heap settled (after gc()) (MB): Lucia rank 7 of 8 (1 = smallest); best other: signals; Lucia vs signals Mann-Whitney p = 0.121 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 2 | 5.6 | 5.6 | 5.6 |  |
| signals | 2 | 5.6 | 5.6 | 5.6 | +0.0 |
| getx | 2 | 5.6 | 5.6 | 5.6 | +0.0 |
| mobx | 2 | 5.6 | 5.6 | 5.6 | +0.0 |
| provider | 2 | 5.6 | 5.6 | 5.6 | +0.0 |
| redux | 2 | 5.6 | 5.6 | 5.6 | +0.0 |
| bloc | 2 | 5.6 | 5.6 | 5.6 | +0.0 |
| **Lucia** | 2 | 5.7 | 5.7 | 5.7 | +0.1 |
| riverpod | 2 | 5.7 | 5.7 | 5.7 | +0.1 |

JS heap after 10,000 changes (after gc()) (MB): Lucia rank 7 of 8 (1 = smallest); best other: signals; Lucia vs signals Mann-Whitney p = 0.121 -> Tie (p >= 0.05)

| Library | n | min | median | max | median - baseline |
|---|---:|---:|---:|---:|---:|
| baseline | 2 | 6.6 | 6.6 | 6.6 |  |
| signals | 2 | 6.6 | 6.6 | 6.6 | +0.0 |
| getx | 2 | 6.6 | 6.6 | 6.6 | +0.0 |
| provider | 2 | 6.6 | 6.6 | 6.6 | +0.0 |
| mobx | 2 | 6.6 | 6.6 | 6.6 | +0.0 |
| bloc | 2 | 6.7 | 6.7 | 6.7 | +0.0 |
| redux | 2 | 6.7 | 6.7 | 6.7 | +0.0 |
| **Lucia** | 2 | 6.7 | 6.7 | 6.7 | +0.0 |
| riverpod | 2 | 6.7 | 6.7 | 6.7 | +0.1 |

Reading the tables:
- Every startup difference between libraries is a few ms on a 190-240 ms (release) start: inside noise on Android
  and macOS (Lucia 4th and 5th of 8, p 0.77 and 0.94). Only Riverpod is clearly slower (iOS debug +36 ms, footprint
  +7 MB).
- iOS debug first frame: Lucia 1218 ms vs BLoC 1214 ms, p = 0.028: a 4 ms loss in a JIT build (kernel size); release
  start is not measurable on the simulator.
- Memory: Lucia is within 0.1-0.5 MB of the best library everywhere. Android PSS after 10,000 changes: Lucia
  67.6 MB vs Redux 67.3 MB (p = 0.028): a 0.3 MB (0.4%) loss. macOS footprint "losses" (p 0.040 / 0.046) are
  0.5-1 MB at a 1 MB resolution: Ties.
- Web: first frame JS 339 ms (Lucia 1st of 8, -1.9 ms vs baseline; vs Redux p 0.57, Tie); wasm 281 ms (6th, -0.1 ms vs
  baseline; vs MobX 275 ms, p 0.078, Tie). JS heap: Lucia adds about 0.1 MB over baseline (14.4 vs 14.3 MB settled,
  like 6 of the other 7); vs the smallest library: JS settled +43 KB (signals), after 10,000 changes +21 KB (GetX) (p 0.05 = the
  smallest p possible with these sample sizes, so recorded as Loss), wasm +41 KB / +41 KB (signals; p 0.12, Tie).
  Riverpod is the largest everywhere.
- "10,000 changes over 200 frames" is paced by vsync (200 frames at 60 Hz = 3.33 s on Android): it shows every library
  keeps up, not which is faster.

### Where Lucia's startup and memory cost goes (allocation profile)

File: `soak/test/alloc_profile_test.dart` (VM service allocation accumulators, every byte allocated per class,
same UI as the startup apps; plain `setState` app vs the Lucia app with `Scope` + 2 `Watch`). Run on the work Mac
(`flutter test --enable-vmservice`, debug JIT), 2026-12-20:

| What | Baseline (setState) | Lucia | Lucia - baseline |
|---|---:|---:|---:|
| Allocated during one mount (after a warm-up mount) | 133.93 MB | 135.95 MB | +2.02 MB, of which JIT code objects (Instructions, Code, ICData, ObjectPool, CodeSourceMap, PcDescriptors, Function) +3.9 MB, data objects net negative; an AOT build has no JIT code |
| Allocated during 10,000 changes (bench pattern, 50 per frame) | 153.23 MB | 152.48 MB | **-0.76 MB** (Lucia allocates less: one Watch rebuilds, not the whole page) |
| Lucia objects still live after 10,000 changes (after GC) | - | **1,456 B** (2 Watch states, Tracker, 2 deps, Scope, 2 stores, the default logger) | - |
| Mount time, debug JIT (median of 300) | 3,116 us | 3,335 us | +219 us (first-run JIT of Lucia's code) |
| 500 changes, debug JIT (median of 30) | 26,869 us | 20,463 us | -24% |

Lucia's change path allocates nothing per change (`TrackedCore._onStale` marks the element dirty directly); the
closures that differ per change come from the app's builders and Material widgets. Lucia's whole compiled code in this
app is about 30 KB (scorecard row 28, Scope variant), smaller than any of the PSS gaps in rows 93-96 (0.1-0.3 MB).

Reading: the startup and memory Ties (rows 88, 89, 91-93, 95-97) and the two narrow Losses (row 90, iOS debug +4 ms,
p 0.028; row 94, Android PSS +0.3 MB vs Redux, p 0.028) (both Ties in the n = 15 re-run below) cannot come from Lucia's objects (1.5 KB live) or its code
(about 30 KB). They are GC timing (when the VM grows or shrinks its heap), page mapping and, for the debug
row, JIT compile time. With 7 rival comparisons per row, a p of about 0.03 at n = 5 is what chance gives now and
then. There is nothing in the library left to cut that would move these rows by a measurable amount, so the library
was not changed for them.

### Re-run of rows 90 and 94 (n = 15, interleaved, Holm-adjusted), 2026-12-20

Only Lucia and the library that beat it in the first run (plus the baseline app and a diagnostic for row 90), 15
interleaved rounds each, bench Mac, one bench job. Verdict: two-sided Mann-Whitney U, Holm-adjusted over the 2 planned
tests (`startup/scripts/rerun_verdict.py`; Bonferroni with m = 7 also reported).

| Row | Lucia min / median / max | Rival min / median / max | raw p | Holm p | Verdict |
|---|---|---|---:|---:|---|
| 90 iOS Simulator first frame, debug | 1187.5 / 1226.9 / 1356.2 ms | BLoC 1201.9 / 1228.7 / 1380.5 ms | 0.663 | 1.000 | Tie |
| 94 Android PSS after 10,000 changes | 67.1 / 67.3 / 67.6 MB | Redux 67.1 / 67.4 / 67.7 MB | 0.901 | 1.000 | Tie |

The first-run Losses (p 0.028 at n = 5 and 10) did not hold up: at n = 15 Lucia's median is the lower one on both rows.

Row 90 split (each app writes the wall clock when `main()` starts; same clock as the host's launch time):

| App | first frame (median) | launch -> main (engine, VM, kernel load) | main -> first frame (app + library) |
|---|---:|---:|---:|
| baseline | 1218.2 ms | 771.5 ms | 445.8 ms |
| BLoC | 1228.7 ms | 771.5 ms | 461.4 ms |
| Lucia | 1226.9 ms | 779.2 ms | 453.8 ms |
| Lucia, direct imports (diagnostic: scope, watch, core only) | 1222.1 ms | 774.3 ms | 451.8 ms |

main -> first frame: Lucia vs BLoC p 0.071 (Lucia 7.6 ms faster), Lucia vs baseline p 0.036 (+8 ms), BLoC vs baseline
p < 0.001 (+15.6 ms). launch -> main: no difference is significant at n = 15 (p 0.42-0.82). So Lucia's own code
adds no main -> first frame gap compared with BLoC; what the debug row sees is load time, which follows debug kernel
size (r = 0.94 over the 9 apps, about 5.2 ms per MB; Lucia +1.20 MB, BLoC +0.34 MB, Riverpod +5.86 MB). Debug
builds are not tree-shaken, and Lucia's single import includes forms, storage, data and the log view that BLoC
doesn't offer. Release rows 88, 89, 91 and 92 are unaffected. No library change (API kept, no barrel trim).

## Part 2. Stability: fuzz, leaks, soak

### 2a. Property-based fuzz of Lucia core (VM)

File: `soak/test/core_fuzz_soak_test.dart` (package `soak/`, outside every Lucia package's default test run).
One seeded `Random` drives everything, so `--dart-define=SEED=<n> --dart-define=OPS=<n>` reproduces a run exactly
(`EPOCH`, `STRICT_F2`, `STRICT_F3` are the other knobs).

Operations, chosen at random over a pool of up to 36 live nodes: `Cell` (set / `value=` / update), an `Undo` store,
`PersistedCell` on a `MemoryStorage`, `ListCell.persisted(undo: true)`, `SetCell`, `MapCell` (12 kinds of
collection call), `Derived` chains (5 formulas, two with dynamic dependencies; deriveds over deriveds and over
collections), `Effect`s, listeners, nested `batch` (with mid-batch Derived reads and undo inside), undo/redo,
reopening a persisted store under the same key (with and without a save still pending), disposal (including sources
that deriveds still read) and writes to disposed stores. Every 20,000 ops the world is torn down: listeners removed,
effects and deriveds disposed, and every live source must then report 0 listeners/observers
(`debugListenerCount`).

Invariants checked after every op:
- a listener fires exactly once when its source's value changed and never when it did not (inside a batch, a source
  that changed and came back may fire once: counted as `batch_fire_without_net_change`, not a failure);
- no listener fires inside a batch body, after `removeListener` or after its source's `dispose`;
- no effect runs after dispose or inside a batch body; every live effect saw the current values;
- a Derived read (watched or not, also in the middle of a batch) equals a from-scratch recomputation;
- every source equals its model; undo/redo, `canUndo`/`canRedo` match a model (history limit 100);
- persisted values equal the `MemoryStorage` contents after a microtask flush, and a new instance with the same key
  restores the last value even before the save ran;
- no exceptions: Lucia reports a throwing observer to the zone and goes on, so the run sits in `runZonedGuarded`
  and such reports fail the op that caused them.

Runs (bench Mac, `flutter test`, JIT with asserts on): first batch, seeds 1-10 x 3,000,000 ops (about 40 s each): seeds 1, 2, 6, 7, 8 passed;
3, 5, 9 failed on F3 (before it was classified); 4 and 10: logs lost to a concurrent sync (re-run in the second batch).
Second batch, seeds 1-20 x 3,000,000 ops with F1/F2/F3 counted (60M ops): 19 of 20 seeds passed. Totals: 9.1M Derived
checks, 572k storage checks, 778k reopens, 1.43M writes to disposed stores, 51k F1 hits, 592 F2 errors (569 worlds replaced),
3,378 F3 double fires. Seed 9 failed at op 2,800,218 (F4 below; log `soak/results/f4_seed9_op2800218.log`).
Typical counters per 3M ops: 479k Derived checks, 30k storage checks, 41k reopens, 75k writes to disposed stores,
2.7k F1 hits, 30-40 F2 hits (each F2 world is torn down and replaced), about 85 F3 double fires.
No failure other than F1/F2/F3 was found: undo/redo, persistence, collections, batch, dispose and teardown
(0 dangling listeners/observers) held in every run.

**Status 2026-12-20 13:5x: F1, F2, F2b, F3 and F4 are fixed** (by the core owner's change; the repro tests in `soak/test/repro_f*` now assert the fixed behaviour and all 6 pass), and the fuzz in strict mode (`STRICT_F2=true STRICT_F3=true`, any F1/F2/F3 hit fails) passes 3,000,000 ops for seed 1 and for seed 9 (the F4 seed, past op 2,800,218), with 0 F1/F2/F3 counts.

**Findings (all reproduced by a small test in `soak/test/`; Lucia code not changed):**

| # | Severity | What | Repro (`soak/test/`) |
|---|---|---|---|
| F2 | High | A valid diamond graph (no cycle) throws `Bad state: Derived<int> reads itself while computing.` while notifying. Reported to the zone as uncaught: in a Flutter app it surfaces as an uncaught error (FlutterError / crash report); confirmed with plain `Watch` widgets. | `repro_f2_derived_reads_computing_derived_test.dart`, `repro_f2c_watch_test.dart` |
| F2b | High | Same cause, worse effect: an `Effect` that hits the error stops following the sources it had not read yet, and keeps showing values that never existed together, also after later changes (stale for good). | `repro_f2b_effect_misses_update_test.dart` (found by `f2_small_graph_search_test.dart`) |
| F3 | Medium | Same cause, no exception: a listener on a Derived sees a glitch value (one input new, one old) and fires twice for one change; effects run with the glitch value too. Fuzz seeds 3, 5, 9 of the first 3M-op runs failed on it. | `repro_f3_glitch_double_fire_test.dart` (found by `f3_small_graph_search_test.dart`) |
| F4 | High | Stale value after an F3 glitch: an `Effect` saw `[2,2]` while the values were `[4,2]`; the watched Derived it reads (cond formula) stayed stale. Happened 15 ops after an F3 double fire on an upstream Derived in the same world, so it is the same root cause; no minimal graph isolated yet. | Fuzz: `flutter test test/core_fuzz_soak_test.dart --dart-define=SEED=9 --dart-define=OPS=2800219` (seed log from before the harness started replacing the world after F3; with the current harness the world is replaced at the F3 glitch, so this seed no longer reaches F4) |
| F1 | Low | `addListener` on a Derived that was read before and is now stale calls the new listener at once (it recomputes and notifies inside `addListener`), although nothing changed after the listener was added. | `repro_f1_listener_fires_on_subscribe_test.dart` |

Root cause of F2, F2b, F3, F4 (one cause): `Derived._store` notifies observers synchronously (`_notify()`), also when the
recompute was a *pull* from inside another Derived's computation (`peek` -> `_ensureFresh` -> `_recompute`). Concretely:
`c` notifies `b`; `b._onSourceChanged` computes and reads the stale `a`; `a` recomputes, `a._store` -> `_notify` runs
`a`'s other observers (`d`, an Effect) right now, in the middle of `b`'s computation. Those observers read `b`, which
is `_computing` (F2: `peek` throws), or read a derived downstream of `b` that still looks fresh because `b` has not
bumped its version yet (F3: glitch). For an Effect, the throw unwinds through `Tracker.track` -> `_end` ->
`_finish`, which drops every dependency after `_touched` (the ones not read yet in that run), so the Effect no longer
follows them (F2b). Files: `packages/lucia/lib/src/core/derived.dart` (`_store`, `_onSourceChanged`, `peek`),
`tracking.dart` (`track`/`_finish`), `readable.dart` (`_notifyNow`, `_callObserver`).
Fix direction (not applied, measure-only task): defer notifications produced while any Derived/Effect is computing
(treat "a computation is running" like `_batchDepth > 0`: queue into `_pendingNotify` and flush when the outermost
computation ends), so observers never run in the middle of another computation; and do not drop not-yet-read
dependencies when an Effect run throws.

Root cause of F1: `_Base.addListener` attaches the listener first and then calls `_onFirstListener()`;
`Derived._onFirstListener` sees `_hasValue && _tracker.isStale` and calls `_recompute()`, whose `_store` notifies
because the cached value changed, so the listener that is being added is called. Fix direction: refresh before
attaching the listener, or refresh without notifying in `_onFirstListener`.

Counted, not failures (expected behaviour): writes to disposed stores are dropped (warned once per type);
`batch_fire_without_net_change` (a cell set and set back inside one batch notifies once at the end);
`effect_extra_runs` (an effect reading two sources changed in one batch runs once per source).

### 2b. Leak check (VM service, forced GC)

File: `soak/test/leak_soak_test.dart` + `soak/test/vm_heap.dart` (VM service client on `dart:io` WebSocket, no
packages). Run: `flutter test --enable-vmservice test/leak_soak_test.dart`. After each block it calls
`getAllocationProfile(gc: true)` (full GC) three times and compares every class of `package:lucia` and
`package:flutter_lucia` (186 classes) with the baseline, plus the Dart heap.

First full run (bench Mac, 2026-12-19 19:3x):

| Block | Lucia instances (186 classes) | Dart heap vs baseline |
|---|---|---|
| 1,000,000 store groups created and disposed (each: Cell, Derived, Effect, 2 listeners, ListCell, SetCell, MapCell, Derived over them, Undo store with owned Cell and store effect, PersistedCell on one key, undoable ListCell, store `listen`, batch, undo) | back to baseline (15 live, same as before; a single PersistedCell +1 seen at 250k/500k was the one still referenced by the pending save, gone at 750k) | +731 KB at 250k, +962-978 KB from 500k to 1,000,000 (flat: no growth per store) |
| 1,000,000 Watch widgets (100,000 mounts of a Scope with a store + 9 stateful widgets owning a Cell and a Derived + 10 Watch widgets, a tap every 10th mount, then unmounted) | flat at 16 live instances at every checkpoint (20k ... 100k mounts) | +5.3 MB step in the first 20k mounts, then +0.34 MB over the next 80k (about 4 bytes per mount) |

Result: **no Lucia leak** (no Lucia class grows). The widget block failed its 4 MB heap bound because the baseline was
taken after only 200 warm-up mounts; the growth is a one-time step plus about 4 B per mount, and the classes that grow
are `dart:core` strings/lists and VM code objects (JIT code, IC data), not Lucia's. The test now warms up 5,000 mounts
before the baseline and prints the largest growing classes (all libraries). Re-run with that change (ticket 213), **both blocks pass**: 1M store groups: 0 Lucia instances grown (193 classes),
heap +2.3 MB at the end (7-13 MB mid-run, GC timing); 1M Watch widgets: Lucia instances flat at 15, heap +1.4 MB after
20k mounts and +1.7 MB at 100k (about 3 B per mount, `dart:core` strings/lists and JIT code).

### 2c. Flowboard 1-hour soak (Android emulator)

Files: `flowboard/app/integration_test/soak_test.dart`, `flowboard/app/test_driver/soak_driver.dart`,
`lucia-e2e/flowboard_soak/soak_android.sh` (remote runner: server on a temp DB, `flutter drive --profile` on
emulator-5554, `dumpsys meminfo` every 30 s, `logcat *:E` and the flutter log to `results/soak_<time>/`).
Each loop: create a task, open it, add and tick a step, back, search it, open it from the result, delete it (data
stays bounded), focus start/pause/reset, insights refresh, profile rename, back to the board. One `SOAK` line per
minute: RSS from `/proc/self/status`, frames, frames over 16.7 / 33.3 ms, worst frame, loops, FlutterErrors.

First attempt: it stopped at sign-up after 30 s. Cause: profile builds apply Android's cleartext policy to `dart:io`, so
`http://10.0.2.2:8099` is refused (debug builds allow it); loopback is always allowed (`sky_engine/lib/ui/hooks.dart`).
Fixed in the runner without touching the app: `adb reverse tcp:8099 tcp:8099` and `FLOWBOARD_API=http://127.0.0.1:8099`.
Note for Flowboard: a profile/release build cannot reach a plain-http server except over loopback.

Two more harness fixes before the full run (test code only, no app change): `IntegrationTestWidgetsFlutterBinding`
does not register the test text input (`registerTestTextInput` is false), so `enterText` typed nothing and sign-up
failed validation (that, not only the cleartext policy, was why the first attempts stopped at sign-up); the test now
calls `testTextInput.register()`. And `tap()` now waits until its target is hit-testable, because the sign-in route
animating out still covered the board's button for a few frames.

Result (bench Mac, emulator-5554, profile build, 2026-12-20 12:40-13:40, `lucia-bench-remote/results/20261220-123915_flowboard_app_94365`):
**passed**: 60 minutes, 182 full loops through every screen, 216,725 frames, **0 crashes, 0 FlutterErrors**, and
logcat `*:E` shows a single line from the app's process (the Android `ashmem` pinning deprecation notice at start-up).

| | start (30 s) | 5 min | 30 min | 60 min |
|---|---:|---:|---:|---:|
| PSS (dumpsys meminfo) | 134.2 MB | 163.6 MB | 180.7 MB | 203.9 MB |
| native heap PSS | 33.6 MB | 41.2 MB | 51.3 MB | 62.6 MB |
| RSS (/proc/self/status) | 255.7 MB | - | 316.4 MB | 338.7 MB |

Frames: the emulator renders in software, so every frame takes more than 16.7 ms (`slow16` = all frames) and that
figure means nothing here. Frames over 33.3 ms: 17 of 216,725; worst frame 37.8 ms; no trend over the hour.

Memory: after the first 5 minutes (caches filling) PSS grows by about 40 MB over 55 minutes, about 0.22 MB per loop,
slower in the second half (+17 MB from 5 to 30 min, +23 MB from 30 to 60 with a flat stretch at 20-30 min). Part of it
is the test harness itself: flutter_test's `TestTextInput.log` keeps every text-input call for the whole run (the loop
types into 6 fields per pass), and the driver keeps its own state. Lucia's own objects are flat in the 1,000,000-store
and 1,000,000-widget leak checks (2b). Whether anything in Flowboard grows was not split out: that needs a heap
snapshot at minute 5 and minute 60 of the same run (VM service on the profile build), a follow-up run.

**Attribution (2026-12-20, soakheap).** The driver (`test_driver/soak_driver.dart` + `integration_test/soak_heap.dart`,
dart:io WebSocket JSON-RPC on flutter drive's `VM_SERVICE_URL`; connecting from inside the app on Android was refused)
logs the Dart heap every minute and a full-GC allocation profile of every class at minute 4 and every 4-8 minutes,
with the top growing classes (`SOAK_GROW`) and optional retaining paths (`SOAK_RETAIN=Class,...`). Runner:
`soak_android.sh <min> [extra drive args]`, plus a full `dumpsys meminfo` every 5 min (`meminfo_full.txt`).

| Run (bench Mac, emulator-5554, 25-30 min) | Dart heap after GC, min 4 -> 20 | PSS 5 -> 25 min | native heap 5 -> 25 min |
|---|---:|---:|---:|
| before (log kept), `20261220-193554_flowboard_app_81873` | 15.4 -> 21.3 MB | 158.2 -> 181.0 MB | 40.3 -> 47.8 MB |
| after, `20261220-200829_flowboard_app_49829` | 14.0 -> 15.3 MB | 160.9 -> 168.8 MB | 40.4 -> 47.8 MB |
| after, 30 min, `20261220-212718_flowboard_app_87602` | 14.06 / 14.13 / 14.40 / 15.03 / 14.68 / 14.61 / 14.66 MB (min 4..28) | 158.1 -> 174.0 (176.3 at 30) MB | 40.0 -> 48.2 (54.7) MB |

Before, top growth min 4 -> 20 (about 48 loops): `_OneByteString` +50,640, `_Double` +49,992, `_List` +15,080,
`_Map` +9,190, `_Uint32List` +8,694, `MethodCall` +7,960, `_GrowableList` +7,606, `Offset` +975,
`_LiveTestPointerRecord` +919, `_RecognizerEventData` +871, `Color` +802, `_Mint` +776, `_HttpProfileEvent` +772,
`AttributedString` +746, `_Closure` +601. Retaining path: `MethodCall <- TestTextInput.log <- binding._testTextInput`;
`MethodCall` and its argument maps/strings/doubles are about 95% of the 5.9 MB. Fixes (test-only): the soak clears
`t.testTextInput.log` every loop (`SOAK_CLEAR_LOG`, default true) and the driver calls `ext.dart.io.clearHttpProfile`
every minute (non-product dart:io keeps every HttpClient request in `HttpProfiler._profile`).

After: no Lucia or Flowboard class grows; Dart external memory flat (11-16 KB, so no Dart-owned native object such as
images, pictures or paragraphs grows). What still grows linearly is framework/flutter_test and tiny (~1 KB/loop):
`_LiveTestPointerRecord` + its `Color`/`Offset` (flutter_test's tap-marker map, whose cleanup runs only in the live
render view's paint, which the integration binding does not use), `TapGestureRecognizer._pointerToEventData` and
`_entries` (`GestureArenaEntry`) on long-lived recognizers, and ~1 `TextEditingValue`/`TextSelection` per loop
(holder not pinned; 32-48 B each). The remaining PSS growth is native heap (malloc) with steps and plateaus that
differ between runs (+7.4 vs +8.2 vs +14.7 MB); it is not held by Dart objects and Lucia/Flowboard make no native
allocations in this setup (lucia_net native sockets off; Lucia's only FFI malloc is that path), so it is engine / GL
driver / VM side. Not split further: the image is a `user` build and the profile APK is not profileable, so malloc
debug and heapprofd backtraces were not available.
