part of '../core.dart';

// Store-level extras that only stores using them pay for: per-store hooks
// (`StoreHooks`), custom equality, global interceptors, `notify()`, the
// app-wide default concurrency of actions, and session import. A plain
// store never reaches this code: the store change path enters it only
// behind its existing flag test (`_hookFlag` in `_bits`, or `_slowSet`).

/// Implemented by the opt-in store mixins ([Persist], [Undo],
/// [StoreHooks]), so creating a plain store costs one type test for all of
/// them.
abstract interface class _OptIn {}

/// Adds overridable hooks to a store: react to its own changes with the
/// previous state ([onChange]), to its own errors ([onError]), rewrite or
/// block a change before it happens ([intercept]), decide when two states
/// count as equal ([equals]), and know when the first listener arrives or
/// the last one leaves ([onActive] / [onIdle]).
///
/// ```dart
/// class CartStore extends Store<List<Item>> with StoreHooks<List<Item>> {
///   CartStore() : super(const []);
///
///   @override
///   void onChange(List<Item> previous, List<Item> next) {
///     if (previous.isEmpty && next.isNotEmpty) track('first_item');
///   }
/// }
/// ```
///
/// Only stores that mix this in run the hooks; every other store's change
/// path is unchanged.
mixin StoreHooks<T> on Store<T> implements _OptIn {
  /// See [_optIn].
  void _hooksOptIn() {
    _bits += _hookFlag;
    _storeHooksUsed = true;
  }

  /// Called after every accepted change, with the state before and after,
  /// after the observer and before listeners are notified. An error thrown
  /// here is reported as an uncaught error; the change stays.
  @protected
  void onChange(T previous, T next) {}

  /// Called when one of this store's methods fails (the same errors the
  /// observer's `onError` gets), after the observer.
  @protected
  void onError(String method, Object error, StackTrace stackTrace) {}

  /// Called before every change with the current state and the proposed
  /// one; returns the state to take. Return [next] to allow the change
  /// (the default), a different value to rewrite it, or [previous] to block
  /// it. Undo / redo and time travel are not intercepted.
  ///
  /// ```dart
  /// @override
  /// int intercept(int previous, int next) => next.clamp(0, 99);
  /// ```
  @protected
  T intercept(T previous, T next) => next;

  /// Whether [previous] and [next] count as the same state: then the change
  /// is skipped (no notification, no history). Default `==`.
  ///
  /// ```dart
  /// @override
  /// bool equals(User previous, User next) => previous.id == next.id;
  /// ```
  @protected
  bool equals(T previous, T next) => previous == next;

  /// Called when the first listener, widget, effect or derived value starts
  /// following this store (for example: open a socket).
  @protected
  void onActive() {}

  /// Called when the last one stops following it (for example: pause the
  /// socket).
  @protected
  void onIdle() {}
}

/// Sets the opt-in mixins' flags; out of line so creating a plain store
/// stays one type test. Each flag is set by a method of its own mixin:
/// dart2js analyses every function the app can reach, also code behind a
/// type test it later finds always false, so a flag set here directly made
/// `_storeHooksUsed` / `_persistUndoUsed` look possibly set in every web
/// app. A mixin's own method is linked only with a class that uses it.
@pragma('vm:never-inline')
void _optIn(_StoreCore<Object?> store) {
  if (store is Persist) store._persistOptIn();
  if (store is Undo) store._undoOptIn();
  if (store is StoreHooks) store._hooksOptIn();
}

/// Non-null once a store class with [StoreHooks] was created. Stays null
/// in an app without one, so both compilers (AOT and dart2js) drop the
/// hook calls.
bool? _storeHooksUsed;

/// Non-null once a store with [Persist] or [Undo] was created (see
/// [_storeHooksUsed]).
bool? _persistUndoUsed;

// ---- Custom equality ----

/// Custom equality given to `Cell(..., equals: ...)` or
/// `Derived(..., equals: ...)`, kept outside the object.
/// Created by the first one, so an app that never gives `equals` links
/// none of this.
Expando<Function>? _customEquals;

/// Non-null once a custom `equals` was given ([_useEquals]). Set from
/// the `equals` value itself (its type, so nothing is kept alive): dart2js
/// reads `_useEquals` in every app (the `Cell` constructor calls it behind
/// `equals != null`), and only a value that flows from `equals`, which is
/// always null in an app that gives none, lets it see that [_vetting]
/// stays false there.
Object? _equalsGiven;

void _useEquals(_Base<Object?> source, Function equals) {
  (_customEquals ??= Expando('lucia.equals'))[source] = equals;
  _equalsGiven ??= equals.runtimeType;
  if (source._bits & _hookFlag == 0) source._bits += _hookFlag;
}

// ---- Global interceptors ----

/// A function that sees every whole-state change of every store before it
/// happens, given to [Lucia.addInterceptor]. Return [next] to allow the
/// change, another value of the store's state type to rewrite it, or
/// [previous] to block it.
typedef LuciaInterceptor =
    Object? Function(Readable<Object?> store, Object? previous, Object? next);

/// Null while there are none (see [_storeHooksUsed] for why).
List<LuciaInterceptor>? _interceptors;

/// Whether any interceptor is registered; part of `_slowSet`, so stores
/// keep their fast path while none is.
bool _intercepting = false;

Disposable _addInterceptor(LuciaInterceptor interceptor) {
  _interceptors = [...?_interceptors, interceptor];
  _intercepting = true;
  _refreshSlowSet();
  return _DisposeCallback(() => _removeInterceptor(interceptor));
}

void _removeInterceptor(LuciaInterceptor interceptor) {
  final kept = [
    for (final i in _interceptors ?? const <LuciaInterceptor>[])
      if (!identical(i, interceptor)) i,
  ];
  if (kept.length == (_interceptors?.length ?? 0)) return;
  _interceptors = kept.isEmpty ? null : kept;
  _intercepting = kept.isNotEmpty;
  _refreshSlowSet();
}

/// Whether `_vet` can do more than `==`: an interceptor, a store class
/// with [StoreHooks] or a custom `equals` exists. False in an app that
/// uses none of them, so the compiler drops `_vet`.
bool get _vetting =>
    _interceptors != null || _storeHooksUsed != null || _equalsGiven != null;

/// Returned by `_vet` when a change must not happen.
final Object _skipChange = Object();

extension _StoreHooking<T> on _StoreCore<T> {
  /// Runs interceptors, the store's [StoreHooks.intercept] and its
  /// equality on a proposed change: the value to take, or [_skipChange].
  Object? _vet(T previous, T next) {
    var value = next;
    // The undo / redo step itself, not changes made while it notifies.
    final exempt = identical(this, _exemptStore) && _version == _exemptVersion;
    if (_intercepting && !exempt) {
      for (final interceptor in _interceptors ?? const <LuciaInterceptor>[]) {
        final result = interceptor(this, previous, value);
        if (result is! T) {
          throw StateError(
            'Lucia: an interceptor returned ${result.runtimeType} for '
            '${luciaShownType(this)}, whose state is $T. Return next, previous or '
            'another $T.',
          );
        }
        value = result;
      }
    }
    final self = this;
    if (self is StoreHooks<T>) {
      if (!exempt) value = self.intercept(previous, value);
      return self.equals(previous, value) ? _skipChange : value;
    }
    final table = _bits & _hookFlag != 0 ? _customEquals : null;
    final equals = table?[this];
    if (equals != null) {
      return (equals as bool Function(T, T))(previous, value)
          ? _skipChange
          : value;
    }
    return previous == value ? _skipChange : value;
  }

  /// [StoreHooks.onActive] / [StoreHooks.onIdle] for a store with hooks.
  /// (A mixin applied in an app library cannot override `_Base`'s private
  /// listener hooks, so the store calls these.)
  void _listenersHook({required bool active}) {
    final self = this;
    if (self is! StoreHooks<T>) return;
    active ? self.onActive() : self.onIdle();
  }

  /// After an accepted change of a store with hooks.
  void _changedHooks(T previous, T next) {
    final self = this;
    if (self is StoreHooks<T>) {
      try {
        self.onChange(previous, next);
      } catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }

  /// Notifies listeners although the state object is the same: for state
  /// changed in place. Reported as a change whose previous and next are
  /// the current state.
  void _forceNotify() {
    if (_disposed) {
      assert(_debugChangedAfterDispose(this));
      return;
    }
    if (_cancelledLive > 0 && _inCancelledRun()) return;
    if (_traveling) return;
    if (_persists) (this as Persist<T>)._restore();
    if (Lucia._actionRule != null) _checkAction();
    _bits += _versionStep;
    _tick();
    if (_persists) (this as Persist<T>)._scheduleSave();
    if (_reportable) {
      if (_reporting) {
        final now = _saved;
        _report(now, now, null, 'notify');
      } else if (_crumbing) {
        _crumb(null, 'notify');
      }
    }
    _notify();
  }
}

/// Calls a store's [StoreHooks.onError] after the observer heard about it.
void _hookError(
  _StoreCore<Object?>? store,
  String method,
  Object error,
  StackTrace stackTrace,
) {
  if (store is StoreHooks<Object?>) {
    try {
      store.onError(method, error, stackTrace);
    } catch (hookError, hookStack) {
      Zone.current.handleUncaughtError(hookError, hookStack);
    }
  }
}

// ---- Default concurrency of async actions ----

/// How a store's async `action(...)` calls with the same name run when one
/// is still running. Set app-wide with [Lucia.defaultConcurrency].
enum Concurrency {
  /// Every call runs at once, side by side (the default).
  concurrent,

  /// Calls run one after another, in call order.
  sequential,

  /// A call made while one runs is dropped: it gets the running call's
  /// future.
  droppable,

  /// A new call cancels the running one: the cancelled call can no longer
  /// change any store, so only the latest call's result is kept.
  restartable,
}

Concurrency _defaultConcurrency = Concurrency.concurrent;

/// The running or queued async calls of one action name of one store.
final class _ActionLane {
  Future<Object?>? last;
  _Run? run;
}

final Expando<Map<String, _ActionLane>> _actionLanes = Expando(
  'lucia.actionLanes',
);

/// Thrown and caught inside a sequential lane only.
final Object _laneTurn = Object();

/// Runs the async action [body] of [store] under [mode].
/// [body] already runs in the action's zone; this adds the task run.
R _laneAction<R>(
  _StoreCore<Object?> store,
  String name,
  R Function() body,
  Concurrency mode,
) {
  final lanes = _actionLanes[store] ??= {};
  final lane = lanes[name] ??= _ActionLane();

  R start() {
    final run = _Run(name);
    store._more.runs.add(run);
    lane.run = run;
    final R result;
    try {
      result = runZoned(body, zoneValues: {_runKey: run});
    } catch (_) {
      store._extras?.runs.remove(run);
      rethrow;
    }
    unawaited(
      _settled(
        result as Future<Object?>,
      ).whenComplete(() => store._extras?.runs.remove(run)),
    );
    return result;
  }

  void track(Future<Object?> future) {
    lane.last = future;
    unawaited(
      _settled(future).whenComplete(() {
        if (identical(lane.last, future)) lane.last = null;
      }),
    );
  }

  final running = lane.last;
  switch (mode) {
    case Concurrency.droppable:
      if (running is R) return running as R;
    case Concurrency.restartable:
      lane.run
        ?..superseded = true
        ..cancel();
    case Concurrency.sequential:
      if (running != null && running is R) {
        // `whenComplete` and `catchError` keep the running future's own
        // type, so the queued call returns the action's exact future type.
        final queued = running.whenComplete(() => throw _laneTurn).catchError((
          Object _,
        ) {
          if (!store._disposed) return start() as Object;
          // Disposed while this call waited: its body does not run.
          // It completes with null, or fails when its type has none.
          final skipped = Future<Null>.value();
          if (skipped is R) return skipped as Object;
          throw StateError(
            '${luciaShownType(store)} was disposed before the queued '
            'action "$name" could run.',
          );
        }, test: (error) => identical(error, _laneTurn));
        track(queued);
        return queued as R;
      }
    case Concurrency.concurrent:
      return start();
  }
  final result = start();
  track(result as Future<Object?>);
  return result;
}

// ---- Session import ----

TransitionLog _importLog(
  List<Object?> json,
  Iterable<Readable<Object?>> stores,
  int limit,
) {
  final byLabel = <String, _StoreCore<Object?>>{};
  final byType = <String, _StoreCore<Object?>>{};
  for (final store in stores) {
    if (store is! _StoreCore<Object?>) continue;
    final label = store.label;
    if (label != null) byLabel.putIfAbsent(label, () => store);
    byType.putIfAbsent('${luciaShownType(store)}', () => store);
  }
  final log = TransitionLog(limit: limit);
  var first = true;
  for (final item in json) {
    if (item is! Map) continue;
    final label = item['label'];
    final store =
        (label is String ? byLabel[label] : null) ?? byType[item['store']];
    if (store == null) continue;
    final (okPrevious, previous) = _importValue(
      store,
      item['previous'],
      item['previousAsync'],
    );
    final (okNext, next) = _importValue(store, item['next'], item['nextAsync']);
    if (!okPrevious || !okNext) continue;
    final seq = item['seq'];
    if (first && seq is int) log._dropped = seq;
    first = false;
    final time = item['time'];
    log._entries.add(
      Transition<Object?>(
        store: store,
        method: '${item['method'] ?? '<unknown>'}',
        previous: previous,
        next: next,
        time:
            (time is String ? DateTime.tryParse(time) : null) ?? DateTime.now(),
        data: item['data'],
      ),
    );
    if (log._entries.length > limit) {
      log._entries.removeAt(0);
      log._dropped++;
    }
  }
  return log;
}

/// [json] as a state of [store]: through `fromJson` for a [Persist] store,
/// else typed by `_importable` (a decoded list or map as the store's own
/// collection type); `(false, null)` when it is not a state of that store.
/// A [PersistedAsyncStore] value is rebuilt from its exported [asyncKind]
/// instead, without `fromJson`'s mark on the live store.
(bool, Object?) _importValue(
  _StoreCore<Object?> store,
  Object? json, [
  Object? asyncKind,
]) {
  final Object? value;
  try {
    value = switch (store) {
      PersistedAsyncStore<Object?>() => store._logImport(json, asyncKind),
      Persist() => store.fromJson(json),
      _ => store._importable(json),
    };
  } catch (_) {
    return (false, null);
  }
  return store._accepts(value) ? (true, value) : (false, null);
}
