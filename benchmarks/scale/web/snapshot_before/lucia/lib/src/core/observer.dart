part of '../core.dart';

/// One recorded change of a store (FR-03).
final class Transition<T> {
  /// Creates a transition record.
  const Transition({
    required this.store,
    required this.method,
    required this.previous,
    required this.next,
    required this.time,
    this.data,
  });

  /// The store that changed.
  final Readable<T> store;

  /// Name of the store method that caused the change: the name given to
  /// `action` (FR-71), else captured from the stack trace (on the Dart VM
  /// and in dartdevc, dart2js and dart2wasm web builds). `<unknown>` when it
  /// cannot be read: outside a store method, in minified release web builds
  /// and obfuscated builds, and in JS web builds after an `await` in the
  /// store's own async method (name those with `action`, or run them as a
  /// task). `<off>` when capturing is off (release builds).
  final String method;

  /// The data given to the `action` that made this change (FR-71), or null.
  final Object? data;

  /// State before the change.
  final T previous;

  /// State after the change.
  final T next;

  /// When the change happened.
  final DateTime time;

  /// `CartStore.add(data): previous -> next`, through [Lucia.redact] when
  /// set.
  @override
  String toString() => _redactText(
    '${store.runtimeType}.$method${data == null ? '' : '($data)'}: '
    '$previous -> $next',
  );
}

/// Receives every transition and error of every store (FR-14).
abstract class LuciaObserver {
  /// Const constructor for subclasses.
  const LuciaObserver();

  /// Called when a store is created (FR-40), before its constructor body
  /// runs.
  void onCreate(Readable<Object?> store) {}

  /// Called after every state change.
  void onTransition(Transition<Object?> transition) {}

  /// Called when a store is disposed (FR-40).
  void onDispose(Readable<Object?> store) {}

  /// Called when a store method fails.
  void onError(
    Readable<Object?> store,
    String method,
    Object error,
    StackTrace stackTrace,
  ) {}
}

/// Forwards every call to each of [observers], in order (FR-40).
///
/// ```dart
/// Lucia.observer = MultiObserver([Logger(), CrashReporter()]);
/// ```
final class MultiObserver extends LuciaObserver {
  /// Creates an observer that forwards to [observers].
  MultiObserver(Iterable<LuciaObserver> observers)
    : observers = List.unmodifiable(observers);

  /// The observers called, in order.
  final List<LuciaObserver> observers;

  void _each(void Function(LuciaObserver observer) call) {
    for (final observer in observers) {
      try {
        call(observer);
      } catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }

  @override
  void onCreate(Readable<Object?> store) => _each((o) => o.onCreate(store));

  @override
  void onTransition(Transition<Object?> transition) =>
      _each((o) => o.onTransition(transition));

  @override
  void onDispose(Readable<Object?> store) => _each((o) => o.onDispose(store));

  @override
  void onError(
    Readable<Object?> store,
    String method,
    Object error,
    StackTrace stackTrace,
  ) => _each((o) => o.onError(store, method, error, stackTrace));
}

/// Whether state may change outside an `action` (FR-75). Set with
/// [Lucia.actionRule].
enum ActionRule {
  /// Changes anywhere are fine (the default).
  optional,

  /// A change outside an action logs one warning per store type and method.
  warn,

  /// A change outside an action throws a [StateError] in debug and profile
  /// builds; release builds log the warning instead of crashing users.
  required,
}

/// Global Lucia settings.
abstract final class Lucia {
  /// Whether every state change must happen inside an action (FR-75):
  /// [ActionRule.optional] (default), [ActionRule.warn] or
  /// [ActionRule.required]. Undo/redo, persistence restore, time travel
  /// and a store's own `effect` bodies are always allowed.
  static ActionRule get actionRule => _actionRule;
  static set actionRule(ActionRule value) {
    _actionRule = value;
    _warnedOutside.clear();
    _refreshSlowSet();
  }

  static ActionRule _actionRule = ActionRule.optional;

  /// The app's current language tag (`'en'`, `'pt_BR'`), as a cell: a
  /// `Watch` that reads a `Translations` rebuilds when it changes. Made on
  /// first use, so an app without translations pays nothing.
  ///
  /// ```dart
  /// Lucia.locale.value = 'hi';
  /// ```
  static final Cell<String> locale = Cell('en', label: 'locale');

  /// Runs [body] as the action [name] with optional [data] (FR-71, FR-75):
  /// the public form of `Store.action`, for `Cell`s and code outside
  /// stores. Every change inside it, also after `await`, is reported with
  /// [name] and [data].
  ///
  /// ```dart
  /// Lucia.action('pick', () => selected.set(id), data: id);
  /// ```
  ///
  /// An error thrown by [body], or by the `Future` it returns, is reported
  /// under [name] to the log and crash reporting (and to the observer when
  /// run through `Store.action`), then rethrown. An error already reported
  /// on its way out (by `update`, `load` or a task) is not reported twice.
  static R action<R>(String name, R Function() body, {Object? data}) =>
      _runAction(name, body, data, null);

  /// Completes the first time [condition] reads true: at once if it
  /// already does, otherwise after the change that makes it true. The
  /// stores and derived values it reads are watched until then. With
  /// [timeout], fails with a `TimeoutException` if it is still false
  /// after that; if [condition] throws, fails with that error. For one
  /// store, `store.until((state) => ...)` is shorter.
  ///
  /// ```dart
  /// await Lucia.until(() => auth.state != null && config.state.hasData);
  /// ```
  static Future<void> until(bool Function() condition, {Duration? timeout}) =>
      _until(condition, timeout: timeout);

  /// The app-wide observer, or null for none. Method names are only captured
  /// while an observer or a [log] is set, so leaving both null costs nothing.
  static LuciaObserver? get observer => _observer;
  static set observer(LuciaObserver? value) {
    _observer = value;
    _updateReporting();
  }

  static LuciaObserver? _observer;

  /// Adds [observer] next to [Lucia.observer]: tools such as the in-app
  /// log view listen this way without replacing the app's own observer.
  /// Called after [Lucia.observer], in the order added.
  static void addObserver(LuciaObserver observer) {
    _extraObservers = [..._extraObservers, observer];
    _updateReporting();
  }

  /// Removes an observer added with [addObserver].
  static void removeObserver(LuciaObserver observer) {
    _extraObservers = [
      for (final o in _extraObservers)
        if (!identical(o, observer)) o,
    ];
    _updateReporting();
  }

  static List<LuciaObserver> _extraObservers = const [];

  /// Records every transition for inspection, export and time travel
  /// (FR-32), or null for none (the default).
  ///
  /// ```dart
  /// Lucia.log = TransitionLog(limit: 500);
  /// ```
  static TransitionLog? get log => _log;
  static set log(TransitionLog? value) {
    final old = _log;
    if (identical(old, value)) return;
    if (old != null && old.isTraveling) old.resume();
    _log = value;
    _updateReporting();
  }

  static TransitionLog? _log;

  /// Whether transitions carry the calling method's name (FR-30). Reading
  /// it costs a stack trace per change, so it defaults to on in debug
  /// builds and off in profile and release builds, where names read
  /// `<off>` (profile builds measure release performance).
  static bool captureMethodNames = !_isProduct && !_isProfile;

  /// Where the app runs (FR-45). Setting it applies that environment's
  /// defaults to every service setting you have not set yourself: the
  /// logger (unless you assigned [logger]) and [analyticsEnabled] (unless
  /// you assigned it). Settings you made are kept; [resetServices] drops
  /// them. Set it first: changes made to the default logger (its level or
  /// sinks) are replaced with the new environment's default logger.
  static LuciaEnv get env => _env ??= LuciaEnv._fromDefines();
  static set env(LuciaEnv value) {
    _env = value;
    if (_loggerIsDefault) _logger = null;
    _updateReporting();
  }

  static LuciaEnv? _env;

  /// Puts every service setting back to the defaults of [env], as if the
  /// app had just started: the default logger, [analyticsEnabled] by env,
  /// no [analytics], no [crashes], no [redact], a fresh [breadcrumbs].
  /// [env], [observer], [log] and observers from [addObserver] are kept.
  static void resetServices() {
    _logger = null;
    _loggerIsDefault = true;
    _analyticsOn = null;
    analytics = null;
    _crashes = null;
    redact = null;
    _breadcrumbs = null;
    _updateReporting();
  }

  /// Hides personal data (FR-46, FR-48): every log line's message and the
  /// strings in its data, crash reasons and context, and analytics
  /// parameters pass through it once, before any sink, breadcrumb, crash
  /// report or analytics vendor sees them. Exported transitions
  /// ([TransitionLog.toJson], DevTools) and [Transition.toString] are
  /// redacted too; stores keep their real state.
  ///
  /// ```dart
  /// final email = RegExp(r'[\w.+-]+@[\w-]+\.[\w.]+');
  /// Lucia.redact = (text) => text.replaceAll(email, '<email>');
  /// ```
  static String Function(String text)? redact;

  /// What happened before a crash: written log lines and the names of
  /// store changes, kept while [crashes] is set (FR-48). Read it in
  /// [CrashReporter.record]; set your own to change the size.
  static Breadcrumbs get breadcrumbs => _breadcrumbs ??= Breadcrumbs();
  static set breadcrumbs(Breadcrumbs value) {
    _breadcrumbs = value;
    _updateReporting();
  }

  static Breadcrumbs? _breadcrumbs;

  /// The app-wide logger (FR-46). Defaults by [env]: development prints
  /// everything, each store change included (`trace`); staging prints
  /// `info` and up and keeps them in memory; production keeps `warn` and
  /// up as crash breadcrumbs only.
  ///
  /// ```dart
  /// Lucia.logger.i('signed in', data: {'plan': 'pro'});
  /// ```
  static Logger get logger => _logger ??= Logger.forEnv(env);
  static set logger(Logger value) {
    _logger = value;
    _loggerIsDefault = false;
    _updateReporting();
  }

  static Logger? _logger;
  static bool _loggerIsDefault = true;

  /// The app's analytics, or null (FR-47). Use [MultiAnalytics] for
  /// several vendors.
  static Analytics? analytics;

  /// Whether [track] sends events to [analytics]. Defaults to off in
  /// development (events are logged at `debug` instead), on elsewhere.
  static bool get analyticsEnabled =>
      _analyticsOn ?? env != LuciaEnv.development;
  static set analyticsEnabled(bool value) => _analyticsOn = value;
  static bool? _analyticsOn;

  /// Sends an analytics event (FR-47); logged at `debug` as well. With
  /// [redact] set, string parameters are redacted first.
  static void track(String name, [Map<String, Object?> params = const {}]) {
    final safe = redact == null ? params : _redactMap(params)!;
    logger.log(LogLevel.debug, 'event $name', tag: 'analytics', data: safe);
    final target = analytics;
    if (target != null && analyticsEnabled) {
      _guardService(() => target.event(name, safe));
    }
  }

  /// Reports a screen view (FR-49): analytics (when enabled), a crash
  /// breadcrumb, and a `debug` log line.
  static void screen(String name) {
    logger.log(LogLevel.debug, 'screen $name', tag: 'analytics');
    final target = analytics;
    if (target != null && analyticsEnabled) {
      _guardService(() => target.screen(name));
    }
    final crashReporter = crashes;
    if (crashReporter != null && !logger.enabled(LogLevel.debug)) {
      // When the debug line is written, it is already a breadcrumb.
      final text = _redactText('screen $name');
      breadcrumbs._add(LogRecord(LogLevel.debug, text, tag: 'analytics'));
      if (crashReporter.liveBreadcrumbs) {
        _guardService(() => crashReporter.breadcrumb(text));
      }
    }
  }

  /// The app's crash reporting, or null (FR-48). Store errors, network
  /// failures and `fatal` log lines are recorded; log lines and store
  /// changes become breadcrumbs. Use [MultiCrashReporter] for several.
  static CrashReporter? get crashes => _crashes;
  static set crashes(CrashReporter? value) {
    _crashes = value;
    _updateReporting();
  }

  static CrashReporter? _crashes;

  /// Records an error with crash reporting and logs it (FR-48). With
  /// [redact] set, [reason] and [context] are redacted first.
  static void recordError(
    Object error,
    StackTrace stackTrace, {
    bool fatal = false,
    String? reason,
    Map<String, Object?> context = const {},
  }) {
    if (redact != null) {
      reason = reason == null ? null : _redactText(reason);
      context = _redactMap(context)!;
    }
    // Recorded here, whatever the log level; the log line must not record
    // it a second time.
    _recordingFatal = true;
    try {
      logger.log(
        fatal ? LogLevel.fatal : LogLevel.error,
        reason ?? '$error',
        data: context.isEmpty ? null : context,
        error: error,
        stackTrace: stackTrace,
      );
    } finally {
      _recordingFatal = false;
    }
    final target = crashes;
    if (target != null) {
      _guardService(
        () => target.record(
          error,
          stackTrace,
          fatal: fatal,
          reason: reason,
          context: context,
        ),
      );
    }
  }

  /// Runs [body] in a zone whose uncaught errors go to [recordError] as
  /// fatal, with [reason] (FR-48): the zone half of `catchErrors()`.
  ///
  /// ```dart
  /// void main() => Lucia.runGuarded(() => runApp(const App()));
  /// ```
  static R? runGuarded<R>(
    R Function() body, {
    String reason = 'Uncaught error',
  }) => runZonedGuarded(
    body,
    (error, stackTrace) =>
        recordError(error, stackTrace, fatal: true, reason: reason),
  );

  /// Where `Persist` stores save their state (FR-26). Set once at startup,
  /// e.g. `Lucia.storage = await FileStorage.open(dir);`.
  static LuciaStorage? storage;
}

/// Runs an action body (FR-71) and reports what it throws under [name]:
/// to the observer when [store] is known, and to the log and crash
/// reporting.
R _runAction<R>(
  String name,
  R Function() body,
  Object? data,
  _StoreCore<Object?>? store,
) {
  final R result;
  try {
    result = runZoned(body, zoneValues: {_actionKey: _Action(name, data)});
  } catch (error, stackTrace) {
    _reportActionError(store, name, error, stackTrace);
    rethrow;
  }
  if (result is Future) {
    // catchError keeps the future's own type, so the cast holds; an error
    // is reported, then passed on unchanged to whoever awaits it.
    return result.catchError((Object error, StackTrace stackTrace) {
      _reportActionError(store, name, error, stackTrace);
      Error.throwWithStackTrace(error, stackTrace);
    }) as R;
  }
  return result;
}

void _reportActionError(
  _StoreCore<Object?>? store,
  String name,
  Object error,
  StackTrace stackTrace,
) {
  if (_wasReported(error)) return;
  _markReported(error);
  if (store != null) {
    _guardObserver(
      (observer) => observer.onError(store, name, error, stackTrace),
    );
  }
  _serviceError(store, name, error, stackTrace);
}

/// Errors already sent to the observer and services, so an error that
/// passes through several layers (update, task, action) is reported once.
final Expando<bool> _reportedErrors = Expando('lucia reported error');

/// The last reported error that cannot be an [Expando] key (a string,
/// number, bool or record thrown as an error).
Object? _lastReportedValue;

/// Whether [error] can be an [Expando] key. The check comes first because
/// a bad key throws a different error on each platform (`ArgumentError` on
/// the VM, a JS `TypeError` on the web).
bool _expandable(Object error) =>
    error is! String && error is! num && error is! bool && error is! Record;

void _markReported(Object error) {
  if (_expandable(error)) {
    _reportedErrors[error] = true;
  } else {
    _lastReportedValue = error;
  }
}

bool _wasReported(Object error) => _expandable(error)
    ? _reportedErrors[error] ?? false
    : identical(_lastReportedValue, error);

/// Whether a change must be reported at all: its states (an observer, a
/// log or `trace` logging) or only its name (a crash breadcrumb).
bool _reporting = false;

/// Whether a [Transition] object is wanted (an observer or a log is set).
bool _transitions = false;

/// Whether store changes are written as `trace` lines.
bool _servicesReporting = false;

/// Whether a change filtered out of the log is kept as a breadcrumb: only
/// its store and name, no states, no text.
bool _crumbing = false;

/// Whether any observer is set: [Lucia.observer] or [Lucia.addObserver].
bool _observing = false;

/// Whether [_updateReporting] has run once: the environment's default
/// logger may log store changes before anything was set.
bool _servicesReady = false;

/// Whether a new store must call [_storeCreated]: before the first
/// [_updateReporting], or while an observer is set. One flag keeps store
/// creation to a single test.
bool _createHook = true;

void _updateReporting() {
  _servicesReady = true;
  _servicesReporting = Lucia.logger.enabled(LogLevel.trace);
  _crumbing =
      !_servicesReporting &&
      Lucia._crashes != null &&
      Lucia.breadcrumbs.stateChanges;
  _observing = Lucia._observer != null || Lucia._extraObservers.isNotEmpty;
  _createHook = _observing;
  _transitions = _observing || Lucia._log != null;
  _reporting = _transitions || _servicesReporting;
  _refreshSlowSet();
}

void _guardObserver(void Function(LuciaObserver observer) call) {
  final observer = Lucia._observer;
  if (observer != null) {
    try {
      call(observer);
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
  for (final extra in Lucia._extraObservers) {
    try {
      call(extra);
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}
