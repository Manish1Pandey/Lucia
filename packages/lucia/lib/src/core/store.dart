part of '../core.dart';

final Object _runKey = Object();
final Object _actionKey = Object();

/// The `action` (FR-71) a change happens in: its name and data.
final class _Action {
  const _Action(this.name, this.data);
  final String name;
  final Object? data;
}

/// One execution of a task body. Once cancelled, it can no longer change
/// any store (FR-06, FR-07).
final class _Run {
  _Run(this.name, [this.trace]);
  final String? name;

  /// The call's stack when [name] was not read at call time (`_traceNow`).
  final StackTrace? trace;
  bool cancelled = false;

  /// Set when a newer call of the same task (a `restartable`, `debounced`
  /// or restartable action) cancelled this run: its result is then stale
  /// even where a cancelled run's result may otherwise still land (FR-06).
  bool superseded = false;
  List<void Function()>? _onCancel;

  void cancel() {
    if (cancelled) return;
    cancelled = true;
    final listeners = _onCancel;
    _onCancel = null;
    if (listeners != null) {
      for (final listener in listeners) {
        _guardService(listener);
      }
    }
    // Counted until no zone can run code for this run any more (it is
    // garbage collected): work it left behind, such as a timer, may still
    // call `set` after the body has finished.
    _cancelledLive++;
    _refreshSlowSet();
    _runFinalizer.attach(this, null);
  }
}

final Finalizer<Object?> _runFinalizer = Finalizer((_) {
  _cancelledLive--;
  _refreshSlowSet();
});

/// True while anything makes `set` leave its fast path: a batch is open, a
/// cancelled run may still be running, time travel is on, transitions are
/// reported, or an action rule is set. One flag instead of five keeps the
/// common change path short.
bool _slowSet = false;

void _refreshSlowSet() => _slowSet =
    _batchDepth > 0 ||
    _cancelledLive > 0 ||
    _traveling ||
    _reporting ||
    _crumbing ||
    _intercepting ||
    Lucia._actionRule != null;

/// Store type and method pairs already warned about (FR-75).
final Set<String> _warnedOutside = {};

/// The store whose undo / redo step is being applied, and its version
/// then. Only that one change is exempt from interceptors,
/// [StoreHooks.intercept] and [Lucia.actionRule]: once it lands the version
/// moves on, so changes that its listeners, observers or effects make, on
/// this store or any other, are vetted as usual.
Object? _exemptStore;
int _exemptVersion = 0;

/// How many cancelled runs may still have code running. While none do, a
/// change cannot come from a cancelled run and `set` skips the zone lookup.
int _cancelledLive = 0;

final class _TaskState {
  _Run? current;
  Future<void>? inFlight;
  Future<void> tail = Future<void>.value();
  Timer? timer;
  Completer<void>? waiting;

  /// Runs the waiting call now (`debounced`, `runTask` with a timing).
  void Function()? fire;

  /// The debounce or throttle of `runTask`.
  _Pacer? pacer;

  /// Runs started by `runTask` that have not finished.
  int live = 0;

  /// Whether [timer] is the window of `Store.throttled`, which
  /// `cancelPending` leaves open.
  bool throttle = false;

  /// Stops what waits. With [keepWindow] (`cancelPending`) a throttle's
  /// window stays open, so it still runs at most once per `wait`.
  void stop({bool keepWindow = false}) {
    if (!(keepWindow && throttle)) {
      timer?.cancel();
      timer = null;
    }
    fire = null;
    if (keepWindow) {
      pacer?.drop();
    } else {
      pacer?.cancel();
    }
    final waiter = waiting;
    waiting = null;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }
}

/// Everything a store has except `update`: shared by [Store] and
/// [MapCell], whose `update` is `Map.update` (FR-73).
abstract class _StoreCore<T> extends _Base<T> {
  /// Creates a store holding [initial], named [label] in DevTools.
  ///
  /// Inlined into every subclass constructor: a plain store then costs an
  /// allocation, two class checks the compiler can usually drop, and two
  /// flag tests. The rare work (first-store setup, observers) is out of
  /// line.
  @pragma('vm:prefer-inline')
  _StoreCore(T initial, {String? label}) : _value = initial {
    // A store mixes in Persist / Undo for its own T, so the raw type
    // checks are exact and cheaper than `is Persist<T>`.
    if (this is _OptIn) _optIn(this); // Persist, Undo, StoreHooks
    if (label != null) _labels[this] = label;
    if (!_noDevTools && _devToolsHook) _devToolsOnCreate(this);
    if (_createHook) _storeCreated(this);
  }

  T _value;

  /// A name for this store in the Lucia DevTools panel, shown instead of
  /// its type; null for none. Useful when several stores share a type
  /// (two `Cell<int>`s). Give it in the constructor
  /// (`Cell(0, label: 'count')`, `super(0, label: 'cart')`) or set it later
  /// (`ListCell<int>()..label = 'ids'`); a store class may also override
  /// this getter. Kept outside the store: a store without a label holds
  /// nothing for it.
  String? get label => _labels[this];
  set label(String? value) => _labels[this] = value;

  /// The live stores among [instances], as JSON text, for the Lucia
  /// DevTools panel (FR-33). Not for app code: the panel finds every
  /// store on the heap through the VM service (`getInstancesAsList`) and
  /// calls this through the VM service `invoke` RPC, so stores need no
  /// registry and cost no memory for DevTools. Kept in debug and profile
  /// AOT builds for `invoke`; tree-shaken from release builds.
  @pragma('vm:entry-point', !_isProduct)
  static String devToolsStores(List<Object?> instances) =>
      _devToolsStoresJson(instances);

  /// Task bookkeeping, owned effects and the cached logger: created on
  /// first use and kept in the [_Many] holder, so a plain store carries
  /// no field for them.
  _StoreExtras? get _extras {
    final link = _link;
    return link is _Many ? link.extras : null;
  }

  _StoreExtras get _more => _holder.extras ??= _StoreExtras();

  Map<Object, _TaskState> get _tasks => _more.tasks;

  // `_persistUndoUsed != null` first: it is null in an app without Persist
  // and Undo, so both compilers drop the persist / undo calls behind these.
  bool get _persists => _persistUndoUsed != null && _bits & _persistFlag != 0;
  bool get _undoable => _persistUndoUsed != null && _bits & _undoFlag != 0;

  // `Persist` overrides [peek] and [state] to restore first, so stores
  // without it read with no extra check.
  @override
  T get peek => _value;

  @override
  @pragma('vm:prefer-inline')
  T get state {
    assert(_current != null || _debugReadUntracked(this));
    _current?._read(this);
    return _value;
  }

  /// Replaces the state. Does nothing when [value] `==` the current state
  /// (FR-02), after [dispose], or from a cancelled task run.
  @pragma('vm:prefer-inline')
  @protected
  void set(T value) => _set(value, null);

  /// Runs [body] as the action [name] with optional [data] (FR-71). Every
  /// change made inside it, in this or any other store, also after `await`
  /// and in tasks it starts, is reported with method [name] and [data], in
  /// release builds too: to the observer, `TransitionLog` and crash
  /// breadcrumbs. An error thrown in [body] is reported under [name].
  ///
  /// ```dart
  /// void add(Product p) => action('add', () => set([...state, p]), data: p);
  /// ```
  ///
  /// [concurrency] sets how calls of an async [body] with the same [name]
  /// run while one is still running (default [Lucia.defaultConcurrency]):
  ///
  /// ```dart
  /// Future<void> save() => action('save', _save, concurrency: Concurrency.droppable);
  /// ```
  @protected
  R action<R>(
    String name,
    R Function() body, {
    Object? data,
    Concurrency? concurrency,
  }) => _runAction(name, body, data, this, concurrency);

  /// Disposes [resource] when this store is disposed, and returns it: for
  /// cells, mutations and other [Disposable]s a store keeps in fields, so
  /// their timers, runs and controllers end with the store. Owned
  /// resources are disposed newest first, after this store's tasks stop;
  /// given after [dispose], [resource] is disposed at once.
  ///
  /// ```dart
  /// class SearchStore extends Store<String> {
  ///   SearchStore() : super('');
  ///   late final results = own(AsyncCell<List<String>>.data(const []));
  /// }
  /// ```
  @protected
  R own<R extends Disposable>(R resource) {
    if (_disposed) {
      resource.dispose();
    } else {
      _more.owned.add(resource);
      _ownedBy[resource] = this;
    }
    return resource;
  }

  /// Runs [body] now and again whenever a store it read changes, until this
  /// store is disposed (FR-19).
  ///
  /// ```dart
  /// CartStore(this.auth) : super(const []) {
  ///   effect(() { if (auth.state == null) set(const []); });
  /// }
  /// ```
  @protected
  Effect effect(void Function() body) {
    // Under a strict action rule, the store's own reactions count as the
    // action `effect` (FR-75).
    final created = Effect(
      () => Lucia._actionRule != null && Zone.current[_actionKey] == null
          // Not through Lucia.action: an effect's error reporting must not
          // depend on the action rule.
          ? runZoned(
              body,
              zoneValues: {_actionKey: const _Action('effect', null)},
            )
          : body(),
    );
    if (_disposed) {
      created.dispose();
    } else {
      _more.owned.add(created);
    }
    return created;
  }

  /// Runs [action] the first time [condition] reads true, then stops
  /// (FR-42). Stores read in [condition] are watched until then; stores
  /// read in [action] are not. Disposed with this store.
  ///
  /// ```dart
  /// once(() => auth.state != null, () => load(api.fetchCart));
  /// ```
  @protected
  Effect once(bool Function() condition, void Function() action) {
    Effect? created;
    var fired = false;
    created = effect(() {
      // Already fired on the first run: a rerun of that run (the action
      // changed something the run read) must not run the action again.
      if (fired || !condition()) return;
      fired = true;
      // Stops following first: an action that throws must not run again
      // on the next change.
      created?.dispose(); // null on the first run: disposed below
      action();
    });
    if (fired) created.dispose();
    return created;
  }

  /// Runs [body] unless a call with the same [key] is still running; extra
  /// calls get the running call's future (FR-06). Pass the calling method
  /// itself as [key]:
  ///
  /// ```dart
  /// Future<void> submit() => droppable(submit, () async { ... });
  /// ```
  @protected
  Future<void> droppable(Function key, FutureOr<void> Function() body) {
    if (_disposed) return Future<void>.value();
    final task = _tasks.putIfAbsent(key, _TaskState.new);
    final running = task.inFlight;
    if (running != null) return running;
    final (_, future) = _start(body, _nameNow(), _traceNow());
    task.inFlight = future;
    unawaited(
      _settled(future).whenComplete(() {
        if (identical(task.inFlight, future)) task.inFlight = null;
      }),
    );
    return future;
  }

  /// Runs [body] and cancels the previous call with the same [key]: the
  /// cancelled call can no longer change state, so only the latest call's
  /// result is kept (FR-06). Errors of a cancelled call are dropped.
  @protected
  Future<void> restartable(Function key, FutureOr<void> Function() body) {
    if (_disposed) return Future<void>.value();
    final task = _tasks.putIfAbsent(key, _TaskState.new);
    return _restart(task, body, _nameNow(), _traceNow());
  }

  /// Runs calls with the same [key] one after another, in call order. A
  /// failed call does not stop the ones queued behind it (FR-06).
  @protected
  Future<void> sequential(Function key, FutureOr<void> Function() body) {
    if (_disposed) return Future<void>.value();
    final task = _tasks.putIfAbsent(key, _TaskState.new);
    final name = _nameNow();
    final trace = _traceNow();
    final future = task.tail.then<void>((_) {
      if (_disposed) return null;
      return _start(body, name, trace).$2;
    });
    task.tail = _settled(future);
    return future;
  }

  /// Waits until calls with the same [key] stop for [duration], then runs
  /// only the last one (FR-18). It also cancels a still-running earlier
  /// body, like [restartable]. Superseded calls complete without running.
  ///
  /// ```dart
  /// Future<void> search(String q) =>
  ///     debounced(search, const Duration(milliseconds: 300), () => load(() => api.search(q)));
  /// ```
  @protected
  Future<void> debounced(
    Function key,
    Duration duration,
    FutureOr<void> Function() body,
  ) {
    if (_disposed) return Future<void>.value();
    final task = _tasks.putIfAbsent(key, _TaskState.new);
    task.stop();
    final waiter = Completer<void>();
    task.waiting = waiter;
    final name = _nameNow();
    final trace = _traceNow();
    void fire() {
      task.timer?.cancel();
      task.timer = null;
      task.waiting = null;
      task.fire = null;
      waiter.complete(_disposed ? null : _restart(task, body, name, trace));
    }

    task.fire = fire;
    task.throttle = false; // this timer is a debounce: cancelPending stops it
    task.timer = Timer(duration, fire);
    return waiter.future;
  }

  /// Runs the first call with the same [key], then ignores further calls
  /// for [duration] (FR-18). Ignored calls complete without running.
  @protected
  Future<void> throttled(
    Function key,
    Duration duration,
    FutureOr<void> Function() body,
  ) {
    if (_disposed) return Future<void>.value();
    final task = _tasks.putIfAbsent(key, _TaskState.new);
    if (task.timer != null) return Future<void>.value();
    task.throttle = true;
    task.timer = Timer(duration, () => task.timer = null);
    return _start(body, _nameNow(), _traceNow()).$2;
  }

  /// Runs [body] as the task [key], under [concurrency] (default
  /// [Concurrency.restartable]: a new call cancels the running one), and,
  /// with [timing], only on the debounce or throttle edges of [timing].
  ///
  /// [key] may be any value with `==`, so one method keeps a separate lane
  /// per argument: `(load, id)` makes loads of different items run side by
  /// side while each item keeps only its latest load. The state of a key is
  /// dropped once nothing of it runs or waits.
  ///
  /// A cancelled run can no longer change any store, and code that started
  /// a request can stop it with `onRunCancel` (see there). A call replaced
  /// while it waited for its edge, or dropped by a throttle, completes
  /// without running. See [flushPending], [cancelPending] and [isPending].
  ///
  /// ```dart
  /// Future<void> search(String q) => runTask(
  ///   search,
  ///   () async => results.set(await api.search(q)),
  ///   timing: const Timing.debounce(Duration(milliseconds: 300),
  ///       maxWait: Duration(seconds: 2)),
  /// );
  /// Future<void> loadItem(int id) => runTask((loadItem, id), () => _load(id));
  /// ```
  @protected
  Future<void> runTask(
    Object key,
    FutureOr<void> Function() body, {
    Concurrency concurrency = Concurrency.restartable,
    Timing? timing,
  }) => _runTask(this, key, body, concurrency, timing, _nameNow(), _traceNow());

  /// Whether a call of the task [key] (from [debounced] or [runTask] with a
  /// timing) waits for its edge.
  @protected
  bool isPending(Object key) => _extras?.tasks[key]?.waiting != null;

  /// Runs the waiting call of the task [key] (from [debounced] or [runTask]
  /// with a timing) now, and returns its future; with nothing waiting, a
  /// completed future. Useful before leaving a screen or submitting a form.
  @protected
  Future<void> flushPending(Object key) => _flushTask(this, key);

  /// Drops the waiting call of the task [key] (from [debounced] or
  /// [runTask] with a timing) without running it; its future completes. A
  /// body that already runs keeps running.
  @protected
  void cancelPending(Object key) => _cancelTask(this, key);

  /// Disposes the store: pending work, timers and effects stop, and later
  /// changes are ignored (FR-07). Safe to call more than once.
  @override
  void dispose() {
    final bits = _bits;
    if (bits & _disposedFlag != 0) return;
    // Compiled away in apps that never create store extras (no tasks,
    // owned resources or store logger).
    final extras = _extras;
    if (extras != null) {
      for (final run in extras.runs) {
        run.cancel();
      }
      for (final task in extras.tasks.values) {
        task.stop();
      }
      // Every owned resource is disposed even when one throws, and the
      // store is marked disposed in all cases; the first error is thrown
      // again once the store is fully disposed, later ones go to the zone.
      Object? firstError;
      StackTrace? firstTrace;
      for (final owned in extras.owned.reversed.toList()) {
        try {
          owned.dispose();
        } catch (error, stackTrace) {
          if (firstError == null) {
            firstError = error;
            firstTrace = stackTrace;
          } else {
            Zone.current.handleUncaughtError(error, stackTrace);
          }
        }
      }
      extras.owned.clear();
      extras.runs.clear();
      extras.tasks.clear();
      super.dispose();
      if (firstError != null) {
        if (identical(_lastStore, this)) _forgetLastLine();
        if (_observing && _observerSet) {
          _guardObserver((o) => o.onDispose(this));
        }
        Error.throwWithStackTrace(firstError, firstTrace!);
      }
    } else {
      // `super.dispose()` for a store without extras, with the flags
      // read once.
      _bits = bits + _disposedFlag;
      _listener = null;
      _link = null;
    }
    // One compare; the observer call compiles to nothing in an app that
    // sets no observer.
    if (identical(_lastStore, this)) _forgetLastLine();
    if (_observing && _observerSet) {
      _guardObserver((o) => o.onDispose(this));
    }
  }

  /// The app-wide logger, tagged with this store's type (FR-46):
  /// `logger.i('cart loaded', data: {'items': 3})`.
  @protected
  Logger get logger {
    final root = Lucia.logger;
    final extras = _more;
    final cached = extras.logger;
    if (cached != null && identical(extras.loggerRoot, root)) return cached;
    extras.loggerRoot = root;
    return extras.logger = root.tagged('${luciaShownType(this)}');
  }

  /// Sends an analytics event (FR-47): `track('added_to_cart', {'id': id})`.
  @protected
  void track(String name, [Map<String, Object?> params = const {}]) =>
      Lucia.track(name, params);

  /// Called once by `Scope` after the first frame that shows this store
  /// (FR-42): a place for work that needs the screen up, like a first
  /// load that shows a snackbar on failure. Does nothing by default.
  @protected
  void onReady() {}

  void _markReady() {
    if (!_disposed) onReady();
  }

  /// Runs before the state is first read or changed. Mixins applied in
  /// other libraries cannot override private members, so the store calls
  /// the opt-in mixins' hooks itself.
  void _prepare() {
    if (_persists) (this as Persist<T>)._restore();
  }

  /// Runs after every accepted change.
  void _onChanged(T previous, T next) {
    if (_undoable) (this as Undo<T>)._record(previous);
    if (_persists) (this as Persist<T>)._scheduleSave();
  }

  // Inlined into callers: rare work (cancelled runs, hooks, observer) is
  // kept in separate functions so the common path stays small.
  //
  // [fallback] names the change when nothing else does (no action, no
  // given name, no store method on the stack, no task): `set` / `update`
  // for a [Cell] changed from app code.
  @pragma('vm:prefer-inline')
  void _set(T value, String? name, [String fallback = '<unknown>']) {
    if (_slowSet || _bits & _slowMask != 0) {
      _setSlow(value, name, fallback);
      return;
    }
    final previous = _value;
    // `int ==` compiled inline: generic `==` is a dynamic call in AOT code.
    // `value` is tested first: AOT then trusts `previous`'s static type and
    // drops its class-id test (14 instructions down to 6).
    //
    // On dart2js `is int` costs a `Math.floor` call; `is num` is a
    // `typeof` test and `num == num` compiles to `===`, the same result
    // as the generic `==` gives two numbers there.
    if (_isJs
        ? value is num && previous is num
        : value is int && previous is int) {
      if (previous == value) return;
    } else if (previous == value) {
      return;
    }
    _value = value;
    // On dart2js only a store some tracker has read moves the shared
    // clock (see [_readFlag]): every global read or write costs about
    // 1.5 ns per change in a Flutter web build. Its version too: only
    // trackers compare versions, and a tracker flags a source before it
    // first records one (a field store saved per change). Elsewhere
    // always (same VM and dart2wasm code).
    if (!_isJs) {
      _bits += _versionStep;
      _tick();
    } else if (_bits & _readFlag != 0) {
      _bits += _versionStep;
      _tick();
    }
    _notifyUnbatched();
  }

  @pragma('vm:never-inline')
  void _setSlow(T value, String? name, [String fallback = '<unknown>']) {
    if (_disposed) {
      assert(_debugChangedAfterDispose(this));
      return;
    }
    if (_cancelledLive > 0 && _inCancelledRun()) return;
    if (_traveling) return;
    if (_persists) (this as Persist<T>)._restore();
    final previous = _value;
    if ((_bits & _hookFlag != 0 || _intercepting) && _vetting) {
      // Interceptors, StoreHooks and custom equality (hooks.dart).
      final vetted = _vet(previous, value);
      if (identical(vetted, _skipChange)) return;
      value = vetted as T;
    } else if (previous == value) {
      return;
    }
    if (Lucia._actionRule != null) _checkAction();
    _value = value;
    _bits += _versionStep;
    _tick();
    if (_bits & (_persistFlag | _undoFlag) != 0 && _persistUndoUsed != null) {
      _onChanged(previous, value);
    }
    if (_reportable) {
      if (_reporting) {
        _report(previous, value, name, fallback);
      } else if (_crumbing) {
        _crumb(name, fallback);
      }
    }
    if (_bits & _hookFlag != 0 && _storeHooksUsed != null) {
      _changedHooks(previous, value);
    }
    _notify();
  }

  /// Enforces [Lucia.actionRule] for a change about to happen (FR-75).
  @pragma('vm:never-inline')
  void _checkAction() {
    if ((identical(this, _exemptStore) && _version == _exemptVersion) ||
        Zone.current[_actionKey] != null) {
      return;
    }
    final method = _methodName(null, Zone.current[_runKey]);
    final where = '${luciaShownType(this)}.$method';
    final message = method == '<unknown>' || method == '<off>'
        // No method name: names are off (Lucia.captureMethodNames), the
        // change came from outside a store method, or the build carries no
        // names (minified release web builds, obfuscated builds).
        ? 'Lucia: ${luciaShownType(this)} changed state. Lucia.actionRule requires '
              'changes inside a named action. Wrap this change: '
              "action('name', () => ...). (Lucia could not tell which method "
              'made the change: it came from outside a store method, '
              'Lucia.captureMethodNames is off, or the app is minified or '
              'obfuscated.)'
        : 'Lucia: $where changed state. Lucia.actionRule requires changes '
              "inside a named action. Wrap this change: action('$method', "
              '() => ...).';
    if (Lucia._actionRule == ActionRule.required && !_isProduct) {
      throw StateError(message);
    }
    if (_warnedOutside.add(where)) Lucia._coreLogger?.w(message);
  }

  @pragma('vm:never-inline')
  bool _inCancelledRun() {
    final run = Zone.current[_runKey];
    return run is _Run && run.cancelled;
  }

  /// Reports a change with its states: a [Transition] for observers and
  /// the log (only when one is set), a `trace` line (only when written).
  @pragma('vm:never-inline')
  void _report(
    T previous,
    T next,
    String? name, [
    String fallback = '<unknown>',
  ]) {
    // Only trace logging is on and no sink or crash reporter would take the
    // line: nothing needs the method name (a stack trace on the web).
    if (!_transitions && _servicesReporting) {
      final logger = Lucia._coreLogger;
      if (logger == null || (logger.sinks.isEmpty && Lucia._crashes == null)) {
        return;
      }
    }
    final action = Zone.current[_actionKey];
    final method = action is _Action
        ? action.name
        : _methodName(name, Zone.current[_runKey], fallback);
    if (_transitions) {
      final transition = Transition<T>(
        store: this,
        method: method,
        previous: previous,
        next: next,
        time: DateTime.now(),
        data: action is _Action ? action.data : null,
      );
      if (_observing) {
        _guardObserver((observer) => observer.onTransition(transition));
      }
      Lucia._log?._record(transition);
    }
    if (_servicesReporting) {
      _serviceTransition(this, method, previous, next);
    } else if (_crumbing) {
      _serviceCrumb(this, method);
    }
  }

  /// Keeps a change filtered out of the log as a crash breadcrumb: its
  /// name only, no states, no text (FR-48).
  @pragma('vm:never-inline')
  void _crumb(String? name, [String fallback = '<unknown>']) {
    final action = Zone.current[_actionKey];
    _serviceCrumb(
      this,
      action is _Action
          ? action.name
          : _methodName(name, Zone.current[_runKey], fallback),
    );
  }

  /// Replaces the state for tests (FR-34): listeners are notified; no
  /// hooks (undo, persist), no log, no observer.
  void _replaceForTest(T value) {
    if (_disposed || _value == value) return;
    _value = value;
    _bits += _versionStep;
    _tick();
    _notify();
  }

  /// The state as a value that later changes cannot alter, kept by time
  /// travel to return to. Collection cells return a copy (FR-73).
  T get _saved => peek;

  /// Shows a past state while time traveling (FR-32): no hooks, no log.
  void _travelTo(Object? value) {
    if (_disposed) return;
    final next = value as T;
    if (_value == next) return;
    _value = next;
    _bits += _versionStep;
    _tick();
    _notify();
  }

  String _methodName(
    String? given,
    Object? run, [
    String fallback = '<unknown>',
  ]) {
    if (given != null) return given;
    if (!Lucia.captureMethodNames) return '<off>';
    return _callerName(this) ?? (run is _Run ? run.name : null) ?? fallback;
  }

  void _reportError(
    Object error,
    StackTrace stackTrace,
    String? name, [
    String fallback = '<unknown>',
  ]) {
    final action = Zone.current[_actionKey];
    final method = action is _Action
        ? action.name
        : _methodName(name, Zone.current[_runKey], fallback);
    _markReported(error, stackTrace);
    _guardObserver(
      (observer) => observer.onError(this, method, error, stackTrace),
    );
    if (_bits & _hookFlag != 0 && _storeHooksUsed != null) {
      _hookError(this, method, error, stackTrace);
    }
    _serviceError(this, method, error, stackTrace);
  }

  // Listener hooks of `StoreHooks` (onActive / onIdle): only stores with
  // the hook flag look further.
  @override
  void _onFirstListener() {
    if (_bits & _hookFlag != 0 && _storeHooksUsed != null) {
      _listenersHook(active: true);
    }
  }

  @override
  void _onNoListeners() {
    if (_bits & _hookFlag != 0 && _storeHooksUsed != null) {
      _listenersHook(active: false);
    }
  }

  /// Whether [value] is a [T] (for `TransitionLog.fromJson`).
  bool _accepts(Object? value) => value is T;

  /// Decoded JSON [value] as a [T] where it can be typed (for
  /// `TransitionLog.fromJson`): a `List<dynamic>` becomes a list like the
  /// current state's, a `Map<String, dynamic>` a `Map<String, V>` for a
  /// common `V`. May throw when the items do not fit; else [value] as is.
  Object? _importable(Object? value) {
    if (value is T) return value;
    final current = _value;
    if (value is List && current is List) {
      // `toList` keeps the runtime element type; `add` checks each item
      // (`addAll` would reject the whole `List<dynamic>`).
      final typed = current.toList()..clear();
      for (final item in value) {
        typed.add(item);
      }
      return typed;
    }
    if (value is List) {
      // No list to copy the element type from (a null state): try the
      // JSON element types that [T] may name.
      return _jsonList<Object?>(value) ??
          _jsonList<Object>(value) ??
          _jsonList<String>(value) ??
          _jsonList<int>(value) ??
          _jsonList<double>(value) ??
          _jsonList<num>(value) ??
          _jsonList<bool>(value) ??
          _jsonList<String?>(value) ??
          _jsonList<int?>(value) ??
          _jsonList<double?>(value) ??
          _jsonList<num?>(value) ??
          _jsonList<bool?>(value) ??
          value;
    }
    if (value is Map) {
      return _jsonMap<Object?>(value) ??
          _jsonMap<Object>(value) ??
          _jsonMap<String>(value) ??
          _jsonMap<int>(value) ??
          _jsonMap<double>(value) ??
          _jsonMap<num>(value) ??
          _jsonMap<bool>(value) ??
          _jsonMap<String?>(value) ??
          _jsonMap<int?>(value) ??
          _jsonMap<double?>(value) ??
          _jsonMap<num?>(value) ??
          _jsonMap<bool?>(value) ??
          value;
    }
    return value;
  }

  /// [json] as a `List<E>` when that is exactly [T] (or `T?`).
  List<E>? _jsonList<E>(List<Object?> json) =>
      <List<E>>[] is List<T> && <T>[] is List<List<E>?>
      ? List<E>.from(json)
      : null;

  /// [json] as a `Map<String, V>` when that is exactly [T] (or `T?`).
  Map<String, V>? _jsonMap<V>(Map<Object?, Object?> json) =>
      <Map<String, V>>[] is List<T> && <T>[] is List<Map<String, V>?>
      ? Map<String, V>.from(json)
      : null;

  /// Notifies everyone who follows this store although the state object
  /// stayed the same: after changing a mutable state object in place (a
  /// model from another package). Reported as a change, saved by
  /// `Persist`; not recorded by `Undo` (there is no earlier copy).
  ///
  /// ```dart
  /// void rename(String name) { state.name = name; notify(); }
  /// ```
  ///
  /// A `Derived` or `select` that returns the same object it returned
  /// before still counts as unchanged.
  @protected
  void notify() => _forceNotify();

  /// Follows what [watch] reads and calls [then] with the previous and new
  /// result whenever it changes, until this store is disposed. [then] does
  /// not run at first unless [now] is true; with [debounce] it runs once
  /// the result has been stable for that long. See [reaction].
  ///
  /// ```dart
  /// CartStore(this.auth) : super(const []) {
  ///   listen(() => auth.state, (was, now) {
  ///     if (was != null && now == null) set(const []);
  ///   });
  /// }
  /// ```
  @protected
  Disposable listen<R>(
    R Function() watch,
    void Function(R previous, R next) then, {
    bool now = false,
    Duration? debounce,
  }) => own(_storeListen<R>(watch, then, now, debounce));

  /// [listen] with full control over its timing ([Timing]: debounce or
  /// throttle, leading and trailing edges, `maxWait`) and an [equals] of
  /// its own, until this store is disposed. The returned [TimedReaction]
  /// can also run its waiting change at once (`flush`) or drop it
  /// (`cancel`). See [timedReaction].
  ///
  /// ```dart
  /// class DraftStore extends Store<String> {
  ///   DraftStore(this.api) : super('') {
  ///     _autosave = listenTimed(() => state, (_, text) => api.save(text),
  ///         timing: const Timing.throttle(Duration(seconds: 2)));
  ///   }
  ///   final DraftApi api;
  ///   late final TimedReaction _autosave;
  ///   void edit(String text) => set(text);
  ///   void submit() => _autosave.flush(); // save the last edit now
  /// }
  /// ```
  @protected
  TimedReaction listenTimed<R>(
    R Function() watch,
    void Function(R previous, R next) then, {
    required Timing timing,
    bool now = false,
    bool Function(R previous, R next)? equals,
  }) => own(_storeTimedListen<R>(watch, then, timing, now, equals));

  String? _nameNow() => !(_reporting || _crumbing) || !Lucia.captureMethodNames
      ? null
      : _callerName(this);

  /// When changes are not reported, [_nameNow] reads no name. An error the
  /// call reports later (after an `await`, where the stack no longer shows
  /// the caller) must still be named, so the call's stack is kept: taking
  /// it costs about a microsecond, reading it happens only for an error.
  @pragma('vm:never-inline')
  @pragma('dart2js:noInline')
  @pragma('wasm:never-inline')
  StackTrace? _traceNow() =>
      (_reporting || _crumbing) || !Lucia.captureMethodNames
      ? null
      : StackTrace.current;

  /// [name], or the method read from [trace] (from [_traceNow]).
  String? _nameFrom(String? name, StackTrace? trace) =>
      name ??
      (trace == null || _minifiedJs
          ? null
          : _callerNameIn(trace.toString(), this));

  Future<void> _restart(
    _TaskState task,
    FutureOr<void> Function() body,
    String? name, [
    StackTrace? trace,
  ]) {
    task.current
      ?..superseded = true
      ..cancel();
    final (run, future) = _start(body, name, trace);
    task.current = run;
    return future;
  }

  (_Run, Future<void>) _start(
    FutureOr<void> Function() body,
    String? name, [
    StackTrace? trace,
  ]) {
    final run = _Run(name, trace);
    _more.runs.add(run);
    return (run, _execute(run, body));
  }

  Future<void> _execute(_Run run, FutureOr<void> Function() body) async {
    try {
      await runZoned(() => Future<void>.sync(body), zoneValues: {_runKey: run});
    } catch (error, stackTrace) {
      if (run.cancelled || _disposed) return;
      // Already reported on its way out (by an action or update inside).
      if (!_wasReported(error, stackTrace)) {
        _reportError(error, stackTrace, _nameFrom(run.name, run.trace));
      }
      rethrow;
    } finally {
      _extras?.runs.remove(run);
    }
  }
}

/// The rarely used parts of a store, allocated on first use.
final class _StoreExtras {
  final Map<Object, _TaskState> tasks = {};
  final Set<_Run> runs = {};
  final List<Disposable> owned = [];
  Logger? logger;
  Logger? loggerRoot;
}

/// The rare part of store creation: the first store sets up reporting
/// from the environment's logger, and observers hear `onCreate`.
@pragma('vm:never-inline')
void _storeCreated(_StoreCore<Object?> store) {
  if (!_servicesReady) _updateReporting();
  if (_observing && _observerSet) _guardObserver((o) => o.onCreate(store));
}

Future<void> _settled(Future<void> future) =>
    future.then<void>((_) {}, onError: (Object _) {});

/// Holds one piece of state and the methods that change it (FR-01).
///
/// ```dart
/// class CounterStore extends Store<int> {
///   CounterStore() : super(0);
///   void increment() => set(state + 1);
/// }
/// ```
///
/// `set`, `update`, `effect` and the task helpers are meant to be called
/// only from the store's own methods. For a value anyone may set, use
/// [Cell].
abstract class Store<T> extends _StoreCore<T> {
  /// Creates a store holding [initial]; [label] names it in DevTools (see
  /// [label]).
  Store(super.initial, {super.label});

  /// Replaces the state with `change(state)`. If [change] throws, the error
  /// is reported to the observer and rethrown; the state is unchanged (FR-04).
  @protected
  void update(T Function(T state) change) {
    _prepare();
    final T next;
    try {
      next = change(_value);
    } catch (error, stackTrace) {
      if (!_wasReported(error, stackTrace)) {
        _reportError(error, stackTrace, null);
      }
      rethrow;
    }
    set(next);
  }

  /// [update] for [Cell]: unnamed changes are reported as `update`.
  void _updateCell(T Function(T state) change) {
    _prepare();
    final T next;
    try {
      next = change(_value);
    } catch (error, stackTrace) {
      if (!_wasReported(error, stackTrace)) {
        _reportError(error, stackTrace, null, 'update');
      }
      rethrow;
    }
    _set(next, null, 'update');
  }

  /// Calls [onData] for each event of [stream] until this store is
  /// disposed, then cancels it (FEATURE_PARITY row 44). Changes made in
  /// [onData] are named after the method that called [subscribe]. An error
  /// event goes to [onError], or without it to the observer; an error
  /// thrown by a callback goes to the observer. The stream goes on either
  /// way. Cancel the returned subscription to stop earlier.
  ///
  /// ```dart
  /// class OnlineStore extends Store<bool> {
  ///   OnlineStore(Stream<bool> connectivity) : super(true) {
  ///     subscribe(connectivity, set);
  ///   }
  /// }
  /// ```
  ///
  /// For an [AsyncStore] fed by one stream, `listenTo` also maps loading
  /// and errors to its state.
  @protected
  StreamSubscription<E> subscribe<E>(
    Stream<E> stream,
    void Function(E event) onData, {
    void Function(Object error, StackTrace stackTrace)? onError,
    void Function()? onDone,
  }) => _subscribe(
    this,
    stream,
    onData,
    onError,
    onDone,
    _nameNow(),
    _traceNow(),
  );
}
