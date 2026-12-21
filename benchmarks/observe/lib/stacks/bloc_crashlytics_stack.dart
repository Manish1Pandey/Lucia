// BLoC + Firebase Crashlytics only: Crashlytics.log() lines are the log
// and the breadcrumbs. The platform layer is faked (see fakes/).
import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';

import '../common.dart';
import '../fakes/firebase_fakes.dart';
import 'bloc_app.dart';

// setup:begin
const _order = ['TRACE', 'DEBUG', 'INFO', 'WARN', 'ERROR', 'FATAL'];
const _min = {Env.dev: 0, Env.staging: 2, Env.prod: 3};

/// Crashlytics has no levels, tags or redaction: all hand-written.
abstract final class Log {
  static int min = 99;
  static void at(String level, String tag, Object message) {
    if (_order.indexOf(level) < min) return;
    final text = message is String Function() ? message() : '$message';
    FirebaseCrashlytics.instance.log('$level|$tag|${redact(text)}');
  }
}

void installCrashlytics(Env env) {
  Log.min = _min[env]!;
  final c = FirebaseCrashlytics.instance;
  FlutterError.onError = (d) {
    Log.at('ERROR', '-', 'Flutter error {library: ${d.library}}');
    c.recordError(d.exception, d.stack, reason: 'Flutter error');
  };
  PlatformDispatcher.instance.onError = (e, s) {
    onZoneError(e, s);
    return true;
  };
}

void onZoneError(Object e, StackTrace s) {
  Log.at('FATAL', '-', 'Uncaught error');
  FirebaseCrashlytics.instance.recordError(
    e,
    s,
    reason: 'Uncaught error',
    fatal: true,
  );
}

class CrashlyticsBlocObserver extends BlocObserver {
  CrashlyticsBlocObserver(this.out);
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

class BlocCrashlyticsStack extends Stack {
  @override
  String get name => 'bloc+crashlytics';
  late CartStore store;
  late Out out;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    this.out = out;
    await setUpFirebaseFakes();
    CrashlyticsCalls.clear();
    Bloc.observer = const _NoObserver();
    Log.min = 99;
    if (observe) {
      installCrashlytics(env);
      Bloc.observer = CrashlyticsBlocObserver(out);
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

  /// Test sink = what reached the (fake) native SDK.
  @override
  Future<void> tearDown() async {
    await store.close();
    Log.min = 99;
    if (out.counting) return;
    out.lines.addAll(CrashlyticsCalls.logs);
    for (final e in CrashlyticsCalls.errors) {
      final crumbs = e.logs.length <= crumbCount
          ? e.logs
          : e.logs.sublist(e.logs.length - crumbCount);
      out.crash(e.fatal, e.exception, e.reason ?? '', crumbs);
    }
  }
}

class _NoObserver extends BlocObserver {
  const _NoObserver();
}
