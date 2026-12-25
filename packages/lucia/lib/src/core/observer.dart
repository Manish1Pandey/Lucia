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
    '${luciaShownType(store)}.$method${data == null ? '' : '($data)'}: '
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

  /// Called when an `action(...)` starts (FR-71), also when it then changes
  /// nothing: analytics for a "refresh" that found nothing new. [store] is
  /// null for [Lucia.action].
  void onAction(Readable<Object?>? store, String name, Object? data) {}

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
  void onAction(Readable<Object?>? store, String name, Object? data) =>
      _each((o) => o.onAction(store, name, data));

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
  static ActionRule get actionRule => _actionRule ?? ActionRule.optional;
  static set actionRule(ActionRule value) {
    _actionRule = value == ActionRule.optional ? null : value;
    _warnedOutside.clear();
    _refreshSlowSet();
  }

  /// The rule, or null for [ActionRule.optional]: in an app that never
  /// sets [actionRule] this stays null, so both compilers drop the rule
  /// checks (and the enum) from the change path.
  static ActionRule? _actionRule;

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
    _extraObservers = [...?_extraObservers, observer];
    _updateReporting();
  }

  /// Removes an observer added with [addObserver].
  static void removeObserver(LuciaObserver observer) {
    final kept = [
      for (final o in _extraObservers ?? const <LuciaObserver>[])
        if (!identical(o, observer)) o,
    ];
    _extraObservers = kept.isEmpty ? null : kept;
    _updateReporting();
  }

  /// Null while there are none, so an app that adds none links none of
  /// the observer plumbing (the compiler sees it is always null).
  static List<LuciaObserver>? _extraObservers;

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
    if (_loggerIsDefault) {
      // A lean release build has no default logger; an environment that
      // logs gets its default logger here, linked only because the app
      // sets env.
      _logger = _leanLogging && value != LuciaEnv.production
          ? Logger.forEnv(value)
          : null;
    }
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
  /// It must give the same result for the same text: the texts of store
  /// states in `trace` lines are redacted once per distinct text and the
  /// result reused. To change the rules, assign a new function.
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
  /// `info` and up; staging prints `info` and up and keeps them in memory;
  /// production keeps `warn` and up as crash breadcrumbs only. To see each
  /// store change (`trace`) in development, set
  /// `Lucia.logger = Logger(level: LogLevel.trace, sinks: [ConsoleSink()])`
  /// or set `Logger.quietInTests = false` before the logger is first used.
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

  /// The logger Lucia's own code writes to. In a lean release build (see
  /// [_leanLogging]) it is the logger the app set or read, or the default
  /// one once [crashes] is set (its lines are crash breadcrumbs), else
  /// null: the default production logger then writes nowhere, so nothing
  /// is lost, and an app that touches neither logging nor crash reporting
  /// links none of it. Elsewhere it is [logger].
  static Logger? get _coreLogger =>
      _leanLogging ? (_logger ?? _crashLogger?.call()) : logger;

  /// [_loggerForCrashes], set by the first non-null [crashes]. Null in an
  /// app that never sets [crashes]: then no code path leads from Lucia's
  /// core to [logger], and dart2js (whose type inference also follows
  /// branches it later removes, such as `_crashes != null ? logger : null`)
  /// can tell [_logger] stays null and drops the logging stack.
  static Logger? Function()? _crashLogger;

  static Logger? _loggerForCrashes() => _crashes != null ? logger : null;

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
    _coreLogger?.log(
      LogLevel.debug,
      'event $name',
      tag: 'analytics',
      data: safe,
    );
    final target = analytics;
    if (target != null && analyticsEnabled) {
      _guardService(() => target.event(name, safe));
    }
  }

  /// Reports a screen view (FR-49): analytics (when enabled), a crash
  /// breadcrumb, and a `debug` log line.
  static void screen(String name) {
    _coreLogger?.log(LogLevel.debug, 'screen $name', tag: 'analytics');
    final target = analytics;
    if (target != null && analyticsEnabled) {
      _guardService(() => target.screen(name));
    }
    final crashReporter = crashes;
    if (crashReporter != null &&
        !(_coreLogger?.enabled(LogLevel.debug) ?? false)) {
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
    if (value != null) _crashLogger ??= _loggerForCrashes;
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
      _coreLogger?.log(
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

  /// Where `Persist` stores, `PersistedCell` and persisted collection cells
  /// save their state (FR-26). Set it at startup, before the first saved
  /// value is read, to choose the storage yourself:
  /// `Lucia.storage = await openStorage();`.
  ///
  /// Left unset, Lucia picks one when a saved value is first read:
  ///
  /// * inside a test (`test`, `testWidgets`, `storeTest`, ... and anywhere
  ///   under `flutter test`): an in-memory storage, a fresh one for each
  ///   test, so tests need no storage setup and never touch files;
  /// * in an app: the storage `openStorage()` gives (a file in the app's
  ///   own data folder; `localStorage` on the web), opened at that moment.
  ///   It then stays set here.
  ///
  /// Setting a different storage after Lucia picked one for an app throws
  /// a [StateError]: saved values would be split over two storages. Set it
  /// before the first saved value is read (the top of `main`), or not at
  /// all.
  static LuciaStorage? get storage => _storage;
  static set storage(LuciaStorage? value) {
    if (_storagePicked && value != null && !identical(value, _storage)) {
      throw StateError(
        'Lucia.storage was set after a saved value had already been read '
        'from the default storage Lucia opened. Set it at the top of '
        'main(), before runApp(), or leave it unset to keep the default.',
      );
    }
    _storagePicked = false;
    _storage = value;
  }

  static LuciaStorage? _storage;

  /// Whether [_storage] is the default storage Lucia opened for an app.
  static bool _storagePicked = false;

  /// Deletes everything saved in [storage]: the saved state of every
  /// `Persist` store, `PersistedCell` and persisted collection cell (for a
  /// log-out). States now in memory are kept, and saved again at their next
  /// change. With no [storage] set, it clears the default one (see
  /// [storage]). Throws an [UnsupportedError] when the storage cannot clear (see
  /// [ClearableStorage]); `MemoryStorage`, `FileStorage`, `WebStorage`,
  /// `IndexedDbStorage` and `CipherStorage` over those can.
  static Future<void> clearPersisted() {
    final current = _currentStorage();
    if (current == null) return Future<void>.value();
    // A storage that cannot clear fails without deleting anything: the
    // saves still scheduled are kept.
    if (current is! ClearableStorage) return current.clear();
    final cleared = current.clear();
    // Saves still scheduled for changes made before this call are dropped,
    // and put back when the clear fails (say a CipherStorage over a storage
    // that cannot clear).
    final clear = _dropSavesForClear();
    return cleared.then<void>(
      (_) => clear.succeeded(),
      onError: (Object error, StackTrace stackTrace) {
        clear.failed();
        return Future<void>.error(error, stackTrace);
      },
    );
  }

  /// Adds [interceptor], called before every whole-state change (`set`,
  /// `update`, loads) of every store: it returns the state to take, so it
  /// can rewrite a change or block it (return `previous`). Returns a
  /// [Disposable] that removes it. While none is added, stores pay nothing.
  ///
  /// ```dart
  /// Lucia.addInterceptor((store, previous, next) =>
  ///     store is CounterStore && (next as int) < 0 ? previous : next);
  /// ```
  ///
  /// In-place changes of `ListCell`, `SetCell` and `MapCell` are not
  /// intercepted; undo / redo and time travel neither.
  static Disposable addInterceptor(LuciaInterceptor interceptor) =>
      _addInterceptor(interceptor);

  /// Removes an interceptor added with [addInterceptor].
  static void removeInterceptor(LuciaInterceptor interceptor) =>
      _removeInterceptor(interceptor);

  /// How a store's async `action(...)` calls with the same name run while
  /// one is still running, app-wide (BLoC `Bloc.transformer`):
  /// [Concurrency.concurrent] (default), [Concurrency.sequential],
  /// [Concurrency.droppable] or [Concurrency.restartable]. Applies to
  /// `action` bodies that return a `Future`; the task helpers
  /// (`droppable`, `restartable`, ...) keep their own rule.
  static Concurrency get defaultConcurrency => _defaultConcurrency;
  static set defaultConcurrency(Concurrency value) =>
      _defaultConcurrency = value;
}

/// The zone an action body runs in: it carries the action's name and data
/// to every change made inside it, also after `await`. Forking a zone costs
/// about 100 ns, several times the rest of a store change, so the zones of
/// actions without data are kept by name and reused (a few ns). A reused
/// zone behaves exactly like a new one: it has no handlers, only the value.
/// Zones are kept for one parent zone at a time, and only for a parent
/// that belongs to no task run or action: a kept zone keeps its parent
/// alive, and a cancelled run must be garbage collected to stop counting.
/// At most [_actionZonesMax] names are kept, so names built at run time
/// cannot grow the table without bound.
Zone? _actionZonesParent;
final _actionZones = <String, Zone>{};
const _actionZonesMax = 64;

/// The last kept zones looked up, name and zone in turn, scanned by
/// identity before [_actionZones] is: action names are nearly always
/// string literals, the same object on every call.
final List<Object?> _recentActionZones = List<Object?>.filled(16, null);
int _recentActionNext = 0;

Zone _actionZone(String name, Object? data) {
  final parent = Zone.current;
  if (data == null) {
    if (identical(parent, _actionZonesParent)) {
      final recent = _recentActionZones;
      for (var i = 0; i < 16; i += 2) {
        if (identical(recent[i], name)) return recent[i + 1]! as Zone;
      }
      return _keptActionZone(parent, name);
    }
    if (parent[_runKey] == null && parent[_actionKey] == null) {
      _actionZonesParent = parent;
      _forgetActionZones();
      return _keptActionZone(parent, name);
    }
  }
  return parent.fork(zoneValues: {_actionKey: _Action(name, data)});
}

Zone _keptActionZone(Zone parent, String name) {
  var zone = _actionZones[name];
  if (zone == null) {
    if (_actionZones.length >= _actionZonesMax) _forgetActionZones();
    zone = _actionZones[name] = parent.fork(
      zoneValues: {_actionKey: _Action(name, null)},
    );
  }
  final i = _recentActionNext;
  _recentActionZones[i] = name;
  _recentActionZones[i + 1] = zone;
  _recentActionNext = (i + 2) & 15;
  return zone;
}

void _forgetActionZones() {
  _actionZones.clear();
  _recentActionZones.fillRange(0, 16, null);
  _recentActionNext = 0;
}

/// Runs an action body (FR-71) and reports what it throws under [name]:
/// to the observer when [store] is known, and to the log and crash
/// reporting.
R _runAction<R>(
  String name,
  R Function() body,
  Object? data,
  _StoreCore<Object?>? store, [
  Concurrency? concurrency,
]) {
  final mode = concurrency ?? _defaultConcurrency;
  if (_observing) _observeAction(store, name, data);
  final R result;
  try {
    result =
        store != null &&
            mode != Concurrency.concurrent &&
            body is Future<Object?> Function()
        ? _laneActionIn(store, name, data, body, mode)
        : _actionZone(name, data).run(body);
  } catch (error, stackTrace) {
    _reportActionError(store, name, error, stackTrace);
    rethrow;
  }
  if (result is Future) return _reportActionFuture(result, store, name) as R;
  return result;
}

// The closures of [_runAction] live in these helpers: a variable that a
// closure captures is copied into a context object allocated on every call
// of the function that declares it, also when the closure is never made.
void _observeAction(_StoreCore<Object?>? store, String name, Object? data) =>
    _guardObserver((o) => o.onAction(store, name, data));

R _laneActionIn<R>(
  _StoreCore<Object?> store,
  String name,
  Object? data,
  R Function() body,
  Concurrency mode,
) => _laneAction(store, name, () => _actionZone(name, data).run(body), mode);

/// [future] with its error reported under [name], then passed on unchanged
/// to whoever awaits it. catchError keeps the future's own type, so the
/// caller's cast holds.
Future<Object?> _reportActionFuture(
  Future<Object?> future,
  _StoreCore<Object?>? store,
  String name,
) => future.catchError((Object error, StackTrace stackTrace) {
  _reportActionError(store, name, error, stackTrace);
  Error.throwWithStackTrace(error, stackTrace);
});

void _reportActionError(
  _StoreCore<Object?>? store,
  String name,
  Object error,
  StackTrace stackTrace,
) {
  if (_wasReported(error, stackTrace)) return;
  _markReported(error, stackTrace);
  if (store != null) {
    _guardObserver(
      (observer) => observer.onError(store, name, error, stackTrace),
    );
    if (store._bits & _hookFlag != 0 && _storeHooksUsed != null) {
      _hookError(store, name, error, stackTrace);
    }
  }
  _serviceError(store, name, error, stackTrace);
}

/// Errors already sent to the observer and services, with the stack trace
/// they were reported with, so an error that passes through several layers
/// (update, task, action) is reported once. The trace is checked too: a
/// canonical const error (`throw const Offline()`) is one shared object,
/// and each new throw of it has a new trace and is reported again.
final Expando<StackTrace> _reportedErrors = Expando('lucia reported error');

/// The last reported error that cannot be an [Expando] key (a string,
/// number, bool or record thrown as an error), with its stack trace: the
/// same value thrown again later (a canonical string or small number) is
/// a new error with a new trace, and is reported again. Passing through
/// layers (rethrow, a future's error) keeps the trace object.
Object? _lastReportedValue;
StackTrace? _lastReportedTrace;

/// Whether [error] can be an [Expando] key. The check comes first because
/// a bad key throws a different error on each platform (`ArgumentError` on
/// the VM, a JS `TypeError` on the web).
bool _expandable(Object error) =>
    error is! String && error is! num && error is! bool && error is! Record;

void _markReported(Object error, StackTrace stackTrace) {
  if (_expandable(error)) {
    _reportedErrors[error] = stackTrace;
  } else {
    _lastReportedValue = error;
    _lastReportedTrace = stackTrace;
  }
}

bool _wasReported(Object error, StackTrace stackTrace) => _expandable(error)
    ? identical(_reportedErrors[error], stackTrace)
    : identical(_lastReportedValue, error) &&
          identical(_lastReportedTrace, stackTrace);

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

/// [_observing] as null checks: both compilers can see these fields stay
/// null in an app that sets no observer (a flag written at run time they
/// cannot), so `_observing && _observerSet` drops the observer call and
/// its closure from such apps.
bool get _observerSet =>
    Lucia._observer != null || Lucia._extraObservers != null;

/// Whether anything that reports changes can exist at all: an observer,
/// a log, a logger or crash reporting. Implied by [_reporting] and
/// [_crumbing]; checked first because both compilers can see these fields
/// stay null in an app that sets none of them, and drop the reporting.
// Inlined on dart2js: called from many places, it was compiled as a
// function returning false, so the reporting behind it stayed in apps.
@pragma('dart2js:prefer-inline')
bool get _reportable =>
    Lucia._observer != null ||
    Lucia._extraObservers != null ||
    Lucia._log != null ||
    Lucia._logger != null ||
    Lucia._crashes != null;

/// Whether [_updateReporting] has run once: the environment's default
/// logger may log store changes before anything was set.
bool _servicesReady = false;

/// Whether a new store must call [_storeCreated]: before the first
/// [_updateReporting], or while an observer is set. One flag keeps store
/// creation to a single test.
bool _createHook = true;

void _updateReporting() {
  _servicesReady = true;
  _servicesReporting = Lucia._coreLogger?.enabled(LogLevel.trace) ?? false;
  _crumbing =
      !_servicesReporting &&
      Lucia._crashes != null &&
      Lucia.breadcrumbs.stateChanges;
  _observing = Lucia._observer != null || Lucia._extraObservers != null;
  _createHook = _observing;
  _transitions = _observing || Lucia._log != null;
  _reporting = _transitions || _servicesReporting;
  _refreshSlowSet();
}

void _guardObserver(void Function(LuciaObserver observer) call) {
  // Null checks rather than `_observing`: both compilers can see these
  // fields stay null in an app that sets no observer, and drop the rest.
  if (Lucia._observer == null && Lucia._extraObservers == null) return;
  final observer = Lucia._observer;
  if (observer != null) {
    try {
      call(observer);
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
  for (final extra in Lucia._extraObservers ?? const <LuciaObserver>[]) {
    try {
      call(extra);
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}
