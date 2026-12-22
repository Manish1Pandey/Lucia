<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/lucia-mask-tricolor-dark.png">
    <img src="assets/lucia-mask-tricolor-light.png" alt="Lucia" width="160">
  </picture>
</p>

<h1 align="center">App-wide log, analytics and crash reporting</h1>

<p align="center"><b>App-wide log, analytics and crash reporting, for any vendor.</b></p>

<p align="center"><img src="https://img.shields.io/badge/Guide-2F6868?style=flat" alt="Guide"> <img src="https://img.shields.io/badge/read-6%20min-1C3C3C" alt="6 min read"></p>

---

**Contents**

- [Environment](#environment)
- [Log](#log)
- [Redaction](#redaction)
- [Analytics](#analytics)
- [Crash reporting](#crash-reporting)
- [In-app log view](#in-app-log-view)
- [Firebase, Sentry or any other service](#firebase-sentry-or-any-other-service)
- [Testing](#testing)

Lucia has three app-wide services. Each one is off or quiet until you
set it up, and each works with any vendor:

| Service | Set it with | Fed automatically by |
|---|---|---|
| Log | `Lucia.logger` (has defaults) | store errors, store changes (`trace`, shown when you ask for it), network calls |
| Analytics | `Lucia.analytics = ...` | `track(...)`, `Mutation(event:)`, `LuciaRouteObserver` |
| Crash reporting | `Lucia.crashes = ...` | store errors, server errors, `fatal` lines, `catchErrors()` |

Every code block on this page is a complete Dart file, checked by the test
suite on every run.

## Environment

`Lucia.env` is `development`, `staging` or `production`. By default it is
`production` in release and profile builds and `development` otherwise. To pick one at
build time, pass `--dart-define=LUCIA_ENV=staging`. Each environment comes
with its own defaults:

| | development | staging | production |
|---|---|---|---|
| Log level | `info` (info, warnings, errors) | `info` | `warn` |
| Log goes to | console | console + memory | crash reports, as breadcrumbs |
| Analytics events | logged only | sent | sent |

So development prints info lines, warnings and errors, and no store
changes. To print every store change with its store, action and states
(`TRACE [CartStore] add: [] -> [apple]`), ask for `trace`:
`Lucia.logger = Logger(level: LogLevel.trace, sinks: [ConsoleSink()])`.
In a test, `Logger.quietInTests = false` (before the logger is first
used, or then call `Lucia.resetServices()`) gives the development
logger the `trace` level.

Setting `Lucia.env` applies that environment's defaults to every service
setting you have not set yourself: the logger, unless you assigned
`Lucia.logger`, and `Lucia.analyticsEnabled`, unless you assigned it.
What you set is kept. Set `env` first, then configure: a change to the
default logger (its level or sinks) is replaced by the new environment's
default logger. `Lucia.resetServices()` drops every service setting
(logger, analytics switch, `analytics`, `crashes`, `redact`,
`breadcrumbs`) and goes back to the defaults of the current `env`, as at
app start. Tests use it in `setUp`.

## Log

There are six levels: `trace`, `debug`, `info`, `warn`, `error` and
`fatal`. Inside a store, `logger` is already tagged with the store's name.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class CartStore extends Store<List<String>> {
  CartStore() : super(const []);

  void add(String item) {
    set([...state, item]);
    logger.i('added', data: {'item': item, 'count': state.length});
  }
}

void anywhere() {
  Lucia.logger.w('disk almost full', data: {'freeMb': 120});
  // A message built only when the line is written:
  Lucia.logger.d(() => 'expensive dump: ${List.generate(3, (i) => i)}');
}
```

A line below the current level costs one comparison. A store change
below the level costs nothing either: no text and no states are built.
With crash reporting set it is kept as a breadcrumb by name only
(`CartStore.add`), turned into text only if a crash report reads it.
Lines go to **sinks**:

- `ConsoleSink` prints them.
- `MemorySink` keeps the last N lines, for a bug report.
- `FileSink` writes rolling files (from `package:lucia/file_log.dart`; not
  on web).
- `BatchSink` sends batches anywhere you choose.

You can also write your own sink: a `LogSink` subclass, or a function
with `LogSink.callback((record) => ...)`.

```dart
import 'dart:io';

import 'package:lucia/file_log.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Future<void> setUpLogging(Directory appSupport) async {
  final recent = MemorySink(limit: 300);
  Lucia.logger = Logger(
    level: Lucia.env == LuciaEnv.production ? LogLevel.warn : LogLevel.debug,
    sinks: [
      if (Lucia.env != LuciaEnv.production) ConsoleSink(colors: true),
      recent,
      FileSink(Directory('${appSupport.path}/logs')),
      BatchSink(send: (lines) => upload([for (final l in lines) l.toJson()])),
    ],
  );
}

Future<void> upload(List<Map<String, Object?>> lines) async {
  // Send to your server or any logging service.
}
```

## Redaction

Set `Lucia.redact` to keep personal data out of everything Lucia sends.
It runs once per line, before any sink, breadcrumb, crash report or
analytics vendor sees it: on log messages (store-change lines included)
and the strings in their data, crash reasons and context, analytics
parameters, and exported transitions (`TransitionLog.toJson`, DevTools).
Stores keep their real state.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

final _email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');

void setUpRedaction() {
  Lucia.redact = (text) => text.replaceAll(_email, '<email>');
  Lucia.logger.i('signed in as bob@example.com'); // signed in as <email>
}
```

## Analytics

Give `Analytics.callback` the functions you use (`event`, `screen`,
`user`, `reset`); no class needed. Then call `track` from a store or from
anywhere. A reusable adapter can subclass `Analytics` instead and override
the same methods.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

class CheckoutStore extends Store<int> {
  CheckoutStore() : super(0);

  // Sends pay_started, then pay_done or pay_failed (with the error type).
  final pay = Mutation<String>(event: 'pay');

  void addCoupon(String code) => track('coupon_added', {'code': code});
}

void start(void Function(String name, Map<String, Object?> params) send) {
  Lucia.analytics = Analytics.callback(event: send);
}
```

In development, events are logged only; set `Lucia.analyticsEnabled =
true` to send them there too.

For screen views, add `LuciaRouteObserver` to your navigator. It names
each screen after its route name, or after the page widget's type for
unnamed routes.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget app(Route<void> Function(RouteSettings) routes) => WidgetsApp(
  color: const Color(0xFF000000),
  onGenerateRoute: routes,
  navigatorObservers: [LuciaRouteObserver()],
);
```

## Crash reporting

Set `Lucia.crashes` to send these to it:

- Store errors, with the store and method as context. An error that
  implements `ReportableError` with `isBug == false` is logged as a warning
  instead and not sent. `NetError` does this for offline, timeout, cancel and
  4xx, so a wrong password or a dropped connection files no crash report.
- Server errors (5xx) and decode failures from `lucia_net`.
- `fatal` log lines.
- Breadcrumbs: log lines and store changes, so each report shows what led
  to the error.

`catchErrors()` also sends Flutter framework errors and uncaught async
errors; `Lucia.runGuarded(body)` does the same for errors of a zone.

Breadcrumbs are kept by Lucia in `Lucia.breadcrumbs` (the last 100 by
default) while `Lucia.crashes` is set: every written log line (the same
redacted record the sinks got) and, while `trace` is off, the name of each
store change. Nothing is formatted until you read them, normally once per
report (`report.breadcrumbs`). `Breadcrumbs(limit: 50, stateChanges:
false)` changes the size or keeps log lines only.

`CrashReporter.callback` needs no class. Its function gets a
`CrashReport`: error, stack trace, `fatal`, reason, context and the
breadcrumbs.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  Lucia.crashes = CrashReporter.callback(
    (report) => debugPrint(
      '${report.fatal ? 'FATAL' : 'ERROR'} ${report.reason}\n'
      '${report.breadcrumbs.join('\n')}',
    ),
  );
  catchErrors();
  Lucia.runGuarded(() => runApp(const SizedBox()));
}
```

A vendor that must hold breadcrumbs itself (for native crashes) also
passes `breadcrumb:`: each breadcrumb then reaches it as text when it
happens. `user:` gets the signed-in user. A reusable adapter can
subclass `CrashReporter` instead (override `record`, and
`liveBreadcrumbs` plus `breadcrumb` for a live trail).

## In-app log view

`LuciaLogOverlay` puts a small `LOG` button over your app. It opens a
live list of log lines and store changes, with a level filter, text
search, a filter by tag (store type, `net`, `analytics`), pause, clear
and share (copies to the clipboard, or calls `onShare`). It is built from
widgets only, so it works with Material, Cupertino or neither. It shows
in debug and profile builds; in release builds it returns your app and
creates nothing, unless you pass `enabled: true`. While it is enabled a
`LuciaLogBuffer` keeps the last 1000 entries.

```dart
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

Widget app(Widget home) => WidgetsApp(
  color: const Color(0xFF000000),
  builder: (context, child) => LuciaLogOverlay(child: child!),
  home: home,
);
```

To place the list yourself, attach a `LuciaLogBuffer` and show a
`LuciaLogView(buffer: buffer)`.

## Firebase, Sentry or any other service

Lucia has no third-party dependencies, so it ships no adapter for a
particular service. An adapter is a few lines of `CrashReporter.callback`
and `Analytics.callback` that call the service's own API. Reasons,
context and breadcrumbs arrive already redacted. The shape, with the
vendor's calls passed in (for Firebase: `recordError`, `log`,
`setUserIdentifier` and `logEvent`):

```dart
import 'package:flutter_lucia/flutter_lucia.dart';

/// Lucia -> a crash service that keeps its own breadcrumb log.
CrashReporter vendorCrashes({
  required void Function(Object error, StackTrace stack,
          {String? reason, required bool fatal})
      recordError,
  required void Function(String line) log,
  required void Function(String id) setUser,
  required void Function(String key, String value) setKey,
}) => CrashReporter.callback(
  (r) {
    r.context.forEach((k, v) => setKey(k, '$v'));
    recordError(r.error, r.stackTrace, reason: r.reason, fatal: r.fatal);
  },
  breadcrumb: log, // native crashes carry the trail too
  user: (id) => setUser(id ?? ''),
);
```

With Firebase this is
`CrashReporter.callback((r) => crashlytics.recordError(r.error, r.stackTrace, reason: r.reason, fatal: r.fatal), breadcrumb: crashlytics.log, ...)`.
Set `Lucia.crashes` / `Lucia.analytics` once in `main`, before
`catchErrors()`. The service's project setup and config files belong to
your app.

## Testing

The test helpers (`package:flutter_lucia/testing.dart`) have
`RecordingAnalytics` and `RecordingCrashes`. Combine them
with `MemorySink` for the log, and call `Lucia.resetServices()` in
`setUp` so each test starts from the defaults.

```dart
import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

class CartStore extends Store<int> {
  CartStore() : super(0);
  void add() {
    set(state + 1);
    track('added_to_cart');
  }
}

void main() {
  setUp(Lucia.resetServices);

  test('adding tracks an event', () {
    final analytics = RecordingAnalytics();
    Lucia.analytics = analytics;
    Lucia.analyticsEnabled = true;
    CartStore().add();
    expect(analytics.events.single.$1, 'added_to_cart');
  });
}
```

---

**Where next:** [gRPC](../packages/lucia_grpc/README.md) · [Start](start.md) · [Guide](guide.md) · [Cookbook](cookbook.md) · [All of Lucia](../README.md)
