part of '../core.dart';

// Streams in and out of stores (FEATURE_PARITY rows 44, 45, 29).
//
// Everything here is kept outside the store classes: a store that never
// uses a stream carries no field, no allocation and no extra check for it.

// ---- State as a stream ----

/// The shared state stream of each source that was asked for one.
final Expando<_StateStream<Object?>> _stateStreams = Expando('lucia.stream');

/// Callbacks to run when a [Derived], [Source], [DerivedStore] or [Atom] is
/// disposed (stores use their own owned list). Set only by [_onDisposeOf].
final Expando<List<void Function()>> _disposeHooks = Expando('lucia.dispose');

/// Whether any [_disposeHooks] entry was ever made: their `dispose`
/// checks this one flag before looking anything up.
bool _anyDisposeHook = false;

/// Runs and forgets the dispose callbacks of [source].
void _runDisposeHooks(Object source) {
  final hooks = _disposeHooks[source];
  if (hooks == null) return;
  _disposeHooks[source] = null;
  for (final hook in hooks) {
    _guardService(hook);
  }
}

/// A [Disposable] that calls [_onDispose] once.
final class _DisposeCallback implements Disposable {
  _DisposeCallback(this._onDispose);
  void Function()? _onDispose;

  @override
  void dispose() {
    final callback = _onDispose;
    _onDispose = null;
    callback?.call();
  }
}

/// Calls [callback] when [source] is disposed. Returns a function that
/// unregisters it. Must not be called back from inside the source's own
/// dispose. Sources that are not part of Lucia cannot be watched for
/// disposal: for them nothing is registered.
void Function() _onDisposeOf(
  Readable<Object?> source,
  void Function() callback,
) {
  if (source is _StoreCore<Object?>) {
    final owned = _DisposeCallback(callback);
    source._more.owned.add(owned);
    return () {
      owned._onDispose = null;
      if (!source._disposed) source._extras?.owned.remove(owned);
    };
  }
  if (source is _Base<Object?>) {
    // A lean cell's tracker source is its link, but the cell's `dispose`
    // runs the hooks registered on the cell: register there.
    final Object key = source is _LeanLink ? source._cell : source;
    _anyDisposeHook = true;
    final hooks = _disposeHooks[key] ??= [];
    hooks.add(callback);
    return () => _disposeHooks[key]?.remove(callback);
  }
  if (source is _LeanBase) {
    _anyDisposeHook = true;
    final hooks = _disposeHooks[source] ??= [];
    hooks.add(callback);
    return () => _disposeHooks[source]?.remove(callback);
  }
  return _noop;
}

/// One source's broadcast stream of states.
final class _StateStream<T> {
  _StateStream(this.source) {
    controller = StreamController<T>.broadcast(
      onListen: _start,
      onCancel: _stop,
    );
  }

  final Readable<T> source;
  late final StreamController<T> controller;
  void Function()? _unhook;
  bool _closed = false;

  void _start() {
    if (_closed) return;
    if (source.isDisposed) {
      _close();
      return;
    }
    _unhook = _onDisposeOf(source, _close);
    try {
      source.addListener(_changed);
    } catch (error, stackTrace) {
      // A derived value computes when first listened to; its error goes
      // to the stream, and it stays listened to for the next change.
      controller.addError(error, stackTrace);
    }
  }

  void _stop() {
    if (_closed) return;
    source.removeListener(_changed);
    final unhook = _unhook;
    _unhook = null;
    unhook?.call();
  }

  void _changed() {
    if (_closed) return;
    if (source.isDisposed) {
      _close();
      return;
    }
    final T value;
    try {
      // A collection cell's `peek` is a live view: each event gets its own
      // copy, so it keeps the state of its change.
      final source = this.source;
      value = source is _StoreCore<T> ? source._saved : source.peek;
    } catch (error, stackTrace) {
      controller.addError(error, stackTrace);
      return;
    }
    controller.add(value);
  }

  /// Ends the stream for good: called from the source's dispose.
  void _close() {
    if (_closed) return;
    _closed = true;
    source.removeListener(_changed);
    _unhook = null; // the source is clearing its own lists
    unawaited(controller.close());
  }
}

/// Streams of a store's or derived value's states (FEATURE_PARITY row 45).
extension ReadableStream<T> on Readable<T> {
  /// Every new state, as a broadcast stream: for stream-based packages,
  /// `await cart.stream.firstWhere(...)` and `emitsInOrder` in tests.
  ///
  /// - One shared stream (equal each time you ask); any number of
  ///   listeners.
  /// - Emits each accepted change (not the current state on listen; read
  ///   [peek] for that). Equal states are skipped as always (FR-02), and
  ///   a [batch] emits once, with the final state.
  /// - Events are delivered asynchronously (in a microtask), so a listener
  ///   that changes a store never runs inside another store's `set`. Each
  ///   event carries the state of its own change.
  /// - Closes when the store or derived value is disposed.
  /// - Costs nothing until listened to: no field on the store, and while
  ///   nobody listens the store has no listener for it.
  ///
  /// ```dart
  /// final count = Cell(0);
  /// count.stream.listen(print); // 1, 2
  /// count.set(1);
  /// count.set(2);
  /// ```
  Stream<T> get stream {
    final existing = _stateStreams[this];
    if (existing != null) {
      // Asked for before through a wider static type (`Readable<Object?>`).
      final shared = existing.controller.stream;
      return shared is Stream<T> ? shared : shared.cast<T>();
    }
    final created = _StateStream<T>(this);
    _stateStreams[this] = created;
    return created.controller.stream;
  }

  /// Completes with the state the first time [test] accepts it: at once
  /// if the current state does, otherwise after the change that makes it
  /// so (MobX's `when`, `bloc.stream.firstWhere`). With [timeout], fails
  /// with a [TimeoutException] if no state passed by then; if [test]
  /// throws, fails with that error. Nothing is watched afterwards.
  ///
  /// ```dart
  /// Future<void> waitForSignIn(Cell<String?> user) async {
  ///   final name = await user.until((u) => u != null);
  ///   print('signed in as $name');
  /// }
  /// ```
  ///
  /// For a condition over several stores, use [Lucia.until].
  Future<T> until(bool Function(T state) test, {Duration? timeout}) {
    late T matched;
    return _until(() {
      final value = state;
      if (!test(value)) return false;
      matched = value;
      return true;
    }, timeout: timeout).then((_) => matched);
  }
}

// ---- Stream into a store ----

/// Key of the [AsyncStore.listenTo] task in a store's task map.
void _listenToKey() {}

/// Stops the stream [AsyncStore.listenTo] started, if one is running.
/// Not for use from inside the store's dispose (it cancels runs itself).
void _stopListening(_StoreCore<Object?> store) {
  final extras = store._extras;
  final task = extras?.tasks[_listenToKey];
  final run = task?.current;
  if (run == null) return;
  task!.current = null;
  run.cancel();
  extras!.runs.remove(run);
}

/// [AsyncStore.listenTo]: loading (keeping data), then each event as
/// [AsyncData] and each error as [AsyncError]. Replaces an earlier stream.
void _listenToStream<T>(
  AsyncStore<T> store,
  Stream<T> stream,
  String? name,
  StackTrace? trace,
) {
  if (store._disposed) {
    assert(_debugChangedAfterDispose(store));
    return;
  }
  // From a cancelled run nothing changes, so nothing is dropped either.
  if (_cancelledLive > 0 && store._inCancelledRun()) return;
  _stopListening(store);
  store._loadToken++; // a load still running is older: its result is dropped
  final run = _Run(name, trace);
  store._tasks.putIfAbsent(_listenToKey, _TaskState.new).current = run;
  store._more.runs.add(run);
  final now = store.peek;
  if (now is! AsyncLoading<T> || now.progress != null || now.attempt != 0) {
    store._set(AsyncLoading<T>(previousData: now.data), name);
    // A listener told of the loading state may have started a load or
    // another listenTo, or disposed the store: this run is then over, so
    // the stream is not listened to at all.
    if (run.cancelled || store._disposed) return;
  }
  final StreamSubscription<T> subscription;
  try {
    subscription = runZoned(
      () => stream.listen(
        (value) {
          if (!run.cancelled) store._set(AsyncData<T>(value), name);
        },
        onError: (Object error, StackTrace stackTrace) {
          if (run.cancelled) return;
          store._set(
            AsyncError<T>(error, stackTrace, previousData: store.peek.data),
            name,
          );
          store._reportError(error, stackTrace, store._nameFrom(name, trace));
        },
        onDone: () {
          if (!store._disposed) store._extras?.runs.remove(run);
        },
      ),
      zoneValues: {_runKey: run},
    );
  } catch (error, stackTrace) {
    // listen() threw (a single-subscription stream listened to twice):
    // drop the run and show the error instead of loading for good.
    _stopListening(store);
    store._set(
      AsyncError<T>(error, stackTrace, previousData: store.peek.data),
      name,
    );
    store._reportError(error, stackTrace, store._nameFrom(name, trace));
    return;
  }
  // The stream's onListen may have ended this run already.
  if (run.cancelled || store._disposed) {
    unawaited(subscription.cancel());
    return;
  }
  (run._onCancel ??= []).add(() => unawaited(subscription.cancel()));
}

/// [Store.subscribe]: [onData] for each event, in a run of the store, so
/// changes are named after the calling method and stop with the store.
StreamSubscription<E> _subscribe<E>(
  _StoreCore<Object?> store,
  Stream<E> stream,
  void Function(E event) onData,
  void Function(Object error, StackTrace stackTrace)? onError,
  void Function()? onDone,
  String? name,
  StackTrace? trace,
) {
  final run = _Run(name, trace);
  if (store._disposed) {
    assert(_debugChangedAfterDispose(store));
    run.cancelled = true;
    final dead = stream.listen(null);
    unawaited(dead.cancel());
    return _StoreSubscription(dead, run, store);
  }
  store._more.runs.add(run);
  void report(Object error, StackTrace stackTrace) =>
      store._reportError(error, stackTrace, store._nameFrom(name, trace));
  final subscription = runZoned(
    () => stream.listen(
      (event) {
        if (run.cancelled) return;
        try {
          onData(event);
        } catch (error, stackTrace) {
          report(error, stackTrace);
        }
      },
      onError: (Object error, StackTrace stackTrace) {
        if (run.cancelled) return;
        if (onError == null) {
          report(error, stackTrace);
          return;
        }
        try {
          onError(error, stackTrace);
        } catch (thrown, thrownStack) {
          report(thrown, thrownStack);
        }
      },
      onDone: () {
        if (!store._disposed) store._extras?.runs.remove(run);
        if (run.cancelled || onDone == null) return;
        try {
          onDone();
        } catch (error, stackTrace) {
          report(error, stackTrace);
        }
      },
    ),
    zoneValues: {_runKey: run},
  );
  (run._onCancel ??= []).add(() => unawaited(subscription.cancel()));
  return _StoreSubscription(subscription, run, store);
}

/// The subscription [Store.subscribe] returns: cancelling it also forgets
/// it in the store. Every other call goes to the real subscription.
final class _StoreSubscription<E> implements StreamSubscription<E> {
  _StoreSubscription(this._inner, this._run, this._store);

  final StreamSubscription<E> _inner;
  final _Run _run;
  final _StoreCore<Object?> _store;

  @override
  Future<void> cancel() {
    if (!_run.cancelled) {
      _run.cancel();
      if (!_store._disposed) _store._extras?.runs.remove(_run);
    }
    return _inner.cancel();
  }

  @override
  void onData(void Function(E data)? handleData) => _inner.onData(handleData);

  @override
  void onError(Function? handleError) => _inner.onError(handleError);

  @override
  void onDone(void Function()? handleDone) => _inner.onDone(handleDone);

  @override
  void pause([Future<void>? resumeSignal]) => _inner.pause(resumeSignal);

  @override
  void resume() => _inner.resume();

  @override
  bool get isPaused => _inner.isPaused;

  @override
  Future<F> asFuture<F>([F? futureValue]) => _inner.asFuture(futureValue);
}

// ---- Await a condition ----

/// [Lucia.until] and [ReadableStream.until]: completes the first time
/// [condition] reads true, watching what it reads until then. Fails with a
/// [StateError] when something it read is disposed first: it cannot
/// change any more.
Future<void> _until(bool Function() condition, {Duration? timeout}) {
  final completer = Completer<void>();
  late final Tracker tracker;
  Timer? timer;
  var done = false;
  // The disposal of each source the condition read, while watched.
  final unhooks = <_Base<Object?>, void Function()>{};
  void unhookAll() {
    final all = unhooks.values.toList();
    unhooks.clear();
    for (final unhook in all) {
      unhook();
    }
  }

  void finish([Object? error, StackTrace? stackTrace, bool inDispose = false]) {
    if (done) return;
    done = true;
    timer?.cancel();
    tracker.unsubscribe();
    // Inside a store's dispose its owned list is being walked: forget the
    // other hooks after it.
    inDispose ? scheduleMicrotask(unhookAll) : unhookAll();
    if (error == null) {
      completer.complete();
    } else {
      completer.completeError(error, stackTrace);
    }
  }

  void disposed(_Base<Object?> source, {bool inDispose = false}) => finish(
    StateError(
      'Lucia.until: ${luciaShownType(source)} was disposed before the condition '
      'was met.',
    ),
    StackTrace.current,
    inDispose,
  );

  void check() {
    if (done) return;
    final bool met;
    try {
      met = tracker.track(condition);
    } catch (error, stackTrace) {
      finish(error, stackTrace);
      return;
    }
    if (met) {
      finish();
      return;
    }
    // Let go of the sources the condition no longer reads: their disposal
    // cannot keep it from being met any more.
    if (unhooks.isNotEmpty) {
      final read = {for (final dep in tracker._deps) dep.source};
      final gone = [
        for (final source in unhooks.keys)
          if (!read.contains(source)) source,
      ];
      for (final source in gone) {
        unhooks.remove(source)!();
      }
    }
    for (final dep in tracker._deps) {
      final source = dep.source;
      if (source.isDisposed) {
        disposed(source);
        return;
      }
      unhooks.putIfAbsent(
        source,
        () => _onDisposeOf(source, () {
          unhooks.remove(source); // its own hook is already let go
          disposed(source, inDispose: true);
        }),
      );
    }
  }

  tracker = Tracker(check);
  check();
  if (!done && timeout != null) {
    timer = Timer(
      timeout,
      () => finish(
        TimeoutException('Lucia.until: the condition was still false', timeout),
        StackTrace.current,
      ),
    );
  }
  return completer.future;
}
