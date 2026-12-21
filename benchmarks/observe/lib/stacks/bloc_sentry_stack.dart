// BLoC + Sentry only: Sentry breadcrumbs are the log, Sentry is the sink.
// Nothing is sent: beforeSend records the event and returns null, and the
// transport is a no-op.
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';
// ignore: implementation_imports
import 'package:sentry_flutter/src/bindings/platform_dispatcher_wrapper.dart';

import '../common.dart';
import 'bloc_app.dart';

// setup:begin
const _order = ['TRACE', 'DEBUG', 'INFO', 'WARN', 'ERROR', 'FATAL'];
const _min = {Env.dev: 0, Env.staging: 2, Env.prod: 3};
const _sentry = [
  SentryLevel.debug, // Sentry has no trace level
  SentryLevel.debug,
  SentryLevel.info,
  SentryLevel.warning,
  SentryLevel.error,
  SentryLevel.fatal,
];

/// Sentry has no minimum level for breadcrumbs: filtered here.
abstract final class Log {
  static int min = 99;
  static void at(String level, String tag, Object message) {
    final i = _order.indexOf(level);
    if (i < min) return;
    final text = message is String Function() ? message() : '$message';
    Sentry.addBreadcrumb(
      Breadcrumb(
        message: text,
        category: tag,
        level: _sentry[i],
        data: {'lvl': level},
      ),
    );
  }
}

String _canon(Breadcrumb b) => '${b.data!['lvl']}|${b.category}|${b.message}';

class _NoSend implements Transport {
  @override
  Future<SentryId?> send(SentryEnvelope envelope) async => null;
}

SentryFlutterOptions? lastOptions;
void Function()? testGlue;

Future<void> initSentry(Env env, Out out) async {
  Log.min = _min[env]!;
  await SentryFlutter.init((o) {
    lastOptions = o;
    o.dsn = 'https://public@o0.ingest.invalid/0';
    o.transport = _NoSend();
    o.autoInitializeNativeSdk = false;
    o.enableAutoSessionTracking = false;
    o.sendClientReports = false;
    o.markAutomaticallyCollectedErrorsAsFatal = false;
    o.maxBreadcrumbs = crumbCount; // native ring of the last N
    o.beforeBreadcrumb = (b, hint) {
      if (b?.data?['lvl'] == null) return null; // drop automatic crumbs
      // Scope.clone() (withScope) runs this again on kept crumbs.
      if (b!.data!['seen'] == true) return b;
      final red = b..message = redact(b.message ?? ''); // redaction hook
      red.data!['seen'] = true;
      out.counting ? out.count++ : out.lines.add(_canon(red));
      return red;
    };
    o.beforeSend = (event, hint) {
      final flutter = event.exceptions?.first.mechanism?.type == 'FlutterError';
      out.crash(
        event.level == SentryLevel.fatal,
        event.throwable!,
        flutter ? 'Flutter error' : 'Uncaught error',
        [for (final b in event.breadcrumbs ?? <Breadcrumb>[]) _canon(b)],
      );
      return null; // never sent
    };
  });
  testGlue?.call();
  // Sentry captures on its own; the local log line is added first.
  final sentryFlutter = FlutterError.onError!;
  FlutterError.onError = (d) {
    Log.at('ERROR', '-', 'Flutter error {library: ${d.library}}');
    sentryFlutter(d);
  };
  final sentryPlatform = PlatformDispatcher.instance.onError!;
  PlatformDispatcher.instance.onError = (e, s) {
    Log.at('FATAL', '-', 'Uncaught error');
    return sentryPlatform(e, s);
  };
}

void onZoneError(Object e, StackTrace s) {
  Log.at('FATAL', '-', 'Uncaught error');
  Sentry.captureException(
    e,
    stackTrace: s,
    withScope: (scope) => scope.level = SentryLevel.fatal,
  );
}

class SentryBlocObserver extends BlocObserver {
  SentryBlocObserver(this.out);
  final Out out;
  @override
  void onTransition(Bloc bloc, Transition t) {
    super.onTransition(bloc, t);
    final action = (t.event as Named).name;
    Log.at(
      'TRACE',
      '${bloc.runtimeType}',
      () => '$action: ${t.currentState} -> ${t.nextState}',
    );
    final params = analyticsFor(action, t.currentState);
    if (params != null) {
      Log.at('DEBUG', 'analytics', 'event $action $params');
      out.event(action, params);
    }
  }
}
// setup:end

/// Test glue (not counted): flutter_test's TestPlatformDispatcher.onError
/// setter is a no-op, so Sentry's OnErrorIntegration (which sets it through
/// the binding) installs nothing under `flutter test`. Run it again on the
/// real dispatcher.
void _sentryOnErrorGlue() {
  if (PlatformDispatcher.instance.onError != null) return;
  OnErrorIntegration(
    dispatchWrapper: PlatformDispatcherWrapper(PlatformDispatcher.instance),
  ).call(HubAdapter(), lastOptions!);
}

class BlocSentryStack extends Stack {
  @override
  String get name => 'bloc+sentry';
  late CartStore store;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Bloc.observer = const _NoObserver();
    Log.min = 99;
    if (observe) {
      testGlue = _sentryOnErrorGlue;
      await initSentry(env, out);
      Bloc.observer = SentryBlocObserver(out);
    }
    store = CartStore();
  }

  @override
  Future<void> add(String item) {
    store.add(Add(item));
    return store.drain();
  }

  @override
  Future<void> checkout() {
    store.add(Checkout());
    return store.drain();
  }

  @override
  void info(String m) => Log.at('INFO', 'app', m);
  @override
  void debug(String m) => Log.at('DEBUG', 'app', m);
  @override
  void warn(String m) => Log.at('WARN', 'app', m);
  @override
  void guard(void Function() body) => runZonedGuarded(body, onZoneError);
  @override
  Future<void> bench(int n) => store.benchRun(n);
  @override
  Future<void> tearDown() async {
    await store.close();
    await Sentry.close();
    Log.min = 99;
  }
}

class _NoObserver extends BlocObserver {
  const _NoObserver();
}
