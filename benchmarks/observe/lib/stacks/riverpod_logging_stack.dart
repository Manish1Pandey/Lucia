import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';
import 'package:riverpod/riverpod.dart';

import '../common.dart';
import 'riverpod_app.dart';

// setup:begin
final _min = {Env.dev: Level.FINEST, Env.staging: Level.INFO, Env.prod: Level.WARNING};
final _names = {
  Level.FINEST: 'TRACE',
  Level.FINE: 'DEBUG',
  Level.INFO: 'INFO',
  Level.WARNING: 'WARN',
  Level.SEVERE: 'ERROR',
  Level.SHOUT: 'FATAL',
};

class Observe {
  Observe(Env env, this.out) {
    Logger.root.level = _min[env];
    sub = Logger.root.onRecord.listen(_write); // sync broadcast stream
  }
  final Out out;
  final ring = Ring();
  late final StreamSubscription<LogRecord> sub;

  void _write(LogRecord r) {
    final tag = r.loggerName.isEmpty ? '-' : r.loggerName;
    final line = '${_names[r.level]}|$tag|${redact(r.message)}'; // redaction hook
    ring.add(line);
    if (out.counting) {
      out.count++;
      return;
    }
    out.lines.add(line);
  }

  void install() {
    FlutterError.onError = (d) {
      Logger.root.severe('Flutter error {library: ${d.library}}');
      out.crash(false, d.exception, 'Flutter error', ring.items);
    };
    PlatformDispatcher.instance.onError = (e, s) {
      onZoneError(e, s);
      return true;
    };
  }

  void onZoneError(Object e, StackTrace s) {
    Logger.root.shout('Uncaught error');
    out.crash(true, e, 'Uncaught error', ring.items);
  }
}

final class LogObserver extends ProviderObserver {
  LogObserver(this.out);
  final Out out;
  final _analytics = Logger('analytics');

  @override
  void didUpdateProvider(ProviderObserverContext c, Object? prev, Object? next) {
    final action = Actions.current;
    Logger(c.provider.name ?? '${c.provider.runtimeType}')
        .finest(() => '$action: $prev -> $next');
    final params = analyticsFor(action, prev);
    if (params != null) {
      _analytics.fine('event $action $params');
      out.event(action, params);
    }
  }
}
// setup:end

class RiverpodLoggingStack extends Stack {
  @override
  String get name => 'riverpod+logging';
  late ProviderContainer container;
  late CartStore store;
  Observe? o;
  final _app = Logger('app');

  @override
  Future<void> setUp(Env env, Out out, {bool observe = true}) async {
    Logger.root.level = Level.OFF;
    if (observe) o = Observe(env, out)..install();
    container = ProviderContainer(observers: [if (observe) LogObserver(out)]);
    container.listen(cartProvider, (_, _) {});
    store = container.read(cartProvider.notifier);
  }

  @override
  Future<void> add(String item) async => store.add(item);
  @override
  Future<void> checkout() async => store.checkout();
  @override
  void info(String m) => _app.info(m);
  @override
  void debug(String m) => _app.fine(m);
  @override
  void warn(String m) => _app.warning(m);
  @override
  void guard(void Function() body) => runZonedGuarded(body, o!.onZoneError);
  @override
  Future<void> bench(int n) async {
    for (var i = 0; i < n; i++) {
      store
        ..add('x')
        ..clear();
    }
  }

  @override
  Future<void> tearDown() async {
    await o?.sub.cancel();
    container.dispose();
    Logger.root.level = Level.OFF;
  }
}
