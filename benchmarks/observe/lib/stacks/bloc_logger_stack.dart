import 'dart:async';

import 'package:bloc/bloc.dart';
import 'package:flutter/foundation.dart';
import 'package:logger/logger.dart';

import '../common.dart';
import 'bloc_app.dart';

// setup:begin
const _levels = {
  Env.dev: Level.trace,
  Env.staging: Level.info,
  Env.prod: Level.warning,
};
const _names = {
  Level.trace: 'TRACE',
  Level.debug: 'DEBUG',
  Level.info: 'INFO',
  Level.warning: 'WARN',
  Level.error: 'ERROR',
  Level.fatal: 'FATAL',
};

/// logger has no tags: the message carries one.
class Tagged {
  Tagged(this.tag, this.text);
  final String tag;
  final Object text; // String or String Function() (built only if logged)
}

/// Printer = redaction hook; prints `LEVEL|tag|message`.
class RedactPrinter extends LogPrinter {
  @override
  List<String> log(LogEvent e) {
    final m = e.message;
    final (tag, raw) = m is Tagged ? (m.tag, m.text) : ('-', m);
    final text = raw is Function ? raw() : raw;
    return ['${_names[e.level]}|$tag|${redact('$text')}'];
  }
}

class TestOutput extends LogOutput {
  TestOutput(this.out);
  final Out out;
  @override
  void output(OutputEvent e) {
    if (out.counting) {
      out.count++;
    } else {
      out.lines.add(e.lines.first);
    }
  }
}

class Observe {
  Observe(Env env, this.out)
    : ring = MemoryOutput(bufferSize: crumbCount, secondOutput: TestOutput(out)) {
    log = Logger(
      filter: ProductionFilter(), // default DevelopmentFilter logs nothing in release
      printer: RedactPrinter(),
      output: ring,
      level: _levels[env],
    );
  }
  final Out out;
  final MemoryOutput ring;
  late final Logger log;

  void crash(Object e, bool fatal, String reason) => out.crash(fatal, e, reason, [
    for (final o in ring.buffer) o.lines.first,
  ]);

  void install() {
    FlutterError.onError = (d) {
      log.e(Tagged('-', 'Flutter error {library: ${d.library}}'));
      crash(d.exception, false, 'Flutter error');
    };
    PlatformDispatcher.instance.onError = (e, s) {
      onZoneError(e, s);
      return true;
    };
  }

  void onZoneError(Object e, StackTrace s) {
    log.f(Tagged('-', 'Uncaught error'));
    crash(e, true, 'Uncaught error');
  }
}

class LogObserver extends BlocObserver {
  LogObserver(this.o);
  final Observe o;
  @override
  void onTransition(Bloc bloc, Transition t) {
    super.onTransition(bloc, t);
    final action = (t.event as Named).name;
    o.log.t(
      Tagged(
        '${bloc.runtimeType}',
        () => '$action: ${t.currentState} -> ${t.nextState}',
      ),
    );
    final params = analyticsFor(action, t.currentState);
    if (params != null) {
      o.log.d(Tagged('analytics', 'event $action $params'));
      o.out.event(action, params);
    }
  }
}
// setup:end

class BlocLoggerStack extends Stack {
  @override
  String get name => 'bloc+logger';
  late CartStore store;
  Observe? o;

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Bloc.observer = const _NoObserver();
    if (observe) {
      o = Observe(env, out)..install();
      Bloc.observer = LogObserver(o!);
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
  void info(String m) => o?.log.i(Tagged('app', m));
  @override
  void debug(String m) => o?.log.d(Tagged('app', m));
  @override
  void warn(String m) => o?.log.w(Tagged('app', m));
  @override
  void guard(void Function() body) => runZonedGuarded(body, o!.onZoneError);
  @override
  Future<void> bench(int n) => store.benchRun(n);
  @override
  Future<void> tearDown() => store.close();
}

class _NoObserver extends BlocObserver {
  const _NoObserver();
}
