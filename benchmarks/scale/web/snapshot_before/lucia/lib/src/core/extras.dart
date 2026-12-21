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
  Cell(super.initial, {super.label});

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

  /// The value: reading subscribes like [state], writing is [set]
  /// (FR-38), so `count.value++` works.
  T get value => state;
  set value(T value) => set(value);

  /// The value's text; reading it inside a `Watch` subscribes (FR-38), so
  /// `Text('$count')` stays current.
  @override
  String toString() => '$state';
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
    String? label,
  }) : _toJson = toJson,
       _fromJson = fromJson,
       super(initial, label: label) {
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
        _reportError(error, stackTrace, _nameFrom(name, trace));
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
  /// Creates a family that builds members with [create].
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
    for (final member in _members.values.toList().reversed) {
      if (member is Disposable) member.dispose();
    }
    _members.clear();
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
mixin Undo<T> on Store<T> {
  final List<T> _past = [];
  final List<T> _future = [];
  bool _replaying = false;

  /// How many past states are kept. Override to change.
  int get historyLimit => 100;

  /// Whether [undo] would do something. Tracked like `state` in a Watch.
  bool get canUndo {
    _current?._read(this);
    return _past.isNotEmpty;
  }

  /// Whether [redo] would do something. Tracked like `state` in a Watch.
  bool get canRedo {
    _current?._read(this);
    return _future.isNotEmpty;
  }

  /// Goes back one state.
  void undo() {
    if (_past.isEmpty || _disposed) return;
    final target = _past.removeLast();
    _future.add(_value);
    _replay(target, 'undo');
  }

  /// Goes forward one undone state.
  void redo() {
    if (_future.isEmpty || _disposed) return;
    final target = _future.removeLast();
    _past.add(_value);
    _replay(target, 'redo');
  }

  /// Forgets all history.
  void clearHistory() {
    _past.clear();
    _future.clear();
  }

  void _replay(T target, String name) {
    _replaying = true;
    _actionExempt++;
    try {
      _set(target, name);
    } finally {
      _actionExempt--;
      _replaying = false;
    }
  }

  void _record(T previous) {
    if (_replaying) return;
    _past.add(previous);
    if (_past.length > historyLimit) _past.removeAt(0);
    _future.clear();
  }
}
