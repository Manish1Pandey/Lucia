Rerun 2026-12-19 16:59-17:10 on the second Mac (remote bench lock held, load 1-min 1.5 to 1.9),
after the observability speed-up in Lucia and the harness fairness fix (riverpod+logging,
talker stacks and GetX now format, redact and ring each line before the counting sink, as
Lucia, bloc+logger and Sentry already did). 3 full runs of `flutter test bench/overhead_test.dart`
(JIT, each value already the median of 5 runs). Median of the 3 runs [run1, run2, run3].
Raw: lucia-bench-remote/results/20261219-165559_lucia-observe-comparison_58774.
AOT per-process paired numbers (tighter): `overhead_aot.md`.

| Option | baseline ns | prod overhead ns | dev overhead ns |
|---|---:|---:|---:|
| **lucia** | 28 [27, 30, 28] | **-2** [-1, -4, -2] | **+294** [+290, +294, +303] |
| bloc+logger | 38360 | +442 [+352, +442, +605] | +2111 [+1699, +2111, +2179] |
| bloc+talker | 38301 | +1188 [+1188, +1141, +1261] | +7259 [+7061, +7259, +7661] |
| riverpod+logging | 3696 | +172 [+184, +123, +172] | +1874 [+1874, +1888, +1873] |
| riverpod+talker | 3649 | +462 [+566, +439, +462] | +6540 [+6520, +6540, +6632] |
| getx | 32 | +132 [+131, +132, +135] | +1585 [+1585, +1578, +1615] |
| bloc+sentry | 38273 | +163 [+163, +105, +435] | +88357 [+88357, +89562, +87191] |
| bloc+crashlytics | 37993 | +144 [+211, +144, -444] | +1899 [+1899, +1911, +1599] |

BLoC observer path alone (onTransition called directly), ns, median of 3:

| Option | no observer | prod (filtered) | dev |
|---|---:|---:|---:|
| bloc+logger | 0 | 248 | 1673 |
| bloc+talker | 6 | 990 | 5583 |
| bloc+sentry | 5 | 133 | 61663 |
| bloc+crashlytics | 4 | 132 | 1580 |

Lucia: logging off = 0 (the plain change path; next best GetX +132, BLoC observer path
alone +132); logging on = +294 ns vs best other GetX +1585 (5.4x), riverpod+logging +1874
(6.4x). Earlier numbers below were taken on the work Mac before both changes; riverpod's
old +555 dev overhead did not include redaction or the ring (its sink returned early when
counting).

---- earlier (work Mac) ----

Rerun 2026-12-19 06:32-06:43 against the final Lucia (observability patch + quietInTests),
3 full runs of `flutter test bench/` one after another (each value inside a run is already
the median of 5 runs). Load average 1-min at run starts/ends: 8.44, 7.94, 5.71, 6.40.
Median of the 3 runs [run1, run2, run3]; overhead = mode - baseline of the same run.

| Option | baseline ns | prod overhead ns | dev overhead ns |
|---|---:|---:|---:|
| lucia | 135 [150, 131, 135] | **-3** [-25, +2, -3] | +543 [+524, +555, +543] |
| bloc+logger | 39368 | +842 [+4281, +842, -257] | +2465 [+6106, +2465, +1649] |
| bloc+talker | 38901 | +1661 [-521, +1661, +1694] | +6612 [+8069, +1061, +6612] |
| riverpod+logging | 4256 | -184 [-688, -3, -184] | +555 [-23, +732, +555] |
| riverpod+talker | 3901 | +508 [+587, +452, +508] | +5545 [+5621, +4408, +5545] |
| getx | 28 [28, 28, 30] | +135 [+135, +126, +145] | +1620 [+1620, +1544, +1631] |
| bloc+sentry | 38588 | +238 [+238, +1016, +218] | +92838 [+95433, +87727, +92838] |
| bloc+crashlytics | 39303 | -89 [+466, -8841, -89] | +1673 [+2742, -6405, +1673] |

BLoC observer path alone (onTransition called directly), ns, [run1, run2, run3]:

| Option | no observer | prod (filtered) | dev |
|---|---:|---:|---:|
| bloc+logger | 0 [0, 0, 0] | 255 [255, 239, 256] | 1810 [1863, 1646, 1810] |
| bloc+talker | 6 [9, 5, 6] | 878 [942, 810, 878] | 3824 [3824, 3635, 3930] |
| bloc+sentry | 5 [5, 4, 5] | 132 [132, 121, 133] | 64885 [65258, 57418, 64885] |
| bloc+crashlytics | 4 [3, 5, 4] | 132 [136, 132, 132] | 1668 [1676, 1659, 1668] |

Before (earlier run, old Lucia): lucia baseline 150, prod +218, dev +4124 (+2392 in the
run before that).

Rerun 2026-12-19 15:39-15:47 (work Mac, load 5.7-15, `bench/overhead_lucia_getx_test.dart`: same run() as
above, Lucia and GetX only, 5 separate processes, each value min / median of 7 runs, ns per change):
- before the fix (current code at 15:39): lucia baseline med 126-223 (min 125), getx baseline med 27-46 (min 26).
  Cause: every `action(...)` forked a new zone (`runZoned` with the action name), about 100-125 ns.
- after the fix (action zones kept per name and reused, closures moved out of `_runAction`):
  lucia baseline min 23 / med 23-25, getx baseline min 25-30 / med 27-31;
  prod: lucia med 23-25 vs getx 144-166; dev: lucia med 491-599 vs getx 1448-1535.
A rerun on the bench Mac is still to do (it was at load 100-340 at 16:13-16:23).
