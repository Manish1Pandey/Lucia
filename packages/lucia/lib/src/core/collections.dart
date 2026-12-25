part of '../core.dart';

/// The read-only live view a collection cell returns from `state`: the same
/// object before and after a change, so [Derived] compares the owning
/// cell's version instead.
abstract interface class _LiveView {
  int get _ownerVersion;
}

final class _ListView<E> extends UnmodifiableListView<E> implements _LiveView {
  _ListView(this._owner) : super(_owner._value);
  final ListCell<E> _owner;
  @override
  int get _ownerVersion => _owner._version;
}

final class _SetView<E> extends UnmodifiableSetView<E> implements _LiveView {
  _SetView(this._owner) : super(_owner._value);
  final SetCell<E> _owner;
  @override
  int get _ownerVersion => _owner._version;
}

final class _MapView<K, V> extends UnmodifiableMapView<K, V>
    implements _LiveView {
  _MapView(this._owner) : super(_owner._value);
  final MapCell<K, V> _owner;
  @override
  int get _ownerVersion => _owner._version;
}

/// Change-in-place plumbing shared by [ListCell], [SetCell] and [MapCell]
/// (FR-73). The collection itself is `_value`; `state` is a read-only view.
mixin _InPlace<T extends Object> on _StoreCore<T> {
  /// A read-only copy of the contents, for transitions and time travel.
  T _snapshot();

  /// The cached read-only live view returned by `state` and `peek`.
  T get _view;

  /// Replaces the contents with a copy of [contents], keeping the same
  /// collection object (so [_view] stays valid).
  void _assign(T contents);

  /// Whether [other] holds the same contents as now (so `set(other)`
  /// changes nothing). Reads [_value] only: it does not subscribe.
  bool _sameContents(T other);

  /// Whether a change may happen now: not disposed, not from a cancelled
  /// run, not while time traveling; enforces [Lucia.actionRule]. Call it
  /// only once the call is known to change something.
  @pragma('vm:prefer-inline')
  bool _open() => (!_slowSet && !_disposed) || _openSlow();

  @pragma('vm:never-inline')
  bool _openSlow() {
    if (_disposed) {
      assert(_debugChangedAfterDispose(this));
      return false;
    }
    if (_cancelledLive > 0 && _inCancelledRun()) return false;
    if (_traveling) return false;
    if (Lucia._actionRule != null) _checkAction();
    return true;
  }

  /// For a removal that returns what it removed: the change was refused
  /// (see [_open]), so nothing came out. It throws rather than return an
  /// element still there, so a loop such as `while (q.isNotEmpty)
  /// q.removeFirst();` ends instead of spinning forever.
  @pragma('vm:never-inline')
  Never _refusedRemoval() => throw StateError(
    '${luciaShownType(this)}: nothing was removed, because the cell refused '
    'the change (it is disposed, the run that changed it was cancelled, or '
    'time travel shows a past state).',
  );

  /// The contents before a change, when transitions are reported.
  // Out of line, like [_changed]: a collection cell has some 30 mutating
  // members, and inlining these into each would cost kilobytes of app size
  // for one call saved. The hot ones (`add`, `[]=`, `removeLast`) do not
  // call them.
  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  T? _before() =>
      _reportable && _reporting || _bits & _hookFlag != 0 && _wantsBefore(this)
      ? _snapshot()
      : null;

  /// Finishes a change: one version bump, one transition, one notification.
  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _changed(T? before) {
    _bits += _versionStep;
    _tick();
    // `_reportable` first, as in `_setSlow`: in an app that sets no
    // observer, log, logger or crash reporter, both compilers drop the
    // reporting code.
    if (_reportable) {
      if (before != null && _reporting) {
        _report(before, _snapshot(), null);
      } else if (_crumbing) {
        _crumb(null);
      }
    }
    // Change listeners, saving and undo (collection_changes.dart). [before]
    // is null for a cell that only saves: it needs no copy.
    if (_bits & _hookFlag != 0) {
      _emitCollectionChange(this, before);
    } else if (identical(_listOpCell, this)) {
      // The observer dropped the last change listener, so nothing emits:
      // the hint of this change must not stay for a later one.
      _endListHint(this);
    }
    _notify();
  }

  /// Subscribes the running `Watch` / `Derived` / `React`, if any.
  @pragma('vm:prefer-inline')
  void _track() {
    assert(_current != null || _debugReadUntracked(this));
    if (_current != null) _subscribe();
  }

  /// [_track] when something is tracking: out of line, so each of the many
  /// read members stays a null check.
  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  void _subscribe() => _current?._read(this);

  @override
  T get peek => _view;

  @override
  T get _saved => _snapshot();

  @override
  T get state {
    _track();
    return _view;
  }

  /// Replaces the contents with a copy of [value].
  @override
  void set(T value) {
    if (identical(value, _value) ||
        identical(value, _view) ||
        identical(value, this) ||
        _sameContents(value) ||
        !_open()) {
      return;
    }
    if (_intercepting) {
      final vetted = _interceptSet(value);
      if (vetted == null) return;
      value = vetted;
    }
    final before = _before();
    _assign(value);
    _changed(before);
  }

  /// [set] while `Lucia.addInterceptor` interceptors exist (hooks.dart):
  /// the contents they let through, or null when nothing should change.
  @pragma('vm:never-inline')
  @pragma('dart2js:never-inline')
  T? _interceptSet(T value) {
    final vetted = _vet(_snapshot(), value);
    if (identical(vetted, _skipChange)) return null;
    final next = vetted as T;
    if (identical(next, _value) ||
        identical(next, _view) ||
        identical(next, this) ||
        _sameContents(next)) {
      return null;
    }
    return next;
  }

  @override
  void _travelTo(Object? value) {
    if (_disposed) return;
    final before = _bits & _hookFlag != 0 ? _snapshot() : null;
    _assign(value as T);
    _bits += _versionStep;
    _tick();
    if (before != null) _emitCollectionChange(this, before);
    _notify();
  }

  @override
  void _replaceForTest(T value) {
    if (_disposed) return;
    final before = _bits & _hookFlag != 0 ? _snapshot() : null;
    _assign(value);
    _bits += _versionStep;
    _tick();
    if (before != null) _emitCollectionChange(this, before);
    _notify();
  }
}

/// `Store.update` for [ListCell] and [SetCell]: [change] gets the read-only
/// view.
mixin _InPlaceUpdate<T extends Object> on Store<T>, _InPlace<T> {
  /// Replaces the contents with `change(state)`; [change] gets the
  /// read-only view. If it throws, the error is reported and rethrown.
  @override
  void update(T Function(T state) change) {
    final T next;
    try {
      next = change(_view);
    } catch (error, stackTrace) {
      _reportError(error, stackTrace, null);
      rethrow;
    }
    set(next);
  }
}

/// A list that is also a store, changed in place (FR-73).
///
/// ```dart
/// final todos = ListCell<String>();
/// todos.add('milk');          // one change, O(1)
/// Watch((_) => Text('${todos.length}'));
/// ```
///
/// Reading the length, an element or iterating inside a `Watch`, `Derived`
/// or `React` subscribes. Every mutating call is one change (one
/// notification and one transition); a call that changes nothing notifies
/// nothing. Elements are not watched: changing an element object in place
/// is not seen; replace it with `list[i] = changed`.
final class ListCell<E> extends Store<List<E>>
    with
        ListMixin<E>,
        _InPlace<List<E>>,
        _InPlaceUpdate<List<E>>,
        _CollectionExtras<List<E>> {
  /// Creates a list cell holding a copy of [initial].
  ListCell([Iterable<E> initial = const []]) : this._wrap(List<E>.of(initial));

  /// Wraps [items] itself, without a copy.
  ListCell._wrap(List<E> items) : _list = items, super(items);

  /// The cell's list: `_value`, the same object for the cell's whole life.
  /// Its own field, typed for the compiler: `_value` is shared by every
  /// kind of store, so ahead-of-time code calls `List` members on it
  /// through the dispatch table; on this field it knows the list's class
  /// and inlines them (`add` is a few loads and a store, as on a plain
  /// growable list).
  final List<E> _list;

  /// Creates a list cell saved under [persistKey] in [Lucia.storage] and
  /// restored now (from the default storage when `Lucia.storage` is not
  /// set; set it before the cell is made to use another).
  /// Saved contents replace [initial]. Saving works as for `Persist`: after
  /// a change, in a microtask, several changes in a row saved once.
  ///
  /// Elements that are `bool`, `int`, `double`, `num` or `String` need
  /// nothing else. For other elements give [fromJson], and [toJson] unless
  /// the element is already JSON.
  ///
  /// ```dart
  /// final todos = ListCell<Todo>.persisted('todos',
  ///     toJson: (t) => t.toJson(), fromJson: (j) => Todo.fromJson(j! as Map<String, Object?>),
  ///     undo: true);
  /// ```
  ///
  /// [persistVersion], [migrate], [persistMaxAge] and [persistExpiresAt]
  /// work as on `Persist` (migrate gets the whole saved list as JSON).
  /// With [undo] the cell also has [undo], [redo] and [canUndo], keeping up
  /// to [historyLimit] earlier copies of the list.
  factory ListCell.persisted(
    String persistKey, {
    Iterable<E> initial = const [],
    Object? Function(E element)? toJson,
    E Function(Object? json)? fromJson,
    int persistVersion = 1,
    Object? Function(int fromVersion, Object? json)? migrate,
    Duration? persistMaxAge,
    DateTime? Function(List<E> contents)? persistExpiresAt,
    bool undo = false,
    int historyLimit = 100,
  }) {
    _needsFromJson<E>('ListCell', fromJson != null);
    final cell = ListCell<E>._wrap(List<E>.of(initial));
    _hookCollection<List<E>>(
      cell,
      persistKey: persistKey,
      encode: (items) => _jsonList<E>(items, toJson),
      decode: (json) => [
        for (final item in json! as List<Object?>)
          fromJson != null ? fromJson(item) : _scalarFromJson<E>(item),
      ],
      version: persistVersion,
      migrate: migrate,
      maxAge: persistMaxAge,
      expiresAt: persistExpiresAt,
      delta: _listDelta<E>,
      undo: undo,
      historyLimit: historyLimit,
    );
    return cell;
  }

  /// Creates a list cell with [undo] and [redo]: up to [historyLimit]
  /// earlier copies of the list are kept (a change copies the list, so keep
  /// the limit low for very large lists).
  factory ListCell.undoable({
    Iterable<E> initial = const [],
    int historyLimit = 100,
  }) {
    final cell = ListCell<E>._wrap(List<E>.of(initial));
    _hookCollection<List<E>>(
      cell,
      delta: _listDelta<E>,
      undo: true,
      historyLimit: historyLimit,
    );
    return cell;
  }

  @override
  List<E> _snapshot() => List<E>.unmodifiable(_list);

  @override
  late final List<E> _view = _ListView<E>(this);

  @override
  void _assign(List<E> contents) {
    final copy = List<E>.of(contents);
    _list
      ..clear()
      ..addAll(copy);
  }

  @override
  bool _sameContents(List<E> other) {
    final value = _list;
    final length = value.length;
    if (other.length != length) return false;
    for (var i = 0; i < length; i++) {
      if (value[i] != other[i]) return false;
    }
    return true;
  }

  /// [iterable] as a list that stays valid while [_value] changes: a copy
  /// when it is this cell or its view (`addAll(self)` works like `List`).
  List<E> _items(Iterable<E> iterable) {
    if (identical(iterable, this) || identical(iterable, _view)) {
      return List<E>.of(_list);
    }
    return iterable is List<E> ? iterable : iterable.toList();
  }

  /// Whether `_value[start + i] == items[i]` for every i of [items].
  bool _equalAt(int start, List<E> items) {
    final value = _list;
    for (var i = 0; i < items.length; i++) {
      if (value[start + i] != items[i]) return false;
    }
    return true;
  }

  /// Replaces the contents with a copy of [value].
  @override
  void set(List<E> value) => super.set(value);

  // ---- reads ----

  @override
  int get length {
    _track();
    return _list.length;
  }

  @override
  E operator [](int index) {
    _track();
    return _list[index];
  }

  @override
  Iterator<E> get iterator {
    _track();
    return _list.iterator;
  }

  @override
  bool get isEmpty {
    _track();
    return _list.isEmpty;
  }

  @override
  bool get isNotEmpty {
    _track();
    return _list.isNotEmpty;
  }

  @override
  E get first {
    _track();
    return _list.first;
  }

  @override
  E get last {
    _track();
    return _list.last;
  }

  @override
  bool contains(Object? element) {
    _track();
    return _list.contains(element);
  }

  @override
  int indexOf(Object? element, [int start = 0]) {
    _track();
    return element is E ? _list.indexOf(element, start) : -1;
  }

  @override
  List<E> toList({bool growable = true}) {
    _track();
    return _list.toList(growable: growable);
  }

  @override
  List<E> sublist(int start, [int? end]) {
    _track();
    return _list.sublist(start, end);
  }

  @override
  void forEach(void Function(E element) action) {
    _track();
    _list.forEach(action);
  }

  // The walks below subscribe once, then run on the list itself. The
  // inherited `List` versions read `length` and `[i]` through this cell,
  // which subscribes again for every element (about 4x the cost of the
  // walk inside a `Watch`). Same results and errors: the list is the
  // cell's own for life, so a change made during the walk is still seen
  // (`ConcurrentModificationError`, of the list).

  @override
  T fold<T>(T initialValue, T Function(T previousValue, E element) combine) {
    _track();
    return _list.fold(initialValue, combine);
  }

  @override
  E reduce(E Function(E value, E element) combine) {
    _track();
    return _list.reduce(combine);
  }

  @override
  bool every(bool Function(E element) test) {
    _track();
    return _list.every(test);
  }

  @override
  bool any(bool Function(E element) test) {
    _track();
    return _list.any(test);
  }

  @override
  E firstWhere(bool Function(E element) test, {E Function()? orElse}) {
    _track();
    return _list.firstWhere(test, orElse: orElse);
  }

  @override
  E lastWhere(bool Function(E element) test, {E Function()? orElse}) {
    _track();
    return _list.lastWhere(test, orElse: orElse);
  }

  @override
  E singleWhere(bool Function(E element) test, {E Function()? orElse}) {
    _track();
    return _list.singleWhere(test, orElse: orElse);
  }

  @override
  int indexWhere(bool Function(E element) test, [int start = 0]) {
    _track();
    return _list.indexWhere(test, start);
  }

  // ---- changes ----

  @override
  @pragma('vm:prefer-inline')
  void operator []=(int index, E value) {
    if (_list[index] == value) return;
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _setAtSlow(index, value);
      return;
    }
    _list[index] = value;
    _bits += _versionStep;
    _tick();
    _notifyUnbatched();
  }

  @pragma('vm:never-inline')
  void _setAtSlow(int index, E value) {
    if (!_openSlow()) return;
    final before = _before();
    _list[index] = value;
    _changed(before);
  }

  @override
  set length(int newLength) {
    if (_list.length == newLength || !_open()) return;
    final before = _before();
    _list.length = newLength;
    _changed(before);
  }

  @override
  @pragma('vm:prefer-inline')
  void add(E element) {
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _list.add(element);
    _bits += _versionStep;
    // Only a list some tracker has read moves the shared clock (see
    // [_readFlag]): a Derived can depend only on such a list.
    if (_bits & _readFlag != 0) _tick();
    _notifyUnbatched();
  }

  @pragma('vm:never-inline')
  void _addSlow(E element) {
    if (!_openSlow()) return;
    final before = _before();
    _list.add(element);
    _changed(before);
  }

  @override
  void addAll(Iterable<E> iterable) {
    final items = _items(iterable);
    if (items.isEmpty || !_open()) return;
    final before = _before();
    _list.addAll(items);
    _changed(before);
  }

  @override
  void insert(int index, E element) {
    RangeError.checkValueInInterval(index, 0, _list.length, 'index');
    if (!_open()) return;
    final before = _before();
    _list.insert(index, element);
    _hintListOp(this, index, 0, 1);
    _changed(before);
  }

  @override
  void insertAll(int index, Iterable<E> iterable) {
    RangeError.checkValueInInterval(index, 0, _list.length, 'index');
    final items = _items(iterable);
    if (items.isEmpty || !_open()) return;
    final before = _before();
    _list.insertAll(index, items);
    _hintListOp(this, index, 0, items.length);
    _changed(before);
  }

  @override
  void setAll(int index, Iterable<E> iterable) {
    final items = _items(iterable);
    // Range first, like insert: a bad index throws whatever the action rule
    // says. A copy of the platform list throws, so the error is the one a
    // plain List throws on this platform (it differs on the web).
    if (index < 0 || index + items.length > _list.length) {
      List<E>.of(_list).setAll(index, items);
      RangeError.checkValidRange(index, index + items.length, _list.length);
    }
    if (items.isEmpty || _equalAt(index, items) || !_open()) return;
    final before = _before();
    _list.setAll(index, items);
    _changed(before);
  }

  @override
  void setRange(int start, int end, Iterable<E> iterable, [int skipCount = 0]) {
    RangeError.checkValidRange(start, end, _list.length);
    if (start == end) return;
    RangeError.checkNotNegative(skipCount, 'skipCount');
    final source = identical(iterable, this) || identical(iterable, _view)
        ? List<E>.of(_list)
        : iterable;
    // A plain loop, not `skip(...).take(...)`: those pull four iterable
    // classes into every app that has a ListCell.
    final count = end - start;
    final items = <E>[];
    var skipped = 0;
    for (final element in source) {
      if (skipped < skipCount) {
        skipped++;
        continue;
      }
      items.add(element);
      if (items.length == count) break;
    }
    if (items.length < end - start) {
      _list.setRange(start, end, items); // throws "too few" like List
    }
    if (_equalAt(start, items) || !_open()) return;
    final before = _before();
    _list.setRange(start, end, items);
    _changed(before);
  }

  @override
  void fillRange(int start, int end, [E? fill]) {
    RangeError.checkValidRange(start, end, _list.length);
    if (start == end) return;
    var same = true;
    for (var i = start; i < end; i++) {
      if (_list[i] != fill) {
        same = false;
        break;
      }
    }
    if (same || !_open()) return;
    final before = _before();
    _list.fillRange(start, end, fill);
    _changed(before);
  }

  @override
  void replaceRange(int start, int end, Iterable<E> replacements) {
    RangeError.checkValidRange(start, end, _list.length);
    final items = _items(replacements);
    if ((items.length == end - start && _equalAt(start, items)) || !_open()) {
      return;
    }
    final before = _before();
    _list.replaceRange(start, end, items);
    _changed(before);
  }

  @override
  bool remove(Object? element) {
    final index = element is E ? _list.indexOf(element) : -1;
    if (index < 0 || !_open()) return false;
    final before = _before();
    _list.removeAt(index);
    _hintListOp(this, index, 1, 0);
    _changed(before);
    return true;
  }

  @override
  E removeAt(int index) {
    // The platform list checks the range, so the error is the one List
    // throws (IndexError on the VM, RangeError on the web).
    if (index < 0 || index >= _list.length) _list.removeAt(index);
    final removed = _list[index];
    if (!_open()) _refusedRemoval();
    final before = _before();
    _list.removeAt(index);
    _hintListOp(this, index, 1, 0);
    _changed(before);
    return removed;
  }

  @override
  E removeLast() {
    final removed = _list.last; // throws StateError like List
    if (!_slowSet && _bits & (_disposedFlag | _hookFlag) == 0) {
      _list.removeLast();
      _bits += _versionStep;
      _tick();
      _notifyUnbatched();
      return removed;
    }
    if (!_openSlow()) _refusedRemoval();
    final before = _before();
    _list.removeLast();
    _changed(before);
    return removed;
  }

  @override
  void removeRange(int start, int end) {
    RangeError.checkValidRange(start, end, _list.length);
    if (start == end || !_open()) return;
    final before = _before();
    _list.removeRange(start, end);
    _hintListOp(this, start, end - start, 0);
    _changed(before);
  }

  @override
  void removeWhere(bool Function(E element) test) => _removeWhere(test, true);

  @override
  void retainWhere(bool Function(E element) test) => _removeWhere(test, false);

  /// One pass of [test] per element, like `List`; nothing changes (and no
  /// notification) when [test] throws or matches nothing.
  void _removeWhere(bool Function(E element) test, bool removeMatches) {
    final value = _list;
    final keep = <E>[];
    for (final element in value) {
      if (test(element) != removeMatches) keep.add(element);
    }
    if (keep.length == value.length || !_open()) return;
    final before = _before();
    value
      ..setRange(0, keep.length, keep)
      ..length = keep.length;
    _changed(before);
  }

  @override
  void sort([int Function(E a, E b)? compare]) {
    if (_list.length < 2) return;
    // Sorted on a copy: a comparator that throws leaves the list as it
    // was, and an already sorted list notifies nothing.
    _reorder(List<E>.of(_list)..sort(compare));
  }

  @override
  void shuffle([Random? random]) {
    if (_list.length < 2) return;
    _reorder(List<E>.of(_list)..shuffle(random));
  }

  /// Takes [reordered] (same length) as the contents, if it differs.
  void _reorder(List<E> reordered) {
    if (_equalAt(0, reordered) || !_open()) return;
    final before = _before();
    _list.setRange(0, reordered.length, reordered);
    _changed(before);
  }

  @override
  void clear() {
    if (_list.isEmpty || !_open()) return;
    final before = _before();
    _list.clear();
    _changed(before);
  }

  @override
  set first(E value) {
    if (_list.isEmpty) throw StateError('No element'); // like List
    this[0] = value;
  }

  @override
  set last(E value) {
    if (_list.isEmpty) throw StateError('No element'); // like List
    this[_list.length - 1] = value;
  }

  @override
  String toString() {
    _track();
    return '$_list';
  }
}

/// A [ListCell] of `int`s: the same list store (a real `List<int>`, same
/// API and behaviour), with `add`, `[]`, `[]=` and `length` compiled for
/// ints.
///
/// In AOT code a `ListCell<int>.add` has to check each element against
/// the list's type argument (`List<E>` may be a `List<Never>` at run
/// time) and test a generic slot for null. An `IntListCell` keeps its
/// list in a field the compiler knows is exactly a growable `List<int>`,
/// so `add` is the same machine code as a hand-written `List<int>` field:
/// about 6% faster than `ListCell<int>.add` on the work Mac, 20 fewer
/// instructions per append. Use it for long or hot int lists (ids,
/// samples, counters); everything else is a plain [ListCell].
///
/// ```dart
/// final ids = IntListCell([1, 2]);
/// ids.add(3); // notifies once
/// ids[0] = 1; // same value: no notification (FR-02)
/// ```
final class IntListCell extends ListCell<int> {
  /// Creates an int list cell holding a copy of [initial].
  IntListCell([Iterable<int> initial = const []])
    : this._(List<int>.of(initial));

  IntListCell._(List<int> items) : _ints = items, super._wrap(items);

  /// The cell's list (`_value`, the same object: a list cell keeps its
  /// list for life), typed exactly for the compiler.
  final List<int> _ints;

  /// The shared change clock, kept in the cell: [add] then bumps it without
  /// the lazy-initialisation check that reading the global costs in AOT
  /// code (4 instructions fewer per append).
  final _ChangeClock _clk = _changeClock;

  @override
  int get length {
    _track();
    return _ints.length;
  }

  @override
  int operator [](int index) {
    _track();
    return _ints[index];
  }

  @override
  @pragma('vm:prefer-inline')
  void operator []=(int index, int value) {
    if (_ints[index] == value) return;
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _setAtSlow(index, value);
      return;
    }
    _ints[index] = value;
    _bits += _versionStep;
    _tick();
    _notifyUnbatched();
  }

  @override
  @pragma('vm:prefer-inline')
  void add(int element) {
    // The version and the clock move before the list grows: the flags are
    // read once, and nothing can observe the order (no code runs between).
    final bits = _bits;
    if (_slowSet || bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _bits = bits + _versionStep;
    _clk.now++;
    _ints.add(element);
    _notifyUnbatched();
  }
}

/// A list of items held in a store: the same changes and notifications as
/// [ListCell], in a class that is not itself a `List`.
///
/// ```dart
/// final todos = ItemsCell<String>();
/// todos.add('milk');                          // one change
/// Watch((_) => Text('${todos.length} left'));
/// for (final t in todos.state) print(t);      // read-only list
/// ```
///
/// Use it where app size matters, for example on the web. A [ListCell] is
/// a real `List`, and a compiler that removes unused code has to keep every
/// `List` member that some `List` call anywhere in the program could reach
/// (dart2js keeps members by name). An `ItemsCell` has a short list of its
/// own members and no list view class, so an app keeps only the members it
/// calls.
///
/// Changes work as on [ListCell]: reading [length], an element or [state]
/// inside a `Watch`, `Derived` or `React` subscribes; every mutating call
/// is one change (one notification and one transition); a call that
/// changes nothing notifies nothing (setting an element to an equal value,
/// removing what is not there, `set` with the same contents). Elements are
/// not watched: replace a changed element with `items[i] = changed`.
///
/// The one difference is [state] (and [peek]): a read-only copy of the
/// items instead of a live view. It is made once per change, when first
/// read, and the same list is returned until the next change, so a widget
/// that compares the old and new list sees every change. Each change that
/// is followed by a read of [state] costs one copy of the list; for very
/// long lists read [length] and elements with `[]` instead, or use
/// [ListCell]. For saving, undo or change listeners, use [ListCell]
/// (`ListCell.persisted`, `ListCell.undoable`, `onChange`).
final class ItemsCell<E> extends Store<List<E>>
    with _InPlace<List<E>>, _InPlaceUpdate<List<E>> {
  /// Creates an items cell holding a copy of [initial].
  ItemsCell([Iterable<E> initial = const []]) : this._(List<E>.of(initial));

  ItemsCell._(List<E> items) : _list = items, super(items);

  /// The cell's list: `_value`, the same object for the cell's whole life
  /// (changes are made in place). A field of its own lets the compilers
  /// see it is always a growable `List<E>`, so its calls compile to direct
  /// array operations.
  final List<E> _list;

  /// The read-only copy [state] returns, and the version it was made at.
  List<E>? _copy;
  int _copyVersion = -1;

  @override
  List<E> _snapshot() => _view;

  /// A read-only copy of the items, made at most once per version.
  @override
  List<E> get _view {
    final copy = _copy;
    if (copy != null && _copyVersion == _version) return copy;
    _copyVersion = _version;
    return _copy = List<E>.unmodifiable(_list);
  }

  @override
  void _assign(List<E> contents) {
    final copy = List<E>.of(contents);
    _list
      ..clear()
      ..addAll(copy);
  }

  @override
  bool _sameContents(List<E> other) {
    final value = _list;
    final length = value.length;
    if (other.length != length) return false;
    for (var i = 0; i < length; i++) {
      if (value[i] != other[i]) return false;
    }
    return true;
  }

  /// Replaces the contents with a copy of [value]. Same contents: no
  /// change, no notification.
  @override
  void set(List<E> value) {
    // As `_InPlace.set`, without its identity checks against the view:
    // here that would make a copy just to compare.
    if (_sameContents(value) || !_open()) return;
    if (_intercepting) {
      final vetted = _interceptSet(value);
      if (vetted == null) return;
      value = vetted;
    }
    final before = _before();
    _assign(value);
    _changed(before);
  }

  // ---- reads (each subscribes the running Watch / Derived / React) ----

  /// The number of items.
  int get length {
    _track();
    return _list.length;
  }

  /// Whether there are no items.
  bool get isEmpty {
    _track();
    return _list.isEmpty;
  }

  /// Whether there is at least one item.
  bool get isNotEmpty {
    _track();
    return _list.isNotEmpty;
  }

  /// The item at [index]; throws like `List` when [index] is out of range.
  E operator [](int index) {
    _track();
    return _list[index];
  }

  /// The first item; throws a `StateError` like `List` when empty.
  E get first {
    _track();
    return _list.first;
  }

  /// The last item; throws a `StateError` like `List` when empty.
  E get last {
    _track();
    return _list.last;
  }

  /// Whether an item equals [element].
  bool contains(Object? element) {
    _track();
    return _list.contains(element);
  }

  /// The index of the first item equal to [element] at or after [start],
  /// or -1.
  int indexOf(E element, [int start = 0]) {
    _track();
    return _list.indexOf(element, start);
  }

  /// Calls [action] with each item, in order. Do not change the cell from
  /// [action] (a `List` throws `ConcurrentModificationError` too).
  void forEach(void Function(E element) action) {
    _track();
    _list.forEach(action);
  }

  /// A new list with the items (a copy: later changes do not show in it).
  List<E> toList({bool growable = true}) {
    _track();
    return _list.toList(growable: growable);
  }

  // ---- changes ----

  /// Replaces the item at [index] with [value]. An equal value changes
  /// nothing (FR-02).
  @pragma('vm:prefer-inline')
  void operator []=(int index, E value) {
    if (_list[index] == value) return;
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _setAtSlow(index, value);
      return;
    }
    _list[index] = value;
    _bits += _versionStep;
    _tick();
    _notifyUnbatched();
  }

  @pragma('vm:never-inline')
  void _setAtSlow(int index, E value) {
    if (!_openSlow()) return;
    final before = _before();
    _list[index] = value;
    _changed(before);
  }

  /// Adds [element] at the end.
  @pragma('vm:prefer-inline')
  void add(E element) {
    if (_slowSet || _bits & (_disposedFlag | _hookFlag) != 0) {
      _addSlow(element);
      return;
    }
    _list.add(element);
    _bits += _versionStep;
    _tick();
    _notifyUnbatched();
  }

  @pragma('vm:never-inline')
  void _addSlow(E element) {
    if (!_openSlow()) return;
    final before = _before();
    _list.add(element);
    _changed(before);
  }

  /// Adds every item of [iterable] at the end, as one change. Nothing to
  /// add: no change.
  void addAll(Iterable<E> iterable) {
    final items = iterable is List<E> ? iterable : iterable.toList();
    if (items.isEmpty || !_open()) return;
    final before = _before();
    _list.addAll(items);
    _changed(before);
  }

  /// Inserts [element] at [index] (0 to [length]).
  void insert(int index, E element) {
    RangeError.checkValueInInterval(index, 0, _list.length, 'index');
    if (!_open()) return;
    final before = _before();
    _list.insert(index, element);
    _changed(before);
  }

  /// Removes the first item equal to [element]; false (and no change) when
  /// there is none.
  bool remove(Object? element) {
    final index = element is E ? _list.indexOf(element) : -1;
    if (index < 0 || !_open()) return false;
    final before = _before();
    _list.removeAt(index);
    _changed(before);
    return true;
  }

  /// Removes and returns the item at [index]; throws like `List` when
  /// [index] is out of range. Throws a `StateError` when the cell refuses
  /// the change (disposed, cancelled run, or time travel), so a drain loop
  /// ends instead of spinning.
  E removeAt(int index) {
    // The platform list checks the range, so the error is the one List
    // throws (IndexError on the VM, RangeError on the web).
    if (index < 0 || index >= _list.length) _list.removeAt(index);
    final removed = _list[index];
    if (!_open()) _refusedRemoval();
    final before = _before();
    _list.removeAt(index);
    _changed(before);
    return removed;
  }

  /// Removes and returns the last item; throws a `StateError` when empty
  /// or when the cell refuses the change (disposed, cancelled run, or time
  /// travel), so a drain loop ends instead of spinning.
  E removeLast() {
    final removed = _list.last; // throws StateError like List
    if (!_open()) _refusedRemoval();
    final before = _before();
    _list.removeLast();
    _changed(before);
    return removed;
  }

  /// Removes every item [test] returns true for, as one change. Nothing
  /// changes (and nothing is notified) when [test] throws or matches
  /// nothing.
  void removeWhere(bool Function(E element) test) {
    final value = _list;
    final keep = <E>[];
    for (final element in value) {
      if (!test(element)) keep.add(element);
    }
    if (keep.length == value.length || !_open()) return;
    final before = _before();
    value
      ..setRange(0, keep.length, keep)
      ..length = keep.length;
    _changed(before);
  }

  /// Removes every item. Already empty: no change.
  void clear() {
    if (_list.isEmpty || !_open()) return;
    final before = _before();
    _list.clear();
    _changed(before);
  }

  @override
  String toString() {
    _track();
    return '$_list';
  }
}

/// A set that is also a store, changed in place (FR-73).
///
/// ```dart
/// final selected = SetCell<int>();
/// selected.add(3);
/// Watch((_) => Text(selected.contains(3) ? 'on' : 'off'));
/// ```
final class SetCell<E> extends Store<Set<E>>
    with
        SetMixin<E>,
        _InPlace<Set<E>>,
        _InPlaceUpdate<Set<E>>,
        _CollectionExtras<Set<E>> {
  /// Creates a set cell holding a copy of [initial].
  SetCell([Iterable<E> initial = const []]) : super(Set<E>.of(initial));

  /// Creates a set cell saved under [persistKey] in [Lucia.storage] and
  /// restored now (from the default storage when `Lucia.storage` is not
  /// set; set it before the cell is made to use another),
  /// as [ListCell.persisted] does: the set is saved as a JSON list.
  SetCell.persisted(
    String persistKey, {
    Iterable<E> initial = const [],
    Object? Function(E element)? toJson,
    E Function(Object? json)? fromJson,
    int persistVersion = 1,
    Object? Function(int fromVersion, Object? json)? migrate,
    Duration? persistMaxAge,
    DateTime? Function(Set<E> contents)? persistExpiresAt,
    bool undo = false,
    int historyLimit = 100,
  }) : super(Set<E>.of(initial)) {
    _needsFromJson<E>('SetCell', fromJson != null);
    _hookCollection<Set<E>>(
      this,
      persistKey: persistKey,
      encode: (items) => _jsonList<E>(items, toJson),
      decode: (json) => {
        for (final item in json! as List<Object?>)
          fromJson != null ? fromJson(item) : _scalarFromJson<E>(item),
      },
      version: persistVersion,
      migrate: migrate,
      maxAge: persistMaxAge,
      expiresAt: persistExpiresAt,
      delta: _setDelta<E>,
      undo: undo,
      historyLimit: historyLimit,
    );
  }

  /// Creates a set cell with [undo] and [redo], as [ListCell.undoable].
  SetCell.undoable({Iterable<E> initial = const [], int historyLimit = 100})
    : super(Set<E>.of(initial)) {
    _hookCollection<Set<E>>(
      this,
      delta: _setDelta<E>,
      undo: true,
      historyLimit: historyLimit,
    );
  }

  @override
  Set<E> _snapshot() => Set<E>.unmodifiable(_value);

  @override
  late final Set<E> _view = _SetView<E>(this);

  @override
  void _assign(Set<E> contents) {
    final copy = Set<E>.of(contents);
    _value
      ..clear()
      ..addAll(copy);
  }

  @override
  bool _sameContents(Set<E> other) {
    final value = _value;
    if (other.length != value.length) return false;
    for (final element in other) {
      if (!value.contains(element)) return false;
    }
    return true;
  }

  /// Replaces the contents with a copy of [value].
  @override
  void set(Set<E> value) => super.set(value);

  // ---- reads ----

  @override
  int get length {
    _track();
    return _value.length;
  }

  @override
  Iterator<E> get iterator {
    _track();
    return _value.iterator;
  }

  @override
  bool contains(Object? element) {
    _track();
    return _value.contains(element);
  }

  @override
  E? lookup(Object? element) {
    _track();
    return _value.lookup(element);
  }

  @override
  bool get isEmpty {
    _track();
    return _value.isEmpty;
  }

  @override
  bool get isNotEmpty {
    _track();
    return _value.isNotEmpty;
  }

  @override
  Set<E> toSet() {
    _track();
    return _value.toSet();
  }

  // ---- changes ----

  @override
  bool add(E value) {
    if (_value.contains(value) || !_open()) return false;
    final before = _before();
    _value.add(value);
    _changed(before);
    return true;
  }

  @override
  void addAll(Iterable<E> elements) {
    final items = elements.where((e) => !_value.contains(e)).toList();
    if (items.isEmpty || !_open()) return;
    final before = _before();
    _value.addAll(items);
    _changed(before);
  }

  @override
  bool remove(Object? value) {
    if (!_value.contains(value) || !_open()) return false;
    final before = _before();
    _value.remove(value);
    _changed(before);
    return true;
  }

  @override
  void removeAll(Iterable<Object?> elements) {
    final items = elements.where(_value.contains).toList();
    if (items.isEmpty || !_open()) return;
    final before = _before();
    _value.removeAll(items);
    _changed(before);
  }

  @override
  void retainAll(Iterable<Object?> elements) {
    final keep = elements.toSet();
    removeWhere((element) => !keep.contains(element));
  }

  @override
  void removeWhere(bool Function(E element) test) => _removeWhere(test, true);

  @override
  void retainWhere(bool Function(E element) test) => _removeWhere(test, false);

  /// One pass of [test] per element, like `Set`.
  void _removeWhere(bool Function(E element) test, bool removeMatches) {
    final drop = <E>[
      for (final element in _value)
        if (test(element) == removeMatches) element,
    ];
    if (drop.isEmpty || !_open()) return;
    final before = _before();
    _value.removeAll(drop);
    _changed(before);
  }

  @override
  void clear() {
    if (_value.isEmpty || !_open()) return;
    final before = _before();
    _value.clear();
    _changed(before);
  }

  @override
  String toString() {
    _track();
    return '$_value';
  }
}

/// A map that is also a store, changed in place (FR-73).
///
/// ```dart
/// final stock = MapCell<String, int>();
/// stock['apple'] = 3;
/// stock.update('apple', (n) => n - 1);
/// Watch((_) => Text('${stock['apple']}'));
/// ```
///
/// It is a `Map`, so `update` is `Map.update(key, change)`; to replace
/// the whole map use [set]. It is not a `Store` subclass for that reason,
/// but has everything a store has.
final class MapCell<K, V> extends _StoreCore<Map<K, V>>
    with MapMixin<K, V>, _InPlace<Map<K, V>>, _CollectionExtras<Map<K, V>> {
  /// Creates a map cell holding a copy of [initial].
  MapCell([Map<K, V> initial = const {}]) : super(Map<K, V>.of(initial));

  /// Creates a map cell saved under [persistKey] in [Lucia.storage] and
  /// restored now (from the default storage when `Lucia.storage` is not
  /// set; set it before the cell is made to use another),
  /// as [ListCell.persisted] does. The map is saved as a JSON object, so
  /// keys are text: `String` and `int` keys need nothing else; for other
  /// keys give [keyToJson] and [keyFromJson]. Values follow the element
  /// rules of [ListCell.persisted] ([toJson], [fromJson]).
  MapCell.persisted(
    String persistKey, {
    Map<K, V> initial = const {},
    String Function(K key)? keyToJson,
    K Function(String json)? keyFromJson,
    Object? Function(V value)? toJson,
    V Function(Object? json)? fromJson,
    int persistVersion = 1,
    Object? Function(int fromVersion, Object? json)? migrate,
    Duration? persistMaxAge,
    DateTime? Function(Map<K, V> contents)? persistExpiresAt,
    bool undo = false,
    int historyLimit = 100,
  }) : super(Map<K, V>.of(initial)) {
    _needsFromJson<V>('MapCell', fromJson != null);
    if (keyToJson == null || keyFromJson == null) {
      if (<K>[] is! List<String> && <K>[] is! List<int>) {
        throw ArgumentError(
          'MapCell<$K, $V> with persistKey needs keyToJson: and '
          'keyFromJson:; only String and int keys are saved without them.',
        );
      }
    }
    String keyText(K key) => keyToJson != null ? keyToJson(key) : '$key';
    K keyValue(String text) => keyFromJson != null
        ? keyFromJson(text)
        : (<K>[] is List<int> ? int.parse(text) : text) as K;
    _hookCollection<Map<K, V>>(
      this,
      persistKey: persistKey,
      encode: (map) => {
        for (final e in map.entries)
          keyText(e.key): toJson != null ? toJson(e.value) : e.value,
      },
      decode: (json) => {
        for (final e in (json! as Map<String, Object?>).entries)
          keyValue(e.key): fromJson != null
              ? fromJson(e.value)
              : _scalarFromJson<V>(e.value),
      },
      version: persistVersion,
      migrate: migrate,
      maxAge: persistMaxAge,
      expiresAt: persistExpiresAt,
      delta: _mapDelta<K, V>,
      undo: undo,
      historyLimit: historyLimit,
    );
  }

  /// Creates a map cell with [undo] and [redo], as [ListCell.undoable].
  MapCell.undoable({Map<K, V> initial = const {}, int historyLimit = 100})
    : super(Map<K, V>.of(initial)) {
    _hookCollection<Map<K, V>>(
      this,
      delta: _mapDelta<K, V>,
      undo: true,
      historyLimit: historyLimit,
    );
  }

  @override
  Map<K, V> _snapshot() => Map<K, V>.unmodifiable(_value);

  @override
  late final Map<K, V> _view = _MapView<K, V>(this);

  @override
  Object? _importable(Object? value) =>
      value is Map && value is! Map<K, V> ? Map<K, V>.from(value) : value;

  @override
  void _assign(Map<K, V> contents) {
    final copy = Map<K, V>.of(contents);
    _value
      ..clear()
      ..addAll(copy);
  }

  @override
  bool _sameContents(Map<K, V> other) {
    final value = _value;
    if (other.length != value.length) return false;
    for (final e in other.entries) {
      final key = e.key;
      if (value[key] != e.value || !value.containsKey(key)) return false;
    }
    return true;
  }

  /// Replaces the contents with a copy of [value].
  @override
  void set(Map<K, V> value) => super.set(value);

  // ---- reads ----

  /// The value for [key], or null.
  @override
  V? operator [](Object? key) {
    _track();
    return _value[key];
  }

  /// The number of entries.
  @override
  int get length {
    _track();
    return _value.length;
  }

  /// Whether there are no entries.
  @override
  bool get isEmpty {
    _track();
    return _value.isEmpty;
  }

  /// Whether there is at least one entry.
  @override
  bool get isNotEmpty {
    _track();
    return _value.isNotEmpty;
  }

  /// Whether [key] has an entry.
  @override
  bool containsKey(Object? key) {
    _track();
    return _value.containsKey(key);
  }

  /// Whether some entry has [value].
  @override
  bool containsValue(Object? value) {
    _track();
    return _value.containsValue(value);
  }

  /// The keys (a live view).
  @override
  Iterable<K> get keys {
    _track();
    return _value.keys;
  }

  /// The values (a live view).
  @override
  Iterable<V> get values {
    _track();
    return _value.values;
  }

  /// The entries (a live view).
  @override
  Iterable<MapEntry<K, V>> get entries {
    _track();
    return _value.entries;
  }

  /// Calls [action] for every entry.
  @override
  void forEach(void Function(K key, V value) action) {
    _track();
    _value.forEach(action);
  }

  // ---- changes ----

  /// Sets the value for [key].
  @override
  void operator []=(K key, V value) {
    if (_value.containsKey(key) && _value[key] == value) return;
    if (!_open()) return;
    final before = _before();
    _value[key] = value;
    _changed(before);
  }

  /// Adds every entry of [other].
  @override
  void addAll(Map<K, V> other) => addEntries(other.entries);

  /// Adds [newEntries].
  @override
  void addEntries(Iterable<MapEntry<K, V>> newEntries) {
    // The last value per key wins, as in Map.addEntries; only keys whose
    // final value differs from now count as a change.
    final last = <K, V>{for (final e in newEntries) e.key: e.value};
    last.removeWhere(
      (key, value) => _value.containsKey(key) && _value[key] == value,
    );
    if (last.isEmpty || !_open()) return;
    final before = _before();
    _value.addAll(last);
    _changed(before);
  }

  /// The value for [key]; when absent, adds `ifAbsent()` first.
  @override
  V putIfAbsent(K key, V Function() ifAbsent) {
    if (_value.containsKey(key)) {
      _track();
      return _value[key] as V;
    }
    final value = ifAbsent();
    if (!_open()) return value;
    final before = _before();
    _value[key] = value;
    _changed(before);
    return value;
  }

  /// Replaces the value for [key] with `change(value)`; when absent, uses
  /// `ifAbsent()` or throws an [ArgumentError] like `Map.update`.
  @override
  V update(K key, V Function(V value) change, {V Function()? ifAbsent}) {
    final V next;
    if (_value.containsKey(key)) {
      next = change(_value[key] as V);
    } else if (ifAbsent != null) {
      next = ifAbsent();
    } else {
      throw ArgumentError.value(key, 'key', 'Key not in map.');
    }
    this[key] = next;
    return next;
  }

  /// Replaces every value with `change(key, value)`.
  @override
  void updateAll(V Function(K key, V value) change) {
    final next = {
      for (final e in _value.entries) e.key: change(e.key, e.value),
    };
    var differs = false;
    for (final e in next.entries) {
      if (_value[e.key] != e.value) differs = true;
    }
    if (!differs || !_open()) return;
    final before = _before();
    _value.addAll(next);
    _changed(before);
  }

  /// Removes the entry for [key]; returns its value.
  @override
  V? remove(Object? key) {
    if (!_value.containsKey(key) || !_open()) return null;
    final before = _before();
    final removed = _value.remove(key);
    _changed(before);
    return removed;
  }

  /// Removes the entries where [test] is true.
  @override
  void removeWhere(bool Function(K key, V value) test) {
    // One pass of [test] per entry, like Map.removeWhere.
    final drop = <K>[
      for (final e in _value.entries)
        if (test(e.key, e.value)) e.key,
    ];
    if (drop.isEmpty || !_open()) return;
    final before = _before();
    for (final key in drop) {
      _value.remove(key);
    }
    _changed(before);
  }

  /// Removes every entry.
  @override
  void clear() {
    if (_value.isEmpty || !_open()) return;
    final before = _before();
    _value.clear();
    _changed(before);
  }

  @override
  String toString() {
    _track();
    return '$_value';
  }
}
