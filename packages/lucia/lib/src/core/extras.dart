part of '../core.dart';

/// A ready-made store for one value that anyone may set (FR-16).
///
/// ```dart
/// final count = Cell(0);
/// count.set(count.state + 1);
/// ```
final class Cell<T> extends Store<T> {
  /// Creates a cell holding [initial]; [label] names it in DevTools (see
  /// [label]).
  ///
  /// [equals] decides when a new value counts as the same as the current
  /// one (the change is then skipped); default `==`:
  /// `Cell(user, equals: (a, b) => a.id == b.id)`.
  ///
  /// On dart2wasm every cell is a [_IntCell]: the same cell, made with
  /// one class so `set` is a direct call, and with an int kept unboxed
  /// (see there). It is a `Cell<T>` (`is` checks hold) with the same
  /// behaviour; only `runtimeType` names the private class. (Overriding
  /// `runtimeType` gives dart2wasm a dispatch-table row as wide as every
  /// class in the app, about 35-45 KB of heap in a small Flutter app.)
  factory Cell(
    T initial, {
    String? label,
    bool Function(T previous, T next)? equals,
  }) {
    // A conditional expression, not `if`: the whole-program analysis then
    // sees only one of the two classes made, so `cell.set(v)` has one
    // target on dart2wasm (a direct, inlined call).
    // `identical(T, int)`: a reference compare; a `T` that is `int` but
    // not that object only falls back to [_IntCell] (same behaviour).
    return _isWasm
        ? (identical(T, int)
              ? _IntCellInt._make(initial as int, label, equals) as Cell<T>
              : _IntCell<T>(initial, label: label, equals: equals))
        : Cell<T>._(initial, label: label, equals: equals);
  }

  @pragma('vm:prefer-inline')
  Cell._(
    super.initial, {
    super.label,
    bool Function(T previous, T next)? equals,
  }) {
    if (equals != null) _useEquals(this, equals);
  }

  /// Replaces the value. Public, unlike [Store.set] (FR-31). A change
  /// made outside any store method (app code, a test) is reported with
  /// the method name `set`.
  @override
  @pragma('vm:prefer-inline')
  void set(T value) => _set(value, null, 'set');

  /// Replaces the value with `change(value)`. Public, unlike
  /// [Store.update] (FR-31). Made outside any store method, the change is
  /// reported with the method name `update`.
  @override
  void update(T Function(T state) change) => _updateCell(change);

  /// Notifies everyone who follows this cell although the value object
  /// stayed the same: after changing a mutable value in place. Public,
  /// unlike [Store.notify].
  @override
  void notify() => _forceNotify();

  /// The value: reading subscribes like [state], writing is [set]
  /// (FR-38), so `count.value++` works.
  T get value => state;

  // Out of line: `cell.value = x` in app code is one call to here (which
  // holds [set]'s inlined fast path once) instead of a copy of that fast
  // path at every assignment, about 0.4 KB of app code each. [set] itself
  // stays inlined. Web only: on the VM (AOT) the inlined setter is about
  // 0.3 ns faster per write, and AOT size still wins without the saving.
  @pragma('dart2js:never-inline')
  set value(T value) => set(value);

  /// The value's text; reading it inside a `Watch` subscribes (FR-38), so
  /// `Text('$count')` stays current.
  @override
  String toString() => '$state';
}

/// True when compiled by dart2wasm (false on the VM, dart2js and AOT, so
/// [_IntCell] is tree-shaken from those builds).
const bool _isWasm = bool.fromEnvironment('dart.tool.dart2wasm');

/// True when compiled by dart2js (on JS an int and a double are the same
/// number, so `identical(0, 0.0)` holds; false on the VM and dart2wasm).
const bool _isJs = identical(0, 0.0);

/// The type Lucia shows in names, logs and messages: `Cell<T>` for the
/// dart2wasm cell ([_IntCell], as the user wrote it), else
/// [Object.runtimeType]. On the VM and dart2js it is `o.runtimeType`.
/// Not exported (flutter_lucia's debug checks use it).
@pragma('vm:prefer-inline')
@pragma('dart2js:prefer-inline')
Type luciaShownType(Object? o) =>
    _isWasm && o is _IntCell ? o._cellType : o.runtimeType;

/// What every `Cell(...)` makes on dart2wasm. Two reasons:
///
/// * One class: with no other `Cell` class made by the factory, the
///   compiler sees a single target for `cell.set(v)` and calls it
///   directly (inlined) instead of through the dispatch table. App code
///   that also makes a [PersistedCell] gets the table call back.
/// * An unboxed int slot: dart2wasm keeps a value of a generic type `T`
///   as a heap object, so every `set` of an int allocated a box (about
///   3 ns, plus GC). An int is kept in [_iv] and boxed only when someone
///   reads it (`state`, `peek`, a change callback, a report): `_value` is
///   the truth while [_dirtyFlag] is clear and [_iv] is the truth while it is
///   set. Anything that reads `_value` calls [_sync] first.
///
/// Behaviour is the same as [Cell]: the int fast path is [_set]'s fast
/// path, and every other case (other types, hooks, interceptors,
/// batching, undo, reports, action rules, disposed, traveling) goes
/// through [_set] / [_setSlow] after [_sync].
final class _IntCell<T> extends Cell<T> {
  _IntCell(super.initial, {super.label, super.equals})
    : _intOk = initial is int,
      super._();

  int _iv = 0;

  /// Whether `T` accepts an int, known because the initial value was one.
  /// Lets [set] skip the `value is T` check for ints.
  final bool _intOk;

  /// The type Lucia shows for this cell: `Cell<T>`, as the user wrote
  /// it (see [luciaShownType]).
  Type get _cellType => Cell<T>;

  @pragma('wasm:prefer-inline')
  void _sync() {
    final bits = _bits;
    if (bits & _dirtyFlag != 0) {
      final Object self = this;
      if (self is _IntCellInt) {
        self._syncInt();
      } else {
        _value = _iv as T;
      }
      _bits = bits - _dirtyFlag;
    }
  }

  @override
  T get peek {
    _sync();
    return _value;
  }

  @override
  T get state {
    _sync();
    return super.state;
  }

  // Inlined: at a `Cell<int>` call site the int argument is boxed only to
  // be passed in; inlined, `value is int` and the unboxing fold away and
  // the box is never made. The parameter is `Object?` (a private override
  // may widen it) so no implicit `value is T` check is compiled in front
  // of the inlined body; the check is made explicitly instead: skipped for
  // an int when `T` is known to accept ints ([_intOk]), else `value as T`
  // throws the same TypeError a wrong value always throws.
  @override
  @pragma('wasm:prefer-inline')
  void set(Object? value) {
    if (value is int && _intOk) {
      _setInt(value);
    } else {
      _setOther(value as T);
    }
  }

  @pragma('wasm:never-inline')
  void _setOther(T value) {
    _sync();
    _set(value, null, 'set');
  }

  @pragma('wasm:prefer-inline')
  void _setInt(int value) {
    final bits = _bits;
    if (_slowSet || bits & _slowMask != 0) {
      _setIntSlow(value);
      return;
    }
    var b = bits;
    if (b & _dirtyFlag != 0) {
      if (_iv == value) return;
    } else {
      // A [_IntCellInt] is clean only just after a generic path: compared
      // out of line, so the inlined fast path never loads the boxed
      // `_value` (dart2wasm otherwise computes both arms as a `select`,
      // two dependent loads per change).
      if (this is _IntCellInt) {
        if (_sameAsValue(value)) return;
      } else {
        final previous = _value;
        if (previous is int) {
          if (previous == value) return;
        } else if (previous == value) {
          return;
        }
      }
      b += _dirtyFlag;
      _bits = b;
    }
    _iv = value;
    // Only trackers compare versions, and a tracker flags a source
    // ([_readFlag]) before it first records its version: a cell no
    // tracker has read needs no version bump and no [_tick].
    if (b & _readFlag != 0) {
      _bits = b + _versionStep;
      _wasmClockNow++;
    }
    _notifyUnbatched();
  }

  @pragma('wasm:never-inline')
  bool _sameAsValue(int value) {
    final previous = _value;
    return previous is int ? previous == value : previous == value;
  }

  @pragma('wasm:never-inline')
  void _setIntSlow(int value) {
    _sync();
    _setSlow(value as T, null, 'set');
  }

  @override
  void update(T Function(T state) change) {
    _prepare();
    _sync();
    final T next;
    try {
      next = change(_value);
    } catch (error, stackTrace) {
      if (!_wasReported(error, stackTrace)) {
        _reportError(error, stackTrace, null, 'update');
      }
      rethrow;
    }
    _sync(); // `change` may have set this cell
    _set(next, null, 'update');
  }

  @override
  void _replaceForTest(T value) {
    _sync();
    super._replaceForTest(value);
  }

  @override
  void _travelTo(Object? value) {
    _sync();
    super._travelTo(value);
  }
}

/// The dart2wasm cell for `Cell<int>` (made when `T` is exactly `int`).
///
/// [_IntCell] reads a set int back as a `T`: `_iv as T` is a full type
/// check plus a box stored into the old cell (write barrier), about 5 ns
/// per change that a listener reads. Here `T` is `int`, so [state] and
/// [peek] return [_iv] with no check and nothing stored; where the call
/// has one target (an app whose cells are all `Cell<int>`) the read is
/// inlined and the box folds away. Same behaviour as [_IntCell]: only
/// the class differs ([luciaShownType] still shows `Cell<int>`).
final class _IntCellInt extends _IntCell<int> {
  _IntCellInt(super.initial, {super.label});

  // `equals` is given after construction: the factory's
  // `bool Function(T, T)` is then not cast to `bool Function(int, int)`.
  static _IntCellInt _make(int initial, String? label, Function? equals) {
    final cell = _IntCellInt(initial, label: label);
    if (equals != null) _useEquals(cell, equals);
    return cell;
  }

  /// [_IntCell._sync] for this class: `this` is a `_IntCell<int>`, so the
  /// store needs no type check.
  @pragma('wasm:prefer-inline')
  void _syncInt() {
    _value = _iv;
  }

  @override
  int get peek => _bits & _dirtyFlag != 0 ? _iv : _value;

  @override
  @pragma('wasm:prefer-inline')
  int get state {
    assert(_current != null || _debugReadUntracked(this));
    _current?._read(this);
    // An `int` local: the box is made only at the return, where an
    // inlined caller's unboxing removes it.
    final int v = _bits & _dirtyFlag != 0 ? _iv : _value;
    return v;
  }
}

/// A [Cell] whose value is saved under [persistKey] in [Lucia.storage]
/// and restored when it is first read (FR-26): one saved value inside a
/// store that also holds state that is not saved.
///
/// ```dart
/// class TodoStore extends Store<List<Todo>> {
///   TodoStore() : super(const []);
///   final doneCount = PersistedCell('todo.doneCount', 0);
/// }
/// ```
///
/// It saves and restores like a store `with Persist`: after a change, in
/// a microtask (several changes in a row are saved once); unreadable saved
/// data falls back to [initial] and is reported as `<restore>`.
///
/// `bool`, `int`, `double`, `num` and `String` values (nullable too) need
/// nothing else. For any other type give [fromJson], and [toJson] unless
/// the value is already JSON (maps, lists, strings, numbers, bools, null):
///
/// ```dart
/// final tags = PersistedCell<List<String>>('tags', const [],
///     fromJson: (json) => [for (final t in json! as List) t as String]);
/// ```
///
/// [version] and [migrate] (one step per call, from the saved version to
/// the next; return null to drop the data), [maxAge] and [expiresAt] work
/// as `persistVersion`, `migrate`, `persistMaxAge` and `persistExpiresAt`
/// do on [Persist].
final class PersistedCell<T> extends Cell<T> with Persist<T> {
  /// Creates a cell saved under [persistKey], holding [initial] until a
  /// saved value is read. Throws an [ArgumentError] when [fromJson] is
  /// missing for a type that is not `bool`, `int`, `double`, `num` or
  /// `String`.
  PersistedCell(
    this.persistKey,
    T initial, {
    Object? Function(T value)? toJson,
    T Function(Object? json)? fromJson,
    int version = 1,
    Object? Function(int fromVersion, Object? json)? migrate,
    Duration? maxAge,
    DateTime? Function(T value)? expiresAt,
    String? label,
  }) : _toJson = toJson,
       _fromJson = fromJson,
       _saveVersion = version,
       _migrate = migrate,
       _maxAge = maxAge,
       _expiresAt = expiresAt,
       super._(initial, label: label) {
    if (version < 1) {
      throw ArgumentError.value(version, 'version', 'must be 1 or more');
    }
    if (fromJson == null && !_isJsonScalar<T>()) {
      throw ArgumentError(
        'PersistedCell<$T> needs fromJson: (and toJson: unless the value '
        'is already JSON); only bool, int, double, num and String values '
        'are read back without it.',
      );
    }
  }

  @override
  final String persistKey;

  final Object? Function(T value)? _toJson;
  final T Function(Object? json)? _fromJson;
  final int _saveVersion;
  final Object? Function(int fromVersion, Object? json)? _migrate;
  final Duration? _maxAge;
  final DateTime? Function(T value)? _expiresAt;

  @override
  int get persistVersion => _saveVersion;

  @override
  Object? migrate(int fromVersion, Object? json) =>
      _migrate?.call(fromVersion, json);

  @override
  Duration? get persistMaxAge => _maxAge;

  @override
  DateTime? persistExpiresAt(T state) => _expiresAt?.call(state);

  @override
  Object? toJson(T state) {
    final convert = _toJson;
    return convert == null ? state : convert(state);
  }

  @override
  T fromJson(Object? json) {
    final convert = _fromJson;
    if (convert != null) return convert(json);
    // JSON written on the web stores 2.0 as 2.
    if (json is int && <T>[] is List<double?> && <T>[] is! List<int?>) {
      return json.toDouble() as T;
    }
    return json as T;
  }
}

/// Whether [T] is `bool`, `num` (`int`, `double`) or `String`, nullable or
/// not: a JSON value of that type is the value itself.
bool _isJsonScalar<T>() =>
    <T>[] is List<num?> || <T>[] is List<String?> || <T>[] is List<bool?>;

/// `0.cell`, `''.cell`, `<Item>[].cell`: a [Cell] holding this value
/// (FR-38). For a nullable cell write `Cell<User?>(null)`.
extension CellOf<T> on T {
  /// A new [Cell] holding this value.
  Cell<T> get cell => Cell<T>(this);
}

/// Fields of a store, made and disposed with it in one step: inside a
/// store, `late final filter = cell(Filter.all);` is the same as
/// `late final filter = own(Cell(Filter.all));`.
///
/// ```dart
/// class TodoStore extends Store<List<String>> {
///   TodoStore() : super(const []);
///   late final filter = cell('all');
///   late final saving = mutation<void>();
///   late final visits = persistedCell('todo.visits', 0);
/// }
/// ```
///
/// For other helpers a store keeps (`Derived`, `AsyncCell`, ...) use
/// `own`. A store member with the same name wins over these.
extension StoreFields<S extends Store<Object?>> on S {
  /// A [Cell] holding [initial], disposed with this store.
  @protected
  Cell<V> cell<V>(V initial, {String? label}) =>
      own(Cell<V>(initial, label: label));

  /// A [Mutation], disposed with this store.
  @protected
  Mutation<R> mutation<R>({String? event, String? label}) =>
      own(Mutation<R>(event: event, label: label));

  /// A [PersistedCell] saved under [key], disposed with this store. The
  /// arguments are those of [PersistedCell.new].
  @protected
  PersistedCell<V> persistedCell<V>(
    String key,
    V initial, {
    Object? Function(V value)? toJson,
    V Function(Object? json)? fromJson,
    int version = 1,
    Object? Function(int fromVersion, Object? json)? migrate,
    Duration? maxAge,
    DateTime? Function(V value)? expiresAt,
    String? label,
  }) => own(
    PersistedCell<V>(
      key,
      initial,
      toJson: toJson,
      fromJson: fromJson,
      version: version,
      migrate: migrate,
      maxAge: maxAge,
      expiresAt: expiresAt,
      label: label,
    ),
  );
}

/// The status of a one-off action such as submit or pay (FR-23):
/// `null` = idle, [AsyncLoading] = running, [AsyncData] = done,
/// [AsyncError] = failed.
///
/// ```dart
/// final pay = Mutation<Receipt>();
/// onPressed: () => pay.run(() => api.pay(cart)),
/// ```
final class Mutation<T> extends Store<Async<T>?> {
  /// Creates an idle mutation. With [event], each run sends the analytics
  /// events `<event>_started`, `<event>_done` and `<event>_failed` (with
  /// the error type) (FR-47). [label] names it in DevTools (see [label]).
  Mutation({this.event, super.label}) : super(null);

  /// The analytics event name, or null for none.
  final String? event;

  /// Whether no run has started since creation or [reset].
  bool get isIdle => state == null;

  /// Whether a run is in progress.
  bool get isRunning => state is AsyncLoading<T>;

  /// What the last run threw, or null when it did not fail (also while a
  /// new run is in progress, and when idle). With [isRunning] and
  /// [isIdle], a screen can show every state without the `Async` classes:
  ///
  /// ```dart
  /// pay.isRunning ? spinner : Text(pay.error == null ? 'Pay' : 'Retry')
  /// ```
  Object? get error => state?.error;

  /// Runs [action] unless a run is already in progress (double taps are
  /// dropped). Failure becomes [AsyncError] and goes to the observer; it is
  /// not rethrown.
  Future<void> run(FutureOr<T> Function() action) {
    final name = _nameNow();
    final trace = _traceNow();
    return droppable(run, () async {
      _set(AsyncLoading<T>(), name);
      final event = this.event;
      if (event != null) Lucia.track('${event}_started');
      try {
        final value = await action();
        _set(AsyncData<T>(value), name);
        if (event != null && !_disposed) Lucia.track('${event}_done');
      } catch (error, stackTrace) {
        final run = Zone.current[_runKey];
        if (_disposed || (run is _Run && run.cancelled)) return;
        _set(AsyncError<T>(error, stackTrace), name);
        if (event != null) {
          Lucia.track('${event}_failed', {'error': '${error.runtimeType}'});
        }
        if (!_wasReported(error, stackTrace)) {
          _reportError(error, stackTrace, _nameFrom(name, trace));
        }
      }
    });
  }

  /// Back to idle.
  void reset() => _set(null, 'reset');
}

/// One instance per key, created on first use (FR-22).
///
/// ```dart
/// final products = Family<String, ProductStore>(ProductStore.new);
/// products['p1'].refresh();
/// ```
///
/// Inside a `Scope`, registering a one-parameter factory gives the same
/// behaviour through `context.of<ProductStore>('p1')`.
final class Family<K, S extends Object> implements Disposable {
  /// Creates a family that builds members with the given function.
  Family(this._create);

  final S Function(K key) _create;
  final Map<K, S> _members = {};
  bool _disposed = false;

  /// The member for [key], created on first use.
  S operator [](K key) {
    if (_disposed) throw StateError('Family<$K, $S> was disposed.');
    return _members.putIfAbsent(key, () => _create(key));
  }

  /// Keys that currently have a member.
  Iterable<K> get keys => _members.keys;

  /// Whether [key] currently has a member.
  bool contains(K key) => _members.containsKey(key);

  /// Disposes and forgets the member for [key], if any.
  void evict(K key) {
    final member = _members.remove(key);
    if (member is Disposable) member.dispose();
  }

  /// Disposes every member.
  @override
  void dispose() {
    _disposed = true;
    final members = _members.values.toList().reversed;
    _members.clear();
    // Every member is disposed even when one throws; the first error is
    // thrown again afterwards, later ones go to the zone.
    Object? firstError;
    StackTrace? firstTrace;
    for (final member in members) {
      if (member is! Disposable) continue;
      try {
        member.dispose();
      } catch (error, stackTrace) {
        if (firstError == null) {
          firstError = error;
          firstTrace = stackTrace;
        } else {
          Zone.current.handleUncaughtError(error, stackTrace);
        }
      }
    }
    if (firstError != null) {
      Error.throwWithStackTrace(firstError, firstTrace!);
    }
  }
}

/// Adds undo / redo to a store (FR-27).
///
/// ```dart
/// class Editor extends Store<String> with Undo<String> {
///   Editor() : super('');
/// }
/// editor.undo();
/// ```
mixin Undo<T> on Store<T> implements _OptIn {
  /// See [_optIn].
  void _undoOptIn() {
    _bits += _undoFlag;
    _persistUndoUsed = true;
  }

  final List<T> _past = [];
  final List<T> _future = [];
  bool _replaying = false;

  /// Followed by readers of [canUndo] / [canRedo], so [clearHistory]
  /// updates them without a change of state. Made by the first such read.
  Atom? _historyAtom;

  /// How many past states are kept. Override to change.
  int get historyLimit => 100;

  /// Whether [state] is kept in the history, so [undo] can return to it.
  /// Override to skip passing states (replay_bloc `shouldReplay`):
  ///
  /// ```dart
  /// @override
  /// bool keepInHistory(Async<List<Item>> state) => state is! AsyncLoading;
  /// ```
  bool keepInHistory(T state) => true;

  /// Whether [undo] would do something. Tracked like `state` in a Watch.
  bool get canUndo {
    _readHistory();
    return _past.isNotEmpty;
  }

  /// Whether [redo] would do something. Tracked like `state` in a Watch.
  bool get canRedo {
    _readHistory();
    return _future.isNotEmpty;
  }

  void _readHistory() {
    final tracker = _current;
    if (tracker == null) return;
    tracker._read(this);
    (_historyAtom ??= Atom()).reportRead();
  }

  /// Goes back one state.
  void undo() => _moveHistory(_past, _future, 'undo');

  /// Goes forward one undone state.
  void redo() => _moveHistory(_future, _past, 'redo');

  /// Sets the last state of [from], keeping the current one on [to].
  void _moveHistory(List<T> from, List<T> to, String name) {
    if (from.isEmpty || _disposed) return;
    // A change that would be refused (time travel, a cancelled run)
    // leaves the history as it is.
    if (_traveling || (_cancelledLive > 0 && _inCancelledRun())) return;
    final current = _value;
    final target = from.removeLast();
    final kept = keepInHistory(current);
    if (kept) to.add(current);
    final version = _version;
    _replay(target, name);
    // Not applied (equal to the current state by `equals`): that step is
    // used up, and the current state is not kept twice.
    if (_version == version) {
      if (kept) to.removeLast();
      // [from] lost a step with no state change: tell canUndo/canRedo.
      _historyAtom?.reportChanged();
    }
  }

  /// Forgets all history.
  void clearHistory() {
    if (_past.isEmpty && _future.isEmpty) return;
    _past.clear();
    _future.clear();
    _historyAtom?.reportChanged();
  }

  void _replay(T target, String name) {
    final savedStore = _exemptStore;
    final savedVersion = _exemptVersion;
    _exemptStore = this;
    _exemptVersion = _version;
    _replaying = true;
    try {
      _set(target, name);
    } finally {
      _exemptStore = savedStore;
      _exemptVersion = savedVersion;
      _replaying = false;
    }
  }

  void _record(T previous) {
    // The replayed step itself (recorded before listeners run): skipped
    // once. A change a listener then makes is recorded as usual.
    if (_replaying) {
      _replaying = false;
      return;
    }
    if (keepInHistory(previous)) {
      _past.add(previous);
      if (_past.length > historyLimit) _past.removeAt(0);
    }
    _future.clear();
  }
}
