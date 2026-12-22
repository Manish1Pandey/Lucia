<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="../../doc/assets/lucia-mask-tricolor-dark.png">
    <img src="../../doc/assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

# Lucia observability vs. the usual Flutter choices

Lucia's built-in app-wide log, analytics and crash reporting (`Lucia.logger`,
`Lucia.analytics`, `Lucia.crashes`, `catchErrors()`) compared with logger,
talker (+ talker_bloc_logger, talker_riverpod_logger, talker_flutter),
dart-lang `logging`, BLoC's `BlocObserver`, Riverpod's `ProviderObserver`,
GetX's `Get.log`, and the Sentry / Firebase Crashlytics Flutter APIs.

Date: 2026-12-19. Flutter 3.50.1 (`~/Toolkit/flutter`). Lucia 0.8.0 from
`~/Desktop/Lucia` (read only, not modified). **Rerun 06:20-06:45 against the final
Lucia** (observability patch: `Lucia.redact`, Lucia-kept `Breadcrumbs`, env presets with
development = `trace`, `Lucia.runGuarded`, `LuciaLogOverlay`; then `Logger.quietInTests`
(development uses `debug` under `flutter test`, default true) and store-change lines cut
to 20 items / 200 chars). The Lucia stack was rewritten on the new API
(`lib/stacks/lucia_stack.dart`; the old one is `lucia_stack.dart.pre_obs`). The other
stacks are unchanged. Earlier numbers are kept as "before". `lucia_firebase` was removed from
Lucia during this work (zero third-party dependencies), so the Lucia ->
Crashlytics route here is an adapter the app writes against Lucia's own
`CrashReporter` interface (counted below).

Package versions (pubspec.lock): bloc 9.2.3, flutter_bloc 9.1.4, riverpod /
flutter_riverpod 3.5.0, get 4.7.3, logger 2.8.0, logging 1.3.0, talker /
talker_flutter / talker_bloc_logger / talker_riverpod_logger 5.3.0,
sentry / sentry_flutter 10.9.0, firebase_crashlytics 6.2.0,
firebase_analytics 13.2.0, firebase_core 5.3.0.

Nothing was sent anywhere: Sentry runs with a no-op transport, `beforeSend`
records the event and returns `null`, sessions and client reports are off,
and the DSN host is `*.invalid`. Firebase runs on faked platform classes
(the real `FirebaseCrashlytics` Dart class runs; the native calls are
recorded in memory).

## Rerun summary (before -> after, Lucia)

| Measure | Lucia before | Lucia after | Best other option |
|---|---|---|---|
| Same-output tests (24) + all tests | 36/36 | 36/36 | all 36/36 |
| Setup lines / classes | 79 / 4 | **54 / 3** | bloc+crashlytics **50** / 2, getx 56 / 3 |
| Crashlytics adapter (extra) | 25 | 27 (adds `liveBreadcrumbs`, drops its own redaction) | – |
| Prod overhead per change, crash reporting set | +218 ns | **-3 ns** (noise: -25..+2) | getx +135, riverpod+logging -184 (noise) |
| Dev overhead per change | +4124 ns (+2392 earlier run) | **+543 ns** (524..555) | riverpod+logging +555 (-23..732), getx +1620 |
| Redaction hook | no (sink wrapper, breadcrumbs leaked) | **yes**: `Lucia.redact`, breadcrumbs too | Sentry `beforeSend`/`beforeBreadcrumb` |
| Dev logs state changes by default | no (debug) | **yes** (trace) in apps; debug under `flutter test` | – |
| Zone helper | no | **yes**: `Lucia.runGuarded` | Sentry `appRunner`, talker_flutter |
| In-app log viewer | no | **yes**: `LuciaLogOverlay` | talker_flutter `TalkerScreen` |

The study needs the dev `trace` lines under `flutter test`, so `LuciaStack.setUp` sets
`Logger.quietInTests = false`. That is test glue and is not counted. One test,
`test/lucia_crashlytics_test.dart` "dev default: trace in an app, debug under flutter
test", checks both levels.

## last3: setup lines (2026-12-19, ~07:10)

Lucia change (`~/Desktop/Lucia/patches/last3.patch`, see last3.md), then the Lucia stack
and the Crashlytics adapter rewritten on Lucia's callback forms, as `doc/services.md` now
shows them (old files: `lib/stacks/*.pre_last3`, `test/lucia_crashlytics_test.dart.pre_last3`).
Checked in a scratch copy with the patch applied: `flutter analyze` clean, `flutter test
test/` 36/36 pass (24 same-output tests included), `dart run tool/count_setup.dart`:

| Option | setup lines / classes before | after |
|---|---:|---:|
| lucia | 54 / 3 | **25 / 0** |
| lucia + Crashlytics adapter (extra) | 27 / 1 | **11 / 0** |
| bloc+crashlytics | 50 / 2 | 50 / 2 |
| getx | 56 / 3 | 56 / 3 |
| riverpod+logging | 70 / 3 | 70 / 3 |
| bloc+logger, bloc+sentry, bloc+talker, riverpod+talker | 90, 102, 108, 121 | unchanged |

Where the 29 lines went, honestly split:
- **Not a Lucia code change (main stack, 54 -> 25).** `TestSink`, `TestAnalytics` and
  `TestCrashes` were subclasses; `LogSink.callback`, `Analytics.callback` and
  `CrashReporter.callback` already existed and do the same in 1-5 lines each. The Lucia
  fix here is in the docs: `doc/services.md` showed `class MyAnalytics extends Analytics`
  and `class MyCrashes extends CrashReporter` first and the callbacks as an aside; it now
  leads with the callbacks and keeps subclasses for reusable adapters.
- **Lucia code change (adapter, 27 -> 11).** A vendor that keeps its own breadcrumb log
  (Crashlytics, for native crashes) needed a class to turn `liveBreadcrumbs` on.
  `CrashReporter.callback` now takes `breadcrumb:` (and had `user:`), so an adapter is one
  function; `doc/services.md` shows the shape.
- What Lucia still makes the user write: the env switch (study glue: its own `Env` enum),
  `analyticsEnabled = true` (development sends no events by default, on purpose), and the
  canonical line format, which every stack writes.

Overhead was not re-measured: the sink, analytics and crash calls go through the same
interfaces (a callback class instead of the app's subclass).

## What was built

A state library alone has no log, and a logger alone has no state hook, so
each option is a realistic stack:

| Option | State | Log | Breadcrumbs | Crash sink |
|---|---|---|---|---|
| lucia | Lucia `Store` | `Lucia.env` preset logger + `Lucia.redact` | `Lucia.breadcrumbs = Breadcrumbs(limit: 3, stateChanges: false)` | `Lucia.crashes` + `catchErrors()` + `Lucia.runGuarded` |
| bloc+logger | `Bloc` + `BlocObserver` | logger | `MemoryOutput(bufferSize: 3)` | hand-wired |
| bloc+talker | `Bloc` + `TalkerBlocObserver` | talker | observer ring | `TalkerObserver` |
| riverpod+logging | `Notifier` + `ProviderObserver` | logging | ring in `onRecord` | hand-wired |
| riverpod+talker | `Notifier` + `TalkerRiverpodObserver` | talker | observer ring | `TalkerObserver` |
| getx | `GetxController` + `Rx` | `Get.log` | ring in log writer | hand-wired |
| bloc+sentry | `Bloc` + `BlocObserver` | Sentry breadcrumbs | `maxBreadcrumbs: 3` | `SentryFlutter.init` |
| bloc+crashlytics | `Bloc` + `BlocObserver` | `Crashlytics.log` | Crashlytics log (64 KB, native) | `recordError` |

Every stack meets the same requirements:

1. Log levels by environment: dev = everything (trace), staging = info and
   up, prod = warnings and up.
2. Every state change logged automatically, with store name and action
   name: `TRACE|CartStore|add: [] -> [apple]`.
3. An analytics event on the named action `checkout` (`checkout {items: 2}`),
   also logged at debug.
4. Uncaught errors from `FlutterError.onError`, `PlatformDispatcher.onError`
   and a `runZonedGuarded` zone go to one crash sink, with the last 3 log
   lines (the error line included) as breadcrumbs. Flutter errors non-fatal,
   the others fatal.
5. PII redaction hook (emails -> `<email>`) on log lines, breadcrumbs, crash
   reasons.
6. A test sink.

`test/same_output_test.dart` runs one story (2 adds, one with an email,
info/debug/warn lines, checkout, then the three error paths) on every stack
in every environment and compares with one expected output:
**8 stacks x 3 environments = 24 tests, all pass.** All 36 tests in `test/`
pass (`flutter test test/`).

Where a library stores structured records but prints a fixed text
(talker_bloc_logger, talker_riverpod_logger, Sentry breadcrumbs, Crashlytics
logs), the test sink builds the canonical line from the record's fields.
Where a library has no tags (logger, talker, GetX, Sentry, Crashlytics), the
tag travels in the message or a breadcrumb field.

## Setup code

Non-blank, non-comment lines between `// setup:begin` and `// setup:end`
(`dart run tool/count_setup.dart`), including the test sink, the redaction
hook and the error handlers, which every option needs. App code (stores,
events, the `analyticsFor` rule) is not counted. Shared files are counted
for each stack that uses them (talker_common.dart for both talker stacks;
the Riverpod action-name helper for both Riverpod stacks).

| Option | setup lines | classes/mixins |
|---|---:|---:|
| lucia (before: 79 / 4) | 54 | 3 |
| lucia + Crashlytics adapter (extra; before 25) | 27 | 1 |
| bloc+logger | 90 | 5 |
| bloc+talker | 108 | 3 |
| riverpod+logging | 70 | 3 |
| riverpod+talker | 121 | 4 |
| getx | 56 | 3 |
| bloc+sentry | 102 | 3 |
| bloc+crashlytics | 50 | 2 |

Lucia still does **not** have the least setup code. It now comes second:
bloc+crashlytics has 50 lines, Lucia 54, GetX 56. Crashlytics-only pushes plain
strings through one channel with a 5-line level filter, and has no structured records,
no tags and no ring classes. Lucia's 54 lines are the test sink (`canon` + `TestSink`),
`TestAnalytics`, a 13-line `TestCrashes` that reads `Lucia.breadcrumbs`, and an
`install` that picks the env preset and sets `redact`, `analytics`, `breadcrumbs` and
`crashes`. The 20-line `RedactSink` and the separate crash redaction are gone, because
`Lucia.redact` covers sinks, breadcrumbs, crash reasons and analytics in one place. The
zone handler is `Lucia.runGuarded`. Levels per environment come from `Lucia.env`
(development `trace`, staging `info`, production `warn`), so the `_levels` map is gone
too. Lucia is shorter than getx (56), riverpod+logging (70), bloc+logger (90),
bloc+sentry (102), bloc+talker (108) and riverpod+talker (121).

## Overhead per state change

`flutter test bench/` (`bench/overhead_test.dart`): 20,000 iterations of
add + clear (40,000 state changes), one warm-up run, median of 5 runs.
Baseline = no observability installed. Prod = everything installed, prod
levels, so the state-change line is filtered out (Lucia: still kept by name as a
crash breadcrumb; Sentry: crash breadcrumb channel still active). Dev = every change
formatted, redacted and written to the counting test sink (and, for Lucia, the
breadcrumb ring).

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

How to read it:

- Measured in `flutter_tester` (JIT, asserts on). The Mac is shared, and other agents'
  Flutter runs were going on (load 5.7-8.4). The three runs were sequential, each a
  full pass over all stacks. Compare within a row, and across rows of the same order
  of magnitude. Do not quote the absolute numbers as device numbers. BLoC's async
  event dispatch costs about 39 us per event in this harness and swamps its observer,
  so BLoC rows swing by thousands of ns (even negative). The second table times the
  BLoC observer path alone.
- **Prod (filtered), Lucia: about 0 ns** (-25, +2, -3 over the 3 runs; was +218). The
  breadcrumb for a filtered change is now kept lazily: the store and method go into a
  ring slot, and no `Transition`, text or `DateTime` work is done until a crash
  report reads them. This is now the cheapest prod row with crash reporting set
  (getx +135, and the BLoC observer path alone 132-878).
- **Dev, Lucia: +543 ns** (524-555; was +2392..+4124). That is level with
  riverpod+logging (+555, spread -23..+732) and about 3x cheaper than getx (+1620),
  the BLoC observer paths (1.7-3.8 us), riverpod+talker (+5.5 us) and Sentry (65-93 us).
  The drop comes from `Lucia.redact` running once per line instead of a sink copying
  every `LogRecord`, and from breadcrumbs that no longer format `'$record'` per line.
- Store-change lines are now cut: lists past 20 items read `… +N more`, and text past
  200 chars reads `… (N chars)`. Checked: a 30-item list gives a 94-char line, and a
  500-char string gives `xxx… (500 chars)`. Large states no longer make dev logging cost
  grow with their size.
- Absolute baselines still differ by orders of magnitude between the state libraries
  (GetX ~28 ns, Lucia ~135 ns, Riverpod ~4 us, BLoC ~39 us per change here), and that
  matters more than any logger.

## Feature table (verified in package sources)

Sources: `~/.pub-cache/hosted/pub.dev/<package>-<version>/lib/...` and
`~/Desktop/Lucia/packages/...`. "Hook" = you can do it, the package gives a
place for it but you write it.

| Feature | Lucia | logger | talker (+bloc/riverpod/flutter) | logging | BlocObserver | ProviderObserver | Get.log | Sentry | Crashlytics |
|---|---|---|---|---|---|---|---|---|---|
| Env-dependent levels | **Yes**: `LuciaEnv` + `--dart-define=LUCIA_ENV`, `Logger.forEnv` defaults (dev = trace; `debug` under `flutter test` while `Logger.quietInTests`) | Levels, no env; default `DevelopmentFilter` logs nothing in release (assert-based) | Levels only for console/history (`TalkerLoggerSettings.level`); observers and stream get everything; key filter only | Levels, no env (`Logger.root.level`) | No | No | **No levels** (`isError` flag, `isLogEnable` = kDebugMode) | `environment` tag only; no min level for breadcrumbs | No |
| State-change auto-log w/ store + action name | **Yes** (`trace`, store type + `action` name; release names need `action`) | No | talker_bloc_logger: bloc + event **type** + states; talker_riverpod_logger: provider + states, **no action name** | No | Hook (`onTransition` has bloc + event) | Hook, **no action name** (Riverpod 3 experimental `Mutation(label:)` only for async mutations) | No (Rx workers give no previous value, no name) | No | No |
| Breadcrumbs | **Yes**: `Lucia.breadcrumbs` ring (`Breadcrumbs(limit:, stateChanges:)`, default 100), written lines (redacted) + names of filtered state changes, formatted only when read; report gets them; `liveBreadcrumbs` for vendors that keep their own | `MemoryOutput(bufferSize)` | `talker.history` (`maxHistoryItems` 1000); written after observers run | No | No | No | No | **Yes**: native, `maxBreadcrumbs`, auto crumbs (navigation, http, lifecycle) | **Yes**: `log()` kept natively (64 KB), attached to next report |
| Redaction hook | **Yes**: `Lucia.redact`, once per line, before sinks, breadcrumbs, crash reasons/context, analytics params, exported transitions | Hook (custom `LogPrinter`/`LogOutput`) | **No** (observer gets raw; history and viewer keep raw text) | Hook (in `onRecord` listener) | No | No | No | **Yes**: `beforeBreadcrumb`, `beforeSend` (note: `beforeBreadcrumb` re-runs on `Scope.clone`) | No |
| Analytics routing | **Yes**: `Analytics` interface, `track()`, `Mutation(event:)`, `LuciaRouteObserver`, `analyticsEnabled` per env | No | No | No | No | No | No | No | No (separate firebase_analytics) |
| Crash routing | **Yes**: `catchErrors()` (Flutter + platform), store errors, `fatal` lines; zone: `Lucia.runGuarded` | No | `talker.handle` + `TalkerObserver.onError`; talker_flutter `runTalkerZonedGuarded` (Flutter, platform, isolate, zone; all non-fatal) | No | Hook (`onError`, bloc errors only) | Hook (`providerDidFail`) | No | **Yes**: `SentryFlutter.init` installs Flutter + platform handlers, `appRunner` zone | `recordError` / `recordFlutterError`; you wire the handlers |
| In-app log viewer | **Yes**: `LuciaLogOverlay` / `LuciaLogView` (debug + profile; level filter, search, tag filter, share) + DevTools tab | No | **Yes**: talker_flutter `TalkerScreen` (+ share/download logs) | No | No | No | No | No (web dashboard) | No (console) |
| File / remote sinks | **Yes**: `FileSink` (`package:lucia/file_log.dart`), `BatchSink` (send anywhere) | **File**: `FileOutput`, `AdvancedFileOutput`; remote by custom `LogOutput` | No continuous file sink (viewer export only); remote by observer | No (listener) | No | No | No | Remote (vendor) | Remote (vendor) |
| Zero-cost when filtered | Level check = 1 comparison, lazy `String Function()` messages; with `Lucia.crashes` set a filtered change is kept by name in a ring slot, no text until read (measured ~0 ns) | **No**: `LogEvent` + `clock.now()` and log callbacks before the filter; lazy `Function` messages supported | **No**: `TalkerLog` built (with `toString`) before the filter; talker_bloc_logger formats states eagerly (test: 20 `toString` per 10 filtered changes) | **Yes**: `isLoggable` first, lazy `Function` messages | n/a | n/a | n/a (caller builds the string) | No level filter on breadcrumbs | No level filter |

Behaviour checks backing the table: `test/filtered_cost_test.dart` (8 tests:
Lucia prod formats nothing even with crash reporting; Lucia dev formats 2
values per change; talker_bloc_logger formats filtered states; talker
observers bypass the logger level; logger builds a `LogEvent` when filtered;
logger's default filter is `DevelopmentFilter`; logging builds nothing) and
`test/lucia_crashlytics_test.dart` (4 tests).

## Where Lucia wins

- The only option with environment presets, automatic state-change logs with store
  **and** action names, a redaction hook, analytics routing, crash routing with a zone
  helper, and an in-app log viewer, all in one package with no glue.
- Store errors are reported automatically with store + method context, and
  `ReportableError.isBug == false` keeps expected failures (offline, 4xx) out of crash
  reports. No other option does this.
- **Cheapest prod row with crash reporting set** (about 0 ns per filtered change, while
  state-change names still become crash breadcrumbs), and dev cost level with
  riverpod+logging and about 3x below getx, talker and the BLoC observers.
- One redaction hook covers sinks, breadcrumbs, crash reasons and analytics. Sentry's
  `beforeSend`/`beforeBreadcrumb` is the closest, but covers the crash path only.
  logger and logging only give you a place to write one.
- File and batched remote sinks built in (logger has file only; talker and logging have
  neither).

## Where Lucia loses (honest)

- **Not the least setup code**: bloc+crashlytics has 50 lines vs Lucia's 54
  (it has no structured records, tags or rings; plain strings through one channel).
- **In-app viewer**: talker_flutter's `TalkerScreen` also downloads and shares log
  files. `LuciaLogOverlay` shares through the clipboard or `onShare`, and is off in
  release builds unless `enabled: true`.
- Vendor adapters are the app's job (zero third-party dependencies): a 27-line
  `CrashReporter` for Crashlytics (`lib/stacks/lucia_crashlytics_adapter.dart`), and the
  same for Sentry.
- Under `flutter test` the development default is `debug`, so a test that wants the
  dev `trace` lines must set `Logger.quietInTests = false`. That is by design, and now
  documented in `doc/services.md` (added in this rerun).

## Findings in Lucia (status after the rerun)

1. **Crash breadcrumbs bypassed sink redaction: FIXED.** `Lucia.redact` runs before
   sinks and breadcrumbs. Test "Lucia.redact covers sinks and crash breadcrumbs alike":
   sink `add: [] -> [<email>]`, breadcrumb `... TRACE [CartStore] add: [] -> [<email>]`,
   no `bob@` anywhere.
2. **Not zero-cost when filtered with crash reporting: FIXED.** Prod overhead -3 ns
   (was +218). Filtered changes are kept by name and formatted only when a report reads
   them. Test "prod: filtered state changes still become crumbs" still sees
   `CartStore.add` first.
3. **Dev did not log state changes: FIXED.** Development is `trace` in apps. Under
   `flutter test` it is `debug` while `Logger.quietInTests` (default true). This is
   now documented in `doc/services.md`.
4. **`Lucia.env` cannot restore defaults after a logger was set by hand: by design,
   with a way back.** The env setter still keeps a hand-set logger (this rerun hit it:
   the old test glue set `Lucia.logger` first, and then `Lucia.env = development`
   produced no lines). `Lucia.resetServices()` restores the env defaults, as
   documented.
5. **New: wrong method name on store errors raised after an `await` (fixed by
   `~/Desktop/Lucia/patches/learnability.patch`, not applied).** With changes not
   reported (any level above trace without an observer, and the `flutter test`
   default), a `Mutation`, `load` or task error was logged as `_registerCallback failed`
   (a `package:stack_trace` frame), `_matchFuture failed` or `<unknown> failed`. This
   reaches crash-report context `method` too. The patch keeps the call's stack (about
   1 us) and reads it only on error.

## Findings in other packages (for context)

- flutter_test: `TestPlatformDispatcher.onError` setter is a no-op
  (`flutter/packages/flutter_test/lib/src/window.dart:924-926` reads the
  value instead of assigning it). Sentry's `OnErrorIntegration` sets the
  handler through the binding, so under `flutter test` it silently installs
  nothing; the Sentry stack has 10 lines of test-only glue for it (not
  counted). Lucia's `catchErrors()` uses `PlatformDispatcher.instance` and
  is not affected.
- sentry 10.9.0: `Scope.clone()` re-runs `beforeBreadcrumb` on every kept
  breadcrumb (`sentry/lib/src/scope.dart:562-563`); any `withScope` capture
  calls the hook again, so a hook with side effects (a sink, a counter)
  double-counts. The stack marks crumbs it has seen.
- talker 5.3.0: no level filter for observers/stream (`TalkerLoggerSettings.level`
  only filters console and history, `talker.dart` `_handleForOutputs`); the
  observer runs before history is written; `_handleForOutputs` calls
  `generateTextMessage()` for every record to apply the history filter.
- GetX 4.7.3: GetX's own messages ("Instance "CartStore" has been created")
  go through `Get.log` with no level, so a custom writer must filter them.
- logger 2.8.0: default `DevelopmentFilter` (`filters/development_filter.dart`)
  is assert-based and logs nothing in release builds.

## Files

- `lib/common.dart` contract, `Out` test sink, `redact`, `Ring`.
- `lib/scenario.dart` the story and the expected output per environment.
- `lib/stacks/*.dart` one file per option; setup between markers.
- `lib/fakes/firebase_fakes.dart` platform fakes (nothing reaches Firebase).
- `test/` 36 tests. `bench/overhead_test.dart` overhead.
- `*.pre_obs`: the Lucia stack, adapter, Crashlytics test and this file before the rerun.
- `tool/count_setup.dart` line counts. `results/*.md` raw tables.

## fill: provider, mobx, signals, redux (2026-12-21, work Mac, Flutter 3.50.1)

New stacks, each with its library's own state-change hook where it has one:
`lib/stacks/provider_stack.dart` (ChangeNotifier has no observer: a hand-written `Logged`
mixin), `mobx_stack.dart` (`mainContext.spy`), `signals_stack.dart` (`SignalsObserver`),
`redux_stack.dart` (middleware); shared `logging_common.dart` (the riverpod+logging
`Observe` setup on package:logging, plus `track` for analytics), counted into each.
MobX, signals and Redux set their hook in development only, as their docs advise.
signals' observer only runs in debug builds (`kDebugMode` test in signals_core 7.0.0
`signal.dart`), so it cannot log state changes in an AOT/release build.
`test/same_output_test.dart`: 36/36 pass (12 stacks x 3 envs).

| | setup lines (classes) | AOT prod overhead ns | AOT dev overhead ns | JIT base ns |
|---|---|---|---|---|
| lucia | **25** (0) | -0.3..+0.2 | **+289..+307** | **23.2-25.9** |
| provider+logging | 66 (2) | n/a (needs Flutter); JIT -2/-1/-0 | n/a; JIT +1,368/+1,788/+1,446 | 30.9-46.1 |
| mobx+logging | 67 (1) | -0.3..+0.4 | +1,663..+1,747 | 481-746 |
| redux+logging | 68 (1) | -0.2..+0.1 | +1,438..+1,507 | 56.1-119.2 |
| signals+logging | 89 (3) | -0.3..+0.3 (no release hook) | not possible (debug-only observer); JIT +968..+1,188 | 385-680 (debug DevTools observer on) |
| riverpod+logging | 70 (3) | +47..+71 | +1,654..+1,726 | 3,315-3,703 |
| getx | 56 (3) | n/a; JIT +120..+130 | n/a; JIT +1,461..+1,523 | 27.8-29.2 |

Sources: `tool/count_setup.dart` (`results/setup_lines.md`); `bench_aot/run_fill.sh 5 21`
(5 alternated processes x 21 paired rounds, range of the 5 process medians;
`results/fill_overhead_aot_raw.txt`); `flutter test bench/overhead_test.dart` x 3
(`results/fill_overhead_jit_run{1,2,3}.md`, noisy: load 4-6); base cost
`bench/overhead_base_fill_test.dart`, one stack per process, 5 alternated processes, median
of 9 runs each (`results/fill_base_jit.txt`). The new stack files are `dart format`ted at
80 columns; the older files are not all formatted, which can only make the new rivals'
counts a little higher, never Lucia's.
