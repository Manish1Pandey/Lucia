# Observability patch (log / analytics / crash layer)

Patch: `observability.patch` (`diff -ruN` of `packages/` and `doc/`, 17
files). Made against a copy of `~/Desktop/Lucia` from 2026-12-19 03:05 and
checked at 03:22 on a fresh full copy of the then-current tree: it applies
cleanly (`patch -p1 < patches/observability.patch` from the repo root), and
then `flutter analyze` (lucia, flutter_lucia, lucia_test, lucia_net,
lucia_router) reports no issues and every suite passes: lucia 370,
flutter_lucia 95 (docs_test included), lucia_test 37, lucia_router 76,
lucia_net 72, lucia_paths 34, lucia_lint 23 (`dart test`).
No dependencies added: Dart/Flutter SDK only.

## 1. Redaction hook (bug: crash breadcrumbs bypassed sinks)

| File | Function / member | What |
|---|---|---|
| `packages/lucia/lib/src/core/observer.dart` | `Lucia.redact` (new static) | `String Function(String)?`, applied once per record before any sink, breadcrumb, crash report or analytics vendor. |
| `packages/lucia/lib/src/core/services.dart` | `Logger.log` | Redacts the message and every string in `data` (deep: maps, lists) once, before `_write`. Sinks and breadcrumbs share the same redacted `LogRecord`. |
| `services.dart` | `_redactText`, `_redactValue`, `_redactMap` (new) | Helpers. |
| `services.dart` | `LogRecord.toString` / `toJson` | The error's text is redacted when formatted (the error object is kept for its type). |
| `observer.dart` | `Lucia.recordError` | Redacts `reason` and `context` before logging and `CrashReporter.record`. |
| `services.dart` | `_serviceError` | Redacts the crash reason. |
| `observer.dart` | `Lucia.track` | Redacts string analytics parameters (log line and vendor). |
| `observer.dart` | `Lucia.screen` | Screen breadcrumb text redacted. |
| `observer.dart` | `Transition.toString` | Redacted. |
| `packages/lucia/lib/src/core/log.dart` | `_jsonValue` | `TransitionLog.toJson` and DevTools JSON (`ext.lucia.stores` / `log`) redact every string in state values; stores keep their real state (time travel unaffected). |

Repro from the comparison (`test/lucia_crashlytics_test.dart`, formerly "a
redacting LogSink does not protect crash breadcrumbs") now passes the other
way round: sink and crash breadcrumbs both hold `<email>`.

## 2. Filtered state changes are free (bug: not free once a crash reporter existed)

| File | Function / member | What |
|---|---|---|
| `observer.dart` | `_updateReporting`; new flags `_transitions`, `_crumbing`, `_observing`, `_servicesReady` | `_reporting` now means "states are needed" (observer, log or trace line). `_crumbing` = crash reporter set, trace off, `breadcrumbs.stateChanges` on: only a name-only crumb is kept. |
| `packages/lucia/lib/src/core/store.dart` | `_setSlow`, `_report`, new `_crumb` | A `Transition` (and its `DateTime.now()`) is built only when an observer or a `TransitionLog` is set. A filtered change with crash reporting only records `(store, action name, time)` in the ring: no text, no states. |
| `packages/lucia/lib/src/core/collections.dart` | `_InPlace._changed` | Collection cells take no snapshot for a crumb. |
| `services.dart` | `Breadcrumbs` (new, exported), `_StateCrumb` | Fixed-size ring (`limit` 100, `stateChanges` true). Holds written `LogRecord`s (no copy) and state crumbs; formatted only when `records` / `dump()` is read. |
| `observer.dart` | `Lucia.breadcrumbs` (new) | The ring; filled only while `Lucia.crashes` is set. |
| `services.dart` | `Logger._write` | Adds the record to the ring; no `'$record'` formatting per line any more. |
| `services.dart` | `CrashReporter.liveBreadcrumbs` (new, default false), `breadcrumb` | `breadcrumb(text)` is called only for reporters that opt in (vendors that must hold crumbs natively, e.g. Crashlytics' log). **Migration:** an adapter that overrides `breadcrumb` must also return `true` from `liveBreadcrumbs`, or read `Lucia.breadcrumbs` in `record`. `MultiCrashReporter` forwards to opted-in targets only. `RecordingCrashes` (lucia_test) opts in. |
| `services.dart` | `_serviceTransition` (new signature), `_serviceCrumb`, `_typeName`, `_forgetLastLine` | The trace line is built directly (no closure, no `Transition`). Each state is turned into text and redacted once: the next state's text is reused as the previous state of that store's following change (identity-checked; dropped on store dispose and when `Lucia.redact` changes). Type names cached per `Type`. |
| `store.dart` | `_nameNow`, `dispose` | Task names captured for crumbs too; cached line released on dispose. |

## 3. Development shows state changes by default (docs vs default)

| File | Function / member | What |
|---|---|---|
| `services.dart` | `Logger.forEnv`, new `Logger.defaultLevel` | development = `trace` (was `debug`), staging `info`, production `warn`. |
| `store.dart` | `_StoreCore` constructor | `if (!_servicesReady) _updateReporting();` so the env default logger logs changes even if nothing touched `Lucia.logger` first (one bool check per store creation). |
| `doc/services.md` | Environment | Table says `trace (every store change)` and shows the line format. |

## 4. `Lucia.env` / `Lucia.resetServices()` semantics

| File | Function / member | What |
|---|---|---|
| `observer.dart` | `Lucia.env` setter | Applies the env's defaults to every service setting not set by hand: logger (unless assigned) and `analyticsEnabled` (unless assigned; previously an explicit choice was silently reset by env). |
| `observer.dart` | `Lucia.resetServices()` (new) | Drops all service settings: logger, analytics switch, `analytics`, `crashes`, `redact`, `breadcrumbs`; keeps `env`, `observer`, `log`, added observers. |
| `doc/services.md` | Environment, Testing | Semantics documented; tests call `resetServices` in `setUp`. |

## 5. In-app log view (widgets only)

| File | Member | What |
|---|---|---|
| `packages/flutter_lucia/lib/src/log_view.dart` (new) | `LuciaLogBuffer` | `LogSink` + observer (via `Lucia.addObserver`), ring of `limit` entries, `attach()` / `detach()`, `filtered(level, tag, search)`, `tags`; notifications coalesced per microtask; a store change shows once (trace line if written, else the transition). |
| same | `LuciaLogView` | Live list, level filter (T D I W E F = that level and up), text search (`EditableText`), tag/store filter, pause with "+N" counter, clear, share via `onShare` or clipboard, optional close. |
| same | `LuciaLogOverlay` | `LOG` button over the app; `enabled` defaults to `!dart.vm.product` (debug/profile); disabled returns `child` and creates nothing. |
| same | `LogViewEntry`, `LuciaLogViewTheme` | Entry model; colours. |
| `observer.dart` | `Lucia.addObserver` / `removeObserver` (new) | Extra observers next to `Lucia.observer` (used by the buffer). |
| `packages/flutter_lucia/lib/flutter_lucia.dart` | exports | The five names above. |
| `doc/services.md` | "In-app log view" | New section with snippet. |

## 6. Shorter setup

| File | Member | What |
|---|---|---|
| `services.dart` | `LogSink.callback`, `Analytics.callback`, `CrashReporter.callback`, `CrashReport` (new, exported) | Services without classes; `CrashReport.breadcrumbs` reads `Lucia.breadcrumbs`. |
| `observer.dart` | `Lucia.runGuarded(body, {reason})` (new) | The zone half of `catchErrors()`: uncaught zone errors go to `recordError(fatal: true)`. |
| `doc/services.md` | Redaction, Crash reporting | New sections / snippets (`CrashReporter.callback`, `runGuarded`, breadcrumbs, liveBreadcrumbs for vendors). Firebase paragraph fixed (`record` / `event`, not `report` / `track`). |

## Web stack-trace names

| File | Member | What |
|---|---|---|
| `packages/lucia/lib/src/core/naming.dart` | `_luciaNames`, `_storeMembers` | New core types and functions (`Breadcrumbs`, `CrashReport`, `_CallbackSink`, `_CallbackAnalytics`, `_CallbackCrashes`, `_StateCrumb`, `_redactText`, `_redactValue`, `_redactMap`, `_forgetLastLine`, `_serviceCrumb`, `_typeName`; member `_crumb`) registered so `web_naming_names_test` passes and web traces skip them. |

## Tests added / changed

- New `packages/lucia/test/v09_observability_test.dart` (24 tests) and
  `v09_default_env_test.dart` (1 test).
- New `packages/flutter_lucia/test/log_view_test.dart` (10 tests).
- Changed: `lucia/test/v05_services_test.dart` (dev default `trace`; env
  keeps an explicit analytics switch, `resetServices` restores; test
  reporters opt in to live breadcrumbs; `setUp` calls `resetServices`),
  `lucia/test/v07_test.dart` (crumb test on a production-level logger, plus
  pull-path assertions), `flutter_lucia/test/v05_services_test.dart`
  (reporter opts in to live breadcrumbs).
