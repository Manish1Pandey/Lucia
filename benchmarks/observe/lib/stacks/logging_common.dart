// Shared by the provider, mobx, signals and redux stacks (fill 2026-12-21):
// the same package:logging setup as riverpod_logging_stack.dart (levels per
// env, redaction, breadcrumb ring, crash routing), plus a `track` helper
// for analytics. Counted in each stack's setup lines, as talker_common.dart is.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:logging/logging.dart';

import '../common.dart';

// setup:begin
final _min = {
  Env.dev: Level.FINEST,
  Env.staging: Level.INFO,
  Env.prod: Level.WARNING,
};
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
    current = this;
  }
  static Observe? current;
  final Out out;
  final ring = Ring();
  late final StreamSubscription<LogRecord> sub;

  void _write(LogRecord r) {
    final tag = r.loggerName.isEmpty ? '-' : r.loggerName;
    final line =
        '${_names[r.level]}|$tag|${redact(r.message)}'; // redaction hook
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

// setup:end

/// Test glue (not setup): undo what Observe did.
extension ObserveClose on Observe {
  Future<void> close() async {
    await sub.cancel();
    Observe.current = null;
    Logger.root.level = Level.OFF;
  }
}

// setup:begin
/// Analytics: logs the event, then sends it (no-op when nothing is set up).
void track(String name, Map<String, Object?> params) {
  final o = Observe.current;
  if (o == null) return;
  Logger('analytics').fine('event $name $params');
  o.out.event(name, params);
}

// setup:end
