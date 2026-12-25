part of '../core.dart';

// FR-45..48: environment, app-wide log, analytics and crash reporting.
// Everything here is off or quiet until set up, and costs nothing on the
// state-change path while unset.

/// Where the app runs (FR-45). Log, analytics and crash defaults follow it.
enum LuciaEnv {
  /// On a developer's machine: info and up printed; analytics only logged.
  /// Set `Logger(level: LogLevel.trace)` or `Logger.quietInTests = false` to
  /// see each store change (`trace`).
  development,

  /// Test builds for QA: info log to console and memory, analytics on.
  staging,

  /// The store build: warnings and up, sent to crash reporting as
  /// breadcrumbs; nothing printed.
  production;

  static LuciaEnv _fromDefines() {
    const named = String.fromEnvironment('LUCIA_ENV');
    for (final env in values) {
      if (env.name == named) return env;
    }
    // Profile builds measure release performance: they get release's
    // defaults (LUCIA_ENV=development turns the details back on).
    return _isProduct || _isProfile ? production : development;
  }
}

/// True in profile builds (`flutter run --profile`).
const bool _isProfile = bool.fromEnvironment('dart.vm.profile');

/// Whether this is a release build in the production environment (no
/// `LUCIA_ENV` define, or `production`). Its default logger writes
/// nowhere, so Lucia's own code skips it (`Lucia._coreLogger` is null
/// until the app sets or reads `Lucia.logger`) and an app that does not
/// use logging links none of it.
const bool _leanLogging =
    _isProduct &&
    (String.fromEnvironment('LUCIA_ENV') == '' ||
        String.fromEnvironment('LUCIA_ENV') == 'production');

/// Log levels, lowest first (FR-46). [off] turns logging off.
enum LogLevel {
  /// Every detail, including each store change.
  trace,

  /// Developer details: network calls, analytics events in development.
  debug,

  /// Normal events worth keeping.
  info,

  /// Something odd that the app recovered from.
  warn,

  /// A failure.
  error,

  /// A failure the app cannot recover from; also recorded as a crash.
  fatal,

  /// No logging.
  off,
}

/// One log line (FR-46).
final class LogRecord {
  /// Creates a record; [time] defaults to now.
  LogRecord(
    this.level,
    this.message, {
    this.tag,
    this.data,
    this.error,
    this.stackTrace,
    DateTime? time,
  }) : time = time ?? DateTime.now();

  /// How important it is.
  final LogLevel level;

  /// The text.
  final String message;

  /// Where it came from: a store's type name, `net`, or your own.
  final String? tag;

  /// Extra fields.
  final Map<String, Object?>? data;

  /// The error, if any.
  final Object? error;

  /// The error's stack trace, if any.
  final StackTrace? stackTrace;

  /// When it was logged.
  final DateTime time;

  /// A JSON-ready map (values that are not JSON become text).
  Map<String, Object?> toJson() => {
    'time': time.toIso8601String(),
    'level': level.name,
    if (tag != null) 'tag': tag,
    'message': message,
    if (data != null)
      'data': {for (final e in data!.entries) e.key: _jsonSafe(e.value)},
    if (error != null) 'error': _redactText('$error'),
    if (stackTrace != null) 'stackTrace': '$stackTrace',
  };

  /// `12:03:04.120 WARN  [CartStore] message {data} error`.
  @override
  String toString() {
    final t = time.toIso8601String();
    final clock = t.substring(t.indexOf('T') + 1, t.indexOf('T') + 13);
    final buffer = StringBuffer(clock)
      ..write(' ')
      ..write(level.name.toUpperCase().padRight(5));
    if (tag != null) buffer.write(' [$tag]');
    buffer.write(' $message');
    if (data != null && data!.isNotEmpty) buffer.write(' $data');
    if (error != null) buffer.write(' ${_redactText('$error')}');
    if (stackTrace != null) buffer.write('\n$stackTrace');
    return buffer.toString();
  }
}

/// [text] passed through [Lucia.redact], when set.
String _redactText(String text) {
  final redact = Lucia.redact;
  return redact == null ? text : redact(text);
}

/// [value] with every string inside it (map values, list items) passed
/// through [redact]. Other values are kept as they are.
Object? _redactValue(Object? value, String Function(String) redact) {
  if (value is String) return redact(value);
  if (value is Map) {
    return {
      for (final e in value.entries) e.key: _redactValue(e.value, redact),
    };
  }
  if (value is Iterable) {
    return [for (final v in value) _redactValue(v, redact)];
  }
  return value;
}

/// [map] with its string values passed through [Lucia.redact], when set.
Map<String, Object?>? _redactMap(Map<String, Object?>? map) {
  final redact = Lucia.redact;
  if (redact == null || map == null || map.isEmpty) return map;
  return {for (final e in map.entries) e.key: _redactValue(e.value, redact)};
}

Object? _jsonSafe(Object? value) {
  if (value == null || value is num || value is bool || value is String) {
    return value;
  }
  try {
    jsonEncode(value);
    return value;
  } on Object {
    return '$value';
  }
}

/// Where log lines go (FR-46). Override [write]; [flush] and [close] are
/// optional.
abstract class LogSink {
  /// Const constructor for subclasses.
  const LogSink();

  /// A sink that calls [write] for every line: no class needed.
  ///
  /// ```dart
  /// Lucia.logger.sinks.add(LogSink.callback((r) => print(r.message)));
  /// ```
  const factory LogSink.callback(void Function(LogRecord record) write) =
      _CallbackSink;

  /// Receives every line at or above the logger's level.
  void write(LogRecord record);

  /// Sends anything buffered.
  Future<void> flush() async {}

  /// Releases resources.
  Future<void> close() => flush();
}

final class _CallbackSink extends LogSink {
  const _CallbackSink(this._write);
  final void Function(LogRecord record) _write;

  @override
  void write(LogRecord record) => _write(record);
}

/// Prints lines (FR-46), with colours for terminals that show them.
final class ConsoleSink extends LogSink {
  /// Prints with [output] (default `print`).
  ConsoleSink({this.colors = false, void Function(String line)? output})
    : _output = output ?? print;

  /// Whether to add ANSI colours by level.
  final bool colors;
  final void Function(String line) _output;

  static const _codes = {
    LogLevel.trace: '90',
    LogLevel.debug: '36',
    LogLevel.info: '32',
    LogLevel.warn: '33',
    LogLevel.error: '31',
    LogLevel.fatal: '35',
  };

  @override
  void write(LogRecord record) {
    final line = '$record';
    _output(colors ? '\x1B[${_codes[record.level]}m$line\x1B[0m' : line);
  }
}

/// Keeps the last [limit] lines in memory (FR-46): attach them to a bug
/// report, show them on a debug screen, or check them in tests.
final class MemorySink extends LogSink {
  /// Keeps up to [limit] lines.
  MemorySink({this.limit = 500}) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit', 'must be >= 1');
  }

  /// The most lines kept.
  final int limit;
  final List<LogRecord> _records = [];

  /// The kept lines, oldest first.
  List<LogRecord> get records => List.unmodifiable(_records);

  /// The kept lines as text, one per line.
  String dump() => _records.join('\n');

  /// Forgets every line.
  void clear() => _records.clear();

  @override
  void write(LogRecord record) {
    if (_records.length == limit) _records.removeAt(0);
    _records.add(record);
  }
}

/// Collects lines and hands them to [send] in batches (FR-46): to your
/// own server or any logging service. Sent when [size] lines are waiting,
/// every [interval], and on [flush]. A failed send keeps the lines (up to
/// [keep]) for the next try.
final class BatchSink extends LogSink {
  /// Creates a batch sink.
  BatchSink({
    required Future<void> Function(List<LogRecord> batch) send,
    this.size = 50,
    this.interval = const Duration(seconds: 10),
    this.keep = 1000,
  }) : _send = send;

  /// Lines per batch.
  final int size;

  /// Longest wait before a partial batch is sent.
  final Duration interval;

  /// Most lines kept while sending fails; the oldest are dropped.
  final int keep;

  final Future<void> Function(List<LogRecord> batch) _send;
  final List<LogRecord> _waiting = [];
  Timer? _timer;
  Future<void>? _sending;

  /// Lines not sent yet.
  int get waiting => _waiting.length;

  @override
  void write(LogRecord record) {
    _waiting.add(record);
    if (_waiting.length > keep) _waiting.removeAt(0);
    if (_waiting.length >= size) {
      unawaited(flush());
    } else {
      _timer ??= Timer(interval, () => unawaited(flush()));
    }
  }

  @override
  Future<void> flush() async {
    _timer?.cancel();
    _timer = null;
    while (_sending != null) {
      await _sending;
    }
    if (_waiting.isEmpty) return;
    final batch = List.of(_waiting);
    _waiting.clear();
    final sending = _sendSafely(batch);
    _sending = sending;
    await sending;
    _sending = null;
  }

  Future<void> _sendSafely(List<LogRecord> batch) async {
    try {
      await _send(batch);
    } on Object {
      _waiting.insertAll(0, batch);
      if (_waiting.length > keep) {
        _waiting.removeRange(0, _waiting.length - keep);
      }
      // Try again after [interval], even when nothing else is logged.
      _timer ??= Timer(interval, () => unawaited(flush()));
    }
  }

  @override
  Future<void> close() async {
    await flush();
    // A failed flush set a retry timer; drop it so a later write can set
    // its own.
    _timer?.cancel();
    _timer = null;
  }
}

/// The app-wide logger (FR-46): `Lucia.logger.i('signed in')`. Inside a
/// store, `logger` is the same logger tagged with the store's type.
final class Logger {
  /// Creates a logger writing lines at or above [level] to [sinks].
  Logger({LogLevel level = LogLevel.info, List<LogSink>? sinks, this.tag})
    : _level = level,
      sinks = sinks ?? [],
      _parent = null;

  Logger._tagged(Logger parent, this.tag)
    : _level = parent._level,
      sinks = parent.sinks,
      _parent = parent;

  final Logger? _parent;

  /// Where lines go. Add or remove sinks at any time.
  final List<LogSink> sinks;

  /// The tag added to every line of this logger.
  final String? tag;

  LogLevel _level;

  /// Lines below this level are dropped at the cost of one comparison.
  LogLevel get level => _parent?.level ?? _level;
  set level(LogLevel value) {
    if (_parent != null) {
      _parent.level = value;
      return;
    }
    _level = value;
    if (identical(this, Lucia._logger)) _updateReporting();
  }

  /// This logger with [tag] on every line; shares level and sinks.
  Logger tagged(String tag) => Logger._tagged(_parent ?? this, tag);

  /// Whether a line at [level] would be written.
  @pragma('vm:prefer-inline')
  bool enabled(LogLevel level) => level.index >= this.level.index;

  /// Writes a line at [level]. With [Lucia.redact] set, [message] and the
  /// strings in [data] are redacted once, here, before any sink, crash
  /// breadcrumb or crash report sees them.
  void log(
    LogLevel level,
    Object? message, {
    String? tag,
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) {
    if (!enabled(level) || level == LogLevel.off) return;
    final text = message is String Function() ? message() : '$message';
    final redact = Lucia.redact;
    _write(
      LogRecord(
        level,
        redact == null ? text : redact(text),
        tag: tag ?? this.tag,
        data: redact == null ? data : _redactMap(data),
        error: error,
        stackTrace: stackTrace,
      ),
    );
  }

  void _write(LogRecord record) {
    // A copy: a sink may add or remove sinks while it writes.
    for (final sink in List.of(sinks)) {
      try {
        sink.write(record);
      } catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
    final crashes = Lucia._crashes;
    if (crashes != null) {
      Lucia.breadcrumbs._addRecord(record, crashes);
      if (record.level == LogLevel.fatal && !_recordingFatal) {
        _guardService(
          () => crashes.record(
            record.error ?? record.message,
            record.stackTrace ?? StackTrace.current,
            fatal: true,
            reason: record.message,
            context: {
              if (record.tag != null) 'tag': record.tag,
              ...?record.data,
            },
          ),
        );
      }
    }
  }

  /// `trace` line. [message] may be a `String Function()`, built only
  /// when the line is written.
  void t(Object? message, {Map<String, Object?>? data}) =>
      log(LogLevel.trace, message, data: data);

  /// `debug` line.
  void d(Object? message, {Map<String, Object?>? data}) =>
      log(LogLevel.debug, message, data: data);

  /// `info` line.
  void i(Object? message, {Map<String, Object?>? data}) =>
      log(LogLevel.info, message, data: data);

  /// `warn` line.
  void w(Object? message, {Map<String, Object?>? data, Object? error}) =>
      log(LogLevel.warn, message, data: data, error: error);

  /// `error` line.
  void e(
    Object? message, {
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.error,
    message,
    data: data,
    error: error,
    stackTrace: stackTrace,
  );

  /// `fatal` line; also recorded as a fatal crash when crash reporting is
  /// set (FR-48).
  void f(
    Object? message, {
    Map<String, Object?>? data,
    Object? error,
    StackTrace? stackTrace,
  }) => log(
    LogLevel.fatal,
    message,
    data: data,
    error: error,
    stackTrace: stackTrace,
  );

  /// Flushes every sink.
  Future<void> flush() =>
      Future.wait([for (final s in List.of(sinks)) s.flush()]);

  /// The logger [Lucia.env] gives by default (FR-45, FR-46): development
  /// prints `info` and up (info, warnings, errors); staging prints `info`
  /// and up and keeps the last lines in memory; production keeps `warn`
  /// and up for crash breadcrumbs and prints nothing. To see every store
  /// change (`trace`), ask for it:
  /// `Lucia.logger = Logger(level: LogLevel.trace, sinks: [ConsoleSink()])`.
  static Logger forEnv(LuciaEnv env) => Logger(
    level: defaultLevel(env),
    sinks: switch (env) {
      LuciaEnv.development => [ConsoleSink()],
      LuciaEnv.staging => [ConsoleSink(), MemorySink()],
      LuciaEnv.production => [],
    },
  );

  /// Whether development's default logger stays at its quiet `info`
  /// level (the default). Set to false, before the logger is first used
  /// (or then call `Lucia.resetServices()`), to make it print every store
  /// change (`trace`): useful in a test that checks those lines.
  static bool quietInTests = true;

  /// The level of [forEnv]'s logger: `info` (development and staging) or
  /// `warn` (production). With [quietInTests] set to false, development
  /// uses `trace`.
  static LogLevel defaultLevel(LuciaEnv env) => switch (env) {
    LuciaEnv.development => quietInTests ? LogLevel.info : LogLevel.trace,
    LuciaEnv.staging => LogLevel.info,
    LuciaEnv.production => LogLevel.warn,
  };
}

/// Analytics, whatever the vendor (FR-47). Override what you use.
abstract class Analytics {
  /// Const constructor for subclasses.
  const Analytics();

  /// Analytics made of functions: no class needed. Calls without a
  /// function do nothing.
  ///
  /// ```dart
  /// Lucia.analytics = Analytics.callback(event: (name, params) {});
  /// ```
  const factory Analytics.callback({
    void Function(String name, Map<String, Object?> params)? event,
    void Function(String name)? screen,
    void Function(String? id, Map<String, Object?> properties)? user,
    void Function()? reset,
  }) = _CallbackAnalytics;

  /// A named event with parameters.
  void event(String name, [Map<String, Object?> params = const {}]) {}

  /// A screen view.
  void screen(String name) {}

  /// The signed-in user (null on sign-out) and user properties.
  void user(String? id, [Map<String, Object?> properties = const {}]) {}

  /// Forgets the user and starts fresh (sign-out).
  void reset() {}
}

final class _CallbackAnalytics extends Analytics {
  const _CallbackAnalytics({
    void Function(String name, Map<String, Object?> params)? event,
    void Function(String name)? screen,
    void Function(String? id, Map<String, Object?> properties)? user,
    void Function()? reset,
  }) : _event = event,
       _screen = screen,
       _user = user,
       _reset = reset;

  final void Function(String name, Map<String, Object?> params)? _event;
  final void Function(String name)? _screen;
  final void Function(String? id, Map<String, Object?> properties)? _user;
  final void Function()? _reset;

  @override
  void event(String name, [Map<String, Object?> params = const {}]) =>
      _event?.call(name, params);

  @override
  void screen(String name) => _screen?.call(name);

  @override
  void user(String? id, [Map<String, Object?> properties = const {}]) =>
      _user?.call(id, properties);

  @override
  void reset() => _reset?.call();
}

/// Sends every call to each of [targets] (FR-47).
final class MultiAnalytics extends Analytics {
  /// Creates an analytics fan-out.
  MultiAnalytics(Iterable<Analytics> targets)
    : targets = List.unmodifiable(targets);

  /// The vendors called, in order.
  final List<Analytics> targets;

  @override
  void event(String name, [Map<String, Object?> params = const {}]) {
    for (final t in targets) {
      _guardService(() => t.event(name, params));
    }
  }

  @override
  void screen(String name) {
    for (final t in targets) {
      _guardService(() => t.screen(name));
    }
  }

  @override
  void user(String? id, [Map<String, Object?> properties = const {}]) {
    for (final t in targets) {
      _guardService(() => t.user(id, properties));
    }
  }

  @override
  void reset() {
    for (final t in targets) {
      _guardService(t.reset);
    }
  }
}

/// One error handed to [CrashReporter.callback]: what [CrashReporter.record]
/// receives, plus the [breadcrumbs] that led to it.
final class CrashReport {
  /// Creates a report.
  const CrashReport({
    required this.error,
    required this.stackTrace,
    required this.fatal,
    required this.reason,
    required this.context,
  });

  /// The error.
  final Object error;

  /// Where it happened.
  final StackTrace stackTrace;

  /// Whether the app cannot go on (an uncaught error, a `fatal` line).
  final bool fatal;

  /// Why, in words (already redacted), or null.
  final String? reason;

  /// Keys such as store, method, path (already redacted).
  final Map<String, Object?> context;

  /// What happened before, oldest first: [Lucia.breadcrumbs] right now.
  List<LogRecord> get breadcrumbs => Lucia.breadcrumbs.records;
}

/// Crash reporting, whatever the vendor (FR-48). Override what you use.
///
/// Breadcrumbs (written log lines and, while `trace` is off, the names of
/// store changes) are kept by Lucia in [Lucia.breadcrumbs] and formatted
/// only when read: read them in [record]. A vendor that keeps its own
/// breadcrumb trail (for native crashes) can set [liveBreadcrumbs] to get
/// each one in [breadcrumb] as it happens.
abstract class CrashReporter {
  /// Const constructor for subclasses.
  const CrashReporter();

  /// A crash reporter made of functions: no class needed, also for a
  /// vendor adapter.
  ///
  /// ```dart
  /// Lucia.crashes = CrashReporter.callback(
  ///   (r) => print('${r.reason}: ${r.breadcrumbs.length} crumbs'),
  /// );
  /// ```
  ///
  /// With [breadcrumb], [liveBreadcrumbs] is on and each breadcrumb is
  /// passed to it as text when it happens, for a vendor that keeps its own
  /// trail (for native crashes); [user] gets the signed-in user.
  const factory CrashReporter.callback(
    void Function(CrashReport report) record, {
    void Function(String line)? breadcrumb,
    void Function(String? id)? user,
  }) = _CallbackCrashes;

  /// An error. [context] carries keys such as store, method, path. With
  /// [Lucia.redact] set, [reason] and [context] are already redacted.
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {}

  /// Whether Lucia calls [breadcrumb] for every breadcrumb as it happens.
  /// Off by default: then a breadcrumb costs no formatting until a crash
  /// report reads [Lucia.breadcrumbs]. Turn it on for a vendor that must
  /// hold breadcrumbs itself (for example to attach them to native
  /// crashes).
  bool get liveBreadcrumbs => false;

  /// A line of what happened before a crash, already redacted. Called only
  /// when [liveBreadcrumbs] is true.
  void breadcrumb(String line) {}

  /// The signed-in user, or null.
  void user(String? id) {}
}

final class _CallbackCrashes extends CrashReporter {
  const _CallbackCrashes(
    this._record, {
    void Function(String line)? breadcrumb,
    void Function(String? id)? user,
  }) : _breadcrumb = breadcrumb,
       _user = user;

  final void Function(CrashReport report) _record;
  final void Function(String line)? _breadcrumb;
  final void Function(String? id)? _user;

  @override
  bool get liveBreadcrumbs => _breadcrumb != null;

  @override
  void breadcrumb(String line) => _breadcrumb?.call(line);

  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) => _record(
    CrashReport(
      error: error,
      stackTrace: stackTrace,
      fatal: fatal,
      reason: reason,
      context: context,
    ),
  );

  @override
  void user(String? id) => _user?.call(id);
}

/// Sends every call to each of [targets] (FR-48). [liveBreadcrumbs] is on
/// when any target wants them; [breadcrumb] goes to those targets only.
final class MultiCrashReporter extends CrashReporter {
  /// Creates a crash-reporting fan-out.
  MultiCrashReporter(Iterable<CrashReporter> targets)
    : targets = List.unmodifiable(targets);

  /// The vendors called, in order.
  final List<CrashReporter> targets;

  @override
  void record(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {
    for (final t in targets) {
      _guardService(
        () => t.record(
          error,
          stackTrace,
          fatal: fatal,
          reason: reason,
          context: context,
        ),
      );
    }
  }

  @override
  bool get liveBreadcrumbs => targets.any((t) => t.liveBreadcrumbs);

  @override
  void breadcrumb(String line) {
    for (final t in targets) {
      if (t.liveBreadcrumbs) _guardService(() => t.breadcrumb(line));
    }
  }

  @override
  void user(String? id) {
    for (final t in targets) {
      _guardService(() => t.user(id));
    }
  }
}

/// What happened before a crash (FR-48): the last [limit] log lines that
/// were written and, while `trace` is off, the names of store changes.
/// Kept only while [Lucia.crashes] is set. Set your own with
/// `Lucia.breadcrumbs = Breadcrumbs(limit: 50)`.
///
/// Entries are kept as they are (a written line is the same [LogRecord]
/// the sinks got, already redacted; a store change is its store and
/// action name), and turned into text only when [records] or [dump] is
/// read, normally once, by a crash report.
final class Breadcrumbs {
  /// Keeps the last [limit] breadcrumbs. With [stateChanges] false, store
  /// changes are not kept unless `trace` lines are written for them.
  Breadcrumbs({this.limit = 100, this.stateChanges = true})
    : _ring = List<Object?>.filled(limit < 1 ? 1 : limit, null) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit', 'must be >= 1');
  }

  /// The most breadcrumbs kept; older ones are dropped.
  final int limit;

  /// Whether store changes filtered out of the log are kept by name.
  final bool stateChanges;

  final List<Object?> _ring;
  int _next = 0;
  int _length = 0;

  /// How many breadcrumbs are kept.
  int get length => _length;

  /// The kept breadcrumbs, oldest first. A store change reads as a
  /// `trace` record tagged with the store type: `add: changed`.
  List<LogRecord> get records {
    final start = _length < limit ? 0 : _next;
    return [
      for (var i = 0; i < _length; i++) _asRecord(_ring[(start + i) % limit]!),
    ];
  }

  /// The kept breadcrumbs as text, one per line.
  String dump() => records.join('\n');

  /// Forgets every breadcrumb.
  void clear() {
    _ring.fillRange(0, _ring.length, null);
    _next = 0;
    _length = 0;
  }

  void _add(Object entry) {
    _ring[_next] = entry;
    _next = _next + 1 == limit ? 0 : _next + 1;
    if (_length < limit) _length++;
  }

  void _addRecord(LogRecord record, CrashReporter crashes) {
    _add(record);
    if (crashes.liveBreadcrumbs) {
      _guardService(() => crashes.breadcrumb('$record'));
    }
  }

  static LogRecord _asRecord(Object entry) => switch (entry) {
    final LogRecord record => record,
    final _StateCrumb crumb => LogRecord(
      LogLevel.trace,
      '${crumb.method}: changed',
      tag: '${luciaShownType(crumb.store)}',
      time: crumb.time,
    ),
    _ => throw StateError('unknown breadcrumb $entry'),
  };
}

/// A store change kept as a breadcrumb: no text until it is read.
final class _StateCrumb {
  _StateCrumb(this.store, this.method) : time = DateTime.now();
  final Object store;
  final String method;
  final DateTime time;
}

/// True while [Lucia.recordError] logs: it records the error itself.
bool _recordingFatal = false;

/// A broken vendor adapter must never break the app.
void _guardService(void Function() call) {
  try {
    call();
  } catch (error, stackTrace) {
    Zone.current.handleUncaughtError(error, stackTrace);
  }
}

/// A store error, sent to the log and crash reporting (FR-46, FR-48).
/// An error that says whether it is a bug (FR-48). When [isBug] is false
/// (the network is down, the server refused a wrong password), a failed
/// store method logs a warning and sends nothing to crash reporting.
/// `NetError` from lucia_net implements it.
abstract interface class ReportableError {
  /// Whether this error points at a bug worth a crash report.
  bool get isBug;
}

void _serviceError(
  Readable<Object?>? store,
  String method,
  Object error,
  StackTrace stackTrace,
) {
  // An error from `Lucia.action` outside a store is tagged `action`.
  final type = store == null ? 'action' : luciaShownType(store).toString();
  final bug = error is! ReportableError || error.isBug;
  Lucia._coreLogger?.log(
    bug ? LogLevel.error : LogLevel.warn,
    '$method failed',
    tag: type,
    error: error,
    stackTrace: bug ? stackTrace : null,
  );
  final crashes = Lucia.crashes;
  if (crashes != null && bug) {
    _guardService(
      () => crashes.record(
        error,
        stackTrace,
        reason: _redactText('$type.$method failed'),
        context: {'store': type, 'method': method},
      ),
    );
  }
}

/// A store change as a `trace` line (FR-46): `add: [] -> [apple]`. Each
/// state is turned into text (and passed through [Lucia.redact]) once: the
/// text of a change's next state is kept and reused as the previous state
/// of that store's following change.
void _serviceTransition(
  Object store,
  String method,
  Object? previous,
  Object? next,
) {
  final logger = Lucia._coreLogger;
  if (logger == null || !logger.enabled(LogLevel.trace)) return;
  final redact = Lucia.redact;
  final String before;
  if (identical(store, _lastStore) &&
      identical(previous, _lastState) &&
      identical(redact, _lastRedact)) {
    before = _lastText!;
  } else {
    final text = _brief(previous);
    before = redact == null ? text : _redactState(text, redact);
  }
  final text = _brief(next);
  final after = redact == null ? text : _redactState(text, redact);
  _lastStore = store;
  _lastState = next;
  _lastText = after;
  _lastRedact = redact;
  logger._write(
    LogRecord(
      LogLevel.trace,
      '$method: $before -> $after',
      tag: _typeName(store),
    ),
  );
}

/// Store-change texts already passed through [Lucia.redact], by text: a
/// store that keeps coming back to the same states (a list emptied and
/// filled again, a flag turned on and off) redacts each distinct text
/// once, not on every change. A small fixed table (one slot per text hash);
/// forgotten when [Lucia.redact] is replaced by another function.
const int _redactSlots = 64;
final List<String?> _redactIn = List<String?>.filled(_redactSlots, null);
final List<String?> _redactOut = List<String?>.filled(_redactSlots, null);
String Function(String)? _redactBy;

String _redactState(String text, String Function(String) redact) {
  if (!identical(redact, _redactBy)) {
    _redactIn.fillRange(0, _redactSlots, null);
    _redactOut.fillRange(0, _redactSlots, null);
    _redactBy = redact;
  }
  final slot = text.hashCode & (_redactSlots - 1);
  if (_redactIn[slot] == text) return _redactOut[slot]!;
  final out = redact(text);
  _redactIn[slot] = text;
  _redactOut[slot] = out;
  return out;
}

/// How many items of a collection and characters of text a store-change
/// line shows: the cost of a line stays the same however big the state.
const int _briefItems = 20;
const int _briefChars = 200;

/// [value] as text for a store-change line, cut short when long:
/// `[0, 1, 2, … +997 more]`. Only the shown items are turned into text.
String _brief(Object? value) {
  // The common states first, one type test each: a list, then a set or a
  // map. The cut-short forms are built only for long collections.
  final String text;
  if (value is List) {
    text = value.length <= _briefItems
        ? '$value'
        : _briefMany(value, '[', ']', ' +${value.length - _briefItems} more');
  } else if (value is Set) {
    text = value.length <= _briefItems
        ? '$value'
        : _briefMany(value, '{', '}', ' +${value.length - _briefItems} more');
  } else if (value is Map) {
    if (value.length <= _briefItems) {
      text = '$value';
    } else {
      final shown = value.entries
          .take(_briefItems)
          .map((e) => '${e.key}: ${e.value}')
          .join(', ');
      text = '{$shown, … +${value.length - _briefItems} more}';
    }
  } else if (value is Iterable) {
    text = value.take(_briefItems + 1).length <= _briefItems
        ? '$value'
        : _briefMany(value, '(', ')', ' more');
  } else {
    text = '$value';
  }
  return text.length <= _briefChars
      ? text
      : '${text.substring(0, _briefChars)}… (${text.length} chars)';
}

/// The first [_briefItems] items of [items] as text: `[0, 1, … +97 more]`.
String _briefMany(
  Iterable<Object?> items,
  String open,
  String close,
  String more,
) => '$open${items.take(_briefItems).join(', ')}, …$more$close';

// The last store-change line's store, next state and its (redacted) text.
Object? _lastStore;
Object? _lastState;
String? _lastText;
String Function(String)? _lastRedact;

/// Drops the kept line of a disposed store, so nothing keeps it alive.
void _forgetLastLine() {
  _namedStore = null;
  _lastStore = null;
  _lastState = null;
  _lastText = null;
}

/// A store change filtered out of the log, kept as a crash breadcrumb
/// (FR-48): no text, no transition.
void _serviceCrumb(Object store, String method) {
  final crashes = Lucia._crashes;
  if (crashes == null) return;
  final crumbs = Lucia.breadcrumbs;
  if (!crumbs.stateChanges) return;
  crumbs._add(_StateCrumb(store, method));
  if (crashes.liveBreadcrumbs) {
    _guardService(() => crashes.breadcrumb('${luciaShownType(store)}.$method'));
  }
}

/// Store type names, read once per type: `Type.toString` builds a new
/// string on every call.
final Map<Type, String> _typeNames = {};

// The store whose type name was read last, and that name: a burst of
// changes to one store skips the map (a generic type's `Type` is slow to
// hash).
Object? _namedStore;
String _namedType = '';

String _typeName(Object store) {
  if (identical(store, _namedStore)) return _namedType;
  final type = luciaShownType(store);
  final name = _typeNames[type] ??= type.toString();
  _namedStore = store;
  _namedType = name;
  return name;
}
