// Talker setup shared by the BLoC and Riverpod talker stacks.

import 'package:flutter/foundation.dart';
import 'package:talker/talker.dart';

import '../common.dart';

// setup:begin
const _min = {
  Env.dev: LogLevel.verbose,
  Env.staging: LogLevel.info,
  Env.prod: LogLevel.warning,
};
const _names = {
  LogLevel.verbose: 'TRACE',
  LogLevel.debug: 'DEBUG',
  LogLevel.info: 'INFO',
  LogLevel.warning: 'WARN',
  LogLevel.error: 'ERROR',
  LogLevel.critical: 'FATAL',
};

/// State-change logs from the bloc/riverpod adapters carry no or `debug`
/// level; they are treated as `verbose` here.
LogLevel levelOf(TalkerData d) =>
    d.key == TalkerKey.blocTransition || d.key == TalkerKey.riverpodUpdate
    ? LogLevel.verbose
    : d.logLevel ?? LogLevel.debug;

int _rank(LogLevel l) => logLevelPriorityList.reversed.toList().indexOf(l);

/// Talker has no level filter for observers/history: key filter only.
class LevelFilter extends TalkerFilter {
  LevelFilter(Env env) : min = _rank(_min[env]!);
  final int min;
  @override
  bool filter(TalkerData item) => _rank(levelOf(item)) >= min;
}

/// Turns a talker record into the canonical (tag, message).
typedef Describe = (String, String)? Function(TalkerData d);

/// Observer = test sink, redaction hook, breadcrumb ring and crash router.
class CrashObserver extends TalkerObserver {
  CrashObserver(this.out, this.describe);
  final Out out;
  final Describe describe;
  final ring = Ring();

  String _canon(TalkerData d) {
    final (tag, msg) = describe(d) ?? _split(d.message ?? '');
    return '${_names[levelOf(d)]}|$tag|${redact(msg)}';
  }

  (String, String) _split(String m) => m.startsWith('[')
      ? (m.substring(1, m.indexOf(']')), m.substring(m.indexOf(']') + 2))
      : ('-', m);

  void _line(TalkerData d) {
    final line = _canon(d);
    ring.add(line);
    if (out.counting) {
      out.count++;
      return;
    }
    out.lines.add(line);
  }

  @override
  void onLog(TalkerData log) {
    _line(log);
    final e = log.exception ?? log.error;
    if (log.logLevel == LogLevel.critical && e != null) {
      out.crash(true, e, log.message ?? '', ring.items);
    }
  }

  /// One message field: the reason is the text before the details.
  String _reason(TalkerData d) => (d.message ?? '').split(' {').first;

  @override
  void onError(TalkerError err) {
    _line(err);
    out.crash(false, err.error!, _reason(err), ring.items);
  }

  @override
  void onException(TalkerException err) {
    _line(err);
    out.crash(false, err.exception!, _reason(err), ring.items);
  }
}

Talker makeTalker(Env env, Out out, Describe describe) => Talker(
  settings: TalkerSettings(useConsoleLogs: false),
  filter: LevelFilter(env),
  observer: CrashObserver(out, describe),
);

void installErrors(Talker talker) {
  FlutterError.onError = (d) => talker.handle(
    d.exception,
    d.stack,
    'Flutter error {library: ${d.library}}',
  );
  PlatformDispatcher.instance.onError = (e, s) {
    talker.critical('Uncaught error', e, s);
    return true;
  };
}
// setup:end
