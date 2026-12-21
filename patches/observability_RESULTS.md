# Lucia observability vs. the usual Flutter choices

Lucia's built-in app-wide log, analytics and crash reporting (`Lucia.logger`,
`Lucia.analytics`, `Lucia.crashes`, `catchErrors()`) compared with logger,
talker (+ talker_bloc_logger, talker_riverpod_logger, talker_flutter),
dart-lang `logging`, BLoC's `BlocObserver`, Riverpod's `ProviderObserver`,
GetX's `Get.log`, and the Sentry / Firebase Crashlytics Flutter APIs.

Date: 2026-12-19. Flutter 3.50.1 (`~/Toolkit/flutter`). Lucia 0.8.0 from
`~/Desktop/Lucia` **plus the observability patch**
(`~/Desktop/Lucia/patches/observability.patch`, applied in a private copy of
`~/Desktop/Lucia` as of 03:05;
the first edition of this file measured Lucia without it, its numbers are
quoted below as "before"). `lucia_firebase` was removed from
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

## What was built

A state library alone has no log, and a logger alone has no state hook, so
each option is a realistic stack:

| Option | State | Log | Breadcrumbs | Crash sink |
|---|---|---|---|---|
| lucia | Lucia `Store` | `Lucia.logger` (env defaults) | `Lucia.breadcrumbs` (`limit: 3`) | `Lucia.crashes` + `catchErrors()` + `Lucia.runGuarded` |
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
**8 stacks x 3 environments = 24 tests, all pass.** All 37 tests in `test/`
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
| **lucia** | **24** (before: 79) | **0** (before: 4) |
| lucia + Crashlytics adapter (extra) | 22 (before: 25) | 1 |
| bloc+logger | 90 | 5 |
| bloc+talker | 108 | 3 |
| riverpod+logging | 70 | 3 |
| riverpod+talker | 121 | 4 |
| getx | 56 | 3 |
| bloc+sentry | 102 | 3 |
| bloc+crashlytics | 50 | 2 |

Lucia now has **the least setup code of all options** (24 lines, no
classes), less than half of the next one (Crashlytics-only, 50; GetX, 56),
for the same six requirements and the same output (`same_output_test`).
What removed 55 lines: `Lucia.redact = redact` replaces the 20-line
`RedactSink` and the second redaction in the crash path; `Lucia.env`
gives the required levels (development is now `trace`); `Lucia.breadcrumbs`
replaces the `MemorySink` ring; `LogSink.callback`, `Analytics.callback` and
`CrashReporter.callback` replace three classes; `Lucia.runGuarded` is the
zone helper. State-change logging with store and action name, analytics
routing, store-error and Flutter / platform error routing still need no code.

## Overhead per state change

`flutter test bench/` (`bench/overhead_test.dart`): 20,000 iterations of
add + clear (40,000 state changes), one warm-up run, median of 5 runs.
Baseline = no observability installed. Prod = everything installed, prod
levels, so the state-change line is filtered out (Lucia, Sentry: crash
breadcrumb channel still active). Dev = every change formatted, redacted and
written to the counting test sink and the ring.

Three full runs (each: warm-up + median of 5) on 2026-12-19 03:07-03:19,
on the patch as delivered (rebased onto `~/Desktop/Lucia` of 03:05). The
table shows the median of the three runs per column (overhead = median of
the three per-run overheads; per-run values in brackets). Machine load
average during the runs: 10-19 (other agents were running Flutter builds
and tests at the same time).

| Option | baseline ns | prod (filtered) ns | prod overhead | dev ns | dev overhead |
|---|---:|---:|---:|---:|---:|
| **lucia** | 159 | 164 | **+10** (+10 / -64 / +12) | 792 | **+633** (+633 / +520 / +708) |
| bloc+logger | 44187 | 44632 | +374 (+374 / -542 / +446) | 47509 | -1759 (-2203 / +4265 / -1759) |
| bloc+talker | 44125 | 49546 | +1815 (+1815 / +5421 / +1676) | 55146 | +6749 (+6749 / +18129 / +6555) |
| riverpod+logging | 4055 | 4678 | +125 (-84 / +125 / +685) | 5518 | +878 (+739 / +1491 / +878) |
| riverpod+talker | 4382 | 4808 | +366 (+426 / -372 / +366) | 9715 | +5537 (+6581 / +3486 / +5537) |
| getx | 30 | 165 | +135 (+143 / +97 / +135) | 1686 | +1656 (+1741 / +1595 / +1656) |
| bloc+sentry | 39759 | 40119 | -24 (-24 / +360 / -308) | 148558 | +108798 (+126268 / +108798 / +99302) |
| bloc+crashlytics | 49875 | 43696 | -6368 (+3023 / -16914 / -6368) | 45825 | -6304 (-6304 / -14786 / +461) |
| lucia, state-change crumbs on (extra) | 139 | 204 | +56 (+56 / +55 / +67) | 724 | +553 (+535 / +553 / +588) |

An earlier set of three runs on the same patch before rebasing (02:44-02:59,
load 11-31) gave lucia -1 / +741, getx +142 / +1745, riverpod+logging
-57 / +792, lucia with state crumbs +87 / +814 (prod / dev medians).

Before the patch (first edition, same bench): lucia prod +218 (+219 in an
earlier run), dev +4124 (+2392 in an earlier run).

"lucia, state-change crumbs on" is Lucia with its default `Breadcrumbs`:
store changes filtered out of the log are still kept, by name, as crash
breadcrumbs (the comparison's requirement 4 wants log lines only, so the
`lucia` row uses `stateChanges: false`). It is timed so the price of
production state-change breadcrumbs is visible: +56 ns per change, still
below GetX's filtered +135, which keeps no breadcrumbs at all.

BLoC observer path alone (onTransition called directly), medians of 3 runs:

| Option | no observer ns | prod (filtered) ns | dev ns |
|---|---:|---:|---:|
| bloc+logger | 0 | 269 | 1776 |
| bloc+talker | 6 | 909 | 3976 |
| bloc+sentry | 5 | 131 | 74483 |
| bloc+crashlytics | 4 | 139 | 1760 |

How to read it:

- Measured in `flutter_tester` (JIT, asserts on), on a machine where other
  agents were running Flutter tests at the same time. Compare within a row
  and across rows of the same order of magnitude; do not quote the absolute
  numbers as device numbers. BLoC rows that show a negative overhead are
  noise: BLoC's async event dispatch costs ~35 us per event in this harness
  and swamps the observer, so the second table times the BLoC observer path
  alone.
- Crashlytics' `log()` hits a fake platform here. On a device every line is
  a platform-channel call, so the real dev cost is higher than shown.
- **Prod (filtered).** Lucia's filtered state change now costs about
nothing (+10 ns median; runs +10, -64, +12) with crash reporting set: no
  `Transition`, no `DateTime.now()`, no text, no states. With state-change
  breadcrumbs on, a change records `(store, action name, time)` in a ring
  (+56 ns) and is formatted only if a crash report reads it.
- Ranking at prod level (filtered, overhead over each library's own
  baseline, medians): **lucia (+10)** < lucia with state crumbs (+56) <
  riverpod+logging (+125; -84 in one run) < getx (+135) < BLoC+Sentry /
  BLoC+Crashlytics observer (131-139 alone) < BLoC+logger observer (269) <
  riverpod+talker (+366) < BLoC+talker observer (909).
- Ranking at dev level: **lucia (+633)** < riverpod+logging (+878) <
  getx (+1656) < BLoC+Crashlytics observer (1.8 us, fake platform) ~
  BLoC+logger observer (1.8 us) < BLoC+talker observer (4.0 us) <
  riverpod+talker (+5.5 us) < BLoC+Sentry observer (74 us). Lucia was
  the cheapest at dev level in each of the three runs.
- **Dev, equal work?** Lucia and GetX redact every line inside the timed
  path (Lucia in `Logger.log`, before the sinks). The riverpod+logging,
  talker and bloc+logger stacks skip both redaction and the ring when the
  test sink only counts (`if (out.counting) { out.count++; return; }` before
  `redact(...)`), so their dev rows leave out work Lucia does. Lucia is
  still the cheapest. Where Lucia's dev saving comes from: each state is
  turned into text and redacted once (its text is reused as the previous
  state of the store's next change), and the line is built directly, with
  no `Transition`, closure or copy. Before: a `Transition`, a `RedactSink`
  copy and an ISO-time `'$record'` per line for the crash breadcrumb.
- Absolute baselines differ by orders of magnitude between the state
  libraries themselves (GetX ~50 ns, Lucia ~180 ns, Riverpod ~5 us, BLoC
  ~50 us per change in this harness), which matters more than any logger.

## Feature table (verified in package sources)

Sources: `~/.pub-cache/hosted/pub.dev/<package>-<version>/lib/...` and
`~/Desktop/Lucia/packages/...`. "Hook" = you can do it, the package gives a
place for it but you write it.

| Feature | Lucia | logger | talker (+bloc/riverpod/flutter) | logging | BlocObserver | ProviderObserver | Get.log | Sentry | Crashlytics |
|---|---|---|---|---|---|---|---|---|---|
| Env-dependent levels | **Yes**: `LuciaEnv` + `--dart-define=LUCIA_ENV`; defaults dev = `trace` (every store change), staging = `info`, prod = `warn`; `resetServices()` | Levels, no env; default `DevelopmentFilter` logs nothing in release (assert-based) | Levels only for console/history (`TalkerLoggerSettings.level`); observers and stream get everything; key filter only | Levels, no env (`Logger.root.level`) | No | No | **No levels** (`isError` flag, `isLogEnable` = kDebugMode) | `environment` tag only; no min level for breadcrumbs | No |
| State-change auto-log w/ store + action name | **Yes** (`trace`, store type + `action` name; release names need `action`) | No | talker_bloc_logger: bloc + event **type** + states; talker_riverpod_logger: provider + states, **no action name** | No | Hook (`onTransition` has bloc + event) | Hook, **no action name** (Riverpod 3 experimental `Mutation(label:)` only for async mutations) | No (Rx workers give no previous value, no name) | No | No |
| Breadcrumbs | **Yes**: `Lucia.breadcrumbs` ring (`limit`, default 100): written lines + state-change names even when filtered, formatted only when read; `CrashReport.breadcrumbs`; opt-in `liveBreadcrumbs` push for native-crash vendors | `MemoryOutput(bufferSize)` | `talker.history` (`maxHistoryItems` 1000); written after observers run | No | No | No | No | **Yes**: native, `maxBreadcrumbs`, auto crumbs (navigation, http, lifecycle) | **Yes**: `log()` kept natively (64 KB), attached to next report |
| Redaction hook | **Yes**: `Lucia.redact`, once per record before sinks, breadcrumbs, crash reason/context, analytics params, exported transitions | Hook (custom `LogPrinter`/`LogOutput`) | **No** (observer gets raw; history and viewer keep raw text) | Hook (in `onRecord` listener) | No | No | No | **Yes**: `beforeBreadcrumb`, `beforeSend` (note: `beforeBreadcrumb` re-runs on `Scope.clone`) | No |
| Analytics routing | **Yes**: `Analytics` interface, `track()`, `Mutation(event:)`, `LuciaRouteObserver`, `analyticsEnabled` per env | No | No | No | No | No | No | No | No (separate firebase_analytics) |
| Crash routing | **Yes**: `catchErrors()` (Flutter + platform), store errors, `fatal` lines; zone via `Lucia.runGuarded` | No | `talker.handle` + `TalkerObserver.onError`; talker_flutter `runTalkerZonedGuarded` (Flutter, platform, isolate, zone; all non-fatal) | No | Hook (`onError`, bloc errors only) | Hook (`providerDidFail`) | No | **Yes**: `SentryFlutter.init` installs Flutter + platform handlers, `appRunner` zone | `recordError` / `recordFlutterError`; you wire the handlers |
| In-app log viewer | **Yes**: `LuciaLogOverlay` / `LuciaLogView` (widgets only; level, text, store filters; pause; share/copy; debug + profile by default, nothing created in release) + DevTools tab | No | **Yes**: talker_flutter `TalkerScreen` (+ share/download logs) | No | No | No | No | No (web dashboard) | No (console) |
| File / remote sinks | **Yes**: `FileSink` (`package:lucia/file_log.dart`), `BatchSink` (send anywhere) | **File**: `FileOutput`, `AdvancedFileOutput`; remote by custom `LogOutput` | No continuous file sink (viewer export only); remote by observer | No (listener) | No | No | No | Remote (vendor) | Remote (vendor) |
| Zero-cost when filtered | **Yes**: level check = 1 comparison, lazy `String Function()` messages; a filtered store change builds nothing (crash crumb = store + name, formatted only on a crash) | **No**: `LogEvent` + `clock.now()` and log callbacks before the filter; lazy `Function` messages supported | **No**: `TalkerLog` built (with `toString`) before the filter; talker_bloc_logger formats states eagerly (test: 20 `toString` per 10 filtered changes) | **Yes**: `isLoggable` first, lazy `Function` messages | n/a | n/a | n/a (caller builds the string) | No level filter on breadcrumbs | No level filter |

Behaviour checks backing the table: `test/filtered_cost_test.dart` (9 tests:
Lucia prod formats nothing even with crash reporting; Lucia dev formats each
state once across changes (10 changes, 11 formats); Lucia dev formats 2
values for a first change; talker_bloc_logger formats filtered states; talker
observers bypass the logger level; logger builds a `LogEvent` when filtered;
logger's default filter is `DevelopmentFilter`; logging builds nothing) and
`test/lucia_crashlytics_test.dart` (4 tests).

## Where Lucia wins

- **Least setup code**: 24 lines, no classes (next: Crashlytics-only 50,
  GetX 56, riverpod+logging 70).
- **Cheapest per state change** in both modes in this bench (medians of 3):
  filtered +10 ns (riverpod+logging +125, GetX +135), dev +633 ns
  (riverpod+logging +878 without redaction, GetX +1656).
- The only option with environment presets, automatic state-change logs
  with store **and** action names, analytics routing and crash routing in
  one package with no glue.
- A real redaction hook applied once before every consumer, also to
  breadcrumbs, crash context, analytics and exported state (Sentry's hooks
  cover breadcrumbs and events only; the rest have none).
- Production state-change breadcrumbs (`CartStore.add`) without logging
  them, for +56 ns per change and no text until a crash.
- Store errors are reported automatically with store + method context, and
  `ReportableError.isBug == false` keeps expected failures out of crash
  reports.
- File and batched remote sinks built in; an in-app log view built from
  widgets only (talker_flutter's needs Material).

## Where Lucia still trails (honest)

- Vendor adapters are the app's job (zero third-party dependencies): a
  22-line `CrashReporter` for Crashlytics (`lib/stacks/lucia_crashlytics_adapter.dart`),
  the same for Sentry. Sentry/Crashlytics stacks get native crash capture
  from the vendor SDK, which Lucia does not replace.
- Sentry records automatic breadcrumbs for navigation, HTTP and lifecycle;
  Lucia records navigation (`LuciaRouteObserver`) and `lucia_net` calls, not
  app lifecycle.
- Measured under heavy machine load (load average 10-19); run-to-run spread
  is large for the BLoC and Riverpod rows. At prod level riverpod+logging
  beat Lucia in one of three runs (-84 vs +10, both within noise); at dev
  level Lucia was cheapest in all three runs.

## Findings in Lucia (all fixed by the observability patch)

1. **Crash breadcrumbs bypassed sinks** (`Logger._write` sent the original
   record's text to `CrashReporter.breadcrumb`). Fixed: `Lucia.redact`
   runs once in `Logger.log`; sinks and breadcrumbs share the redacted
   record. `test/lucia_crashlytics_test.dart` "fixed: Lucia.redact protects
   sinks and crash breadcrumbs alike".
2. **Not zero-cost when filtered once crash reporting was set.** Fixed: a
   `Transition` is built only for an observer or a `TransitionLog`; a
   filtered change with crash reporting keeps a name-only crumb; nothing is
   formatted per line for breadcrumbs. Measured above (+218 -> +10).
3. **Docs vs default: dev did not log state changes.** Fixed: development
   defaults to `trace`, also before anything touches `Lucia.logger`.
   "fixed: default dev logger logs state changes (trace)".
4. **`Lucia.env` could not restore env defaults.** Fixed: `env` applies
   defaults to every setting not set by hand (and no longer resets an
   explicit `analyticsEnabled`); `Lucia.resetServices()` drops all service
   settings.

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
- `test/` 37 tests. `bench/overhead_test.dart` overhead.
- `tool/count_setup.dart` line counts. `results/*.md` raw tables.
