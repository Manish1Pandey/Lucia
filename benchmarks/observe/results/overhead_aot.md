# Cost per state change, AOT, one process per library (2026-12-19)

Bench: `bench_aot/` (run: `bench_aot/run.sh 5 21`). Same stores, install
code and sinks as `lib/stacks/lucia_stack.dart` and
`lib/stacks/riverpod_logging_stack.dart`, without Flutter, compiled with
`dart compile exe`. Each process: 2 warm-up rounds, then 21 rounds; each
round runs baseline, prod and dev back to back (order rotated) with 20,000
x (add + clear) = 40,000 changes. Overhead = mode minus the baseline of the
same round (paired), median over rounds, [25th..75th percentile]. 5
processes per library, alternated. Run on the second Mac (remote bench
lock held), 16:46-16:56, load 1-min ~1 at start.

`lucia_before` = the same bench against Lucia with services.dart from
before today's changes (`bench_aot/lucia_before`).

| Library | baseline ns | prod (logging off) overhead ns | dev (trace) overhead ns |
|---|---:|---:|---:|
| **lucia** | 17.5 | **0.0** (5 processes: -0.1, -0.2, -0.1, +0.1, 0.0; IQR within +/-0.6) | **+340** (343, 341, 342, 339, 340) |
| lucia_before | 17.5 | 0.0 (-0.3, +0.2, -0.2, +0.2, -0.5) | +574 (576, 574, 574, 571, 574) |
| riverpod + logging | 301 | +74 (60, 74, 74, 66, 80; IQR 27..117) | +1705 (1705, 1708, 1704, 1679, 1716) |
| riverpod + logging, sink counts only (harness before today) | 315 | +63 (63, 81, 59, 124, 45) | +657 (687, 657, 635, 670, 647) |

Reading:
- Logging off: Lucia adds nothing measurable (0.0 ns, spread under 1 ns);
  it is the plain change path, proven structurally by
  `lucia/packages/lucia/test/obs_cost_test.dart` (`debugSetTakesFastPath`
  is true with a warn logger, sink, redact, analytics, crash reporter and
  breadcrumbs all set, and no redact/sink/breadcrumb call happens).
  riverpod + logging pays +60 to +80 ns per change in its observer
  (logger lookup, level check, analytics check) even when every line is
  filtered out.
- Logging on: Lucia +340 ns vs riverpod + logging +1705 ns doing the same
  work (format, redact, ring): 5.0x less. Against the old harness's
  riverpod sink, which skipped redaction and the ring while counting,
  Lucia is still 1.9x less (+340 vs +657).
- Lucia before/after on the same machine: dev +574 -> +340 ns (-41%).

What changed in Lucia (services.dart, trace-line path only):
1. Store-state texts are passed through `Lucia.redact` once per distinct
   text (64-slot table keyed by the text, reset when `Lucia.redact` is
   replaced). The redact regex was ~180 of the ~570 ns.
2. `_brief` tests List/Set first and builds the cut-short form only for
   long collections; lists and sets no longer copy items to learn they are
   short.
3. The store type name of the last store is reused (a generic store's
   `Type` hashes slowly: ~150 ns per change for `Cell<int>`-style stores).

Harness fairness fix (same day): `riverpod_logging_stack.dart`,
`talker_common.dart` and `getx_stack.dart` skipped redaction and/or the
breadcrumb ring when the bench sink was counting, though the bench claims
"every change formatted, redacted, sunk" and Lucia/bloc+logger/sentry did
that work. Their sinks now format, redact and ring, then count (same line
count for the setup-lines row).
