part of '../core.dart';

/// A double-ended queue that is also a store, changed in place (FR-73
/// rules, like [ListCell]): adding or removing at either end is O(1).
///
/// ```dart
/// final jobs = QueueCell<String>();
/// jobs.add('upload');           // at the back
/// jobs.addFirst('urgent');      // at the front
/// final next = jobs.removeFirst();
/// Watch((_) => Text('${jobs.length} waiting'));
/// ```
///
/// Reading the length, an end or iterating inside a `Watch`, `Derived` or
/// `React` subscribes. Every mutating call is one change; a call that
/// changes nothing notifies nothing. `state` is a read-only view.
final class QueueCell<E> extends Store<Queue<E>>
    with IterableMixin<E>, _InPlace<Queue<E>>, _InPlaceUpdate<Queue<E>>
    implements Queue<E> {
  /// Creates a queue cell holding a copy of [initial], front first.
  QueueCell([Iterable<E> initial = const []]) : super(Queue<E>.of(initial));

  @override
  Queue<E> _snapshot() => _QueueView<E>(Queue<E>.of(_value), null);

  @override
  late final Queue<E> _view = _QueueView<E>(_value, this);

  @override
  void _assign(Queue<E> contents) {
    final copy = List<E>.of(contents);
    _value
      ..clear()
      ..addAll(copy);
  }

  @override
  bool _sameContents(Queue<E> other) {
    final value = _value;
    if (other.length != value.length) return false;
    final a = value.iterator;
    final b = other.iterator;
    while (a.moveNext() && b.moveNext()) {
      if (a.current != b.current) return false;
    }
    return true;
  }

  /// Replaces the contents with a copy of [value].
  @override
  void set(Queue<E> value) => super.set(value);

  // ---- reads ----

  @override
  Iterator<E> get iterator {
    _track();
    return _value.iterator;
  }

  @override
  int get length {
    _track();
    return _value.length;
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
  E get first {
    _track();
    return _value.first;
  }

  @override
  E get last {
    _track();
    return _value.last;
  }

  @override
  bool contains(Object? element) {
    _track();
    return _value.contains(element);
  }

  @override
  Queue<R> cast<R>() => Queue.castFrom<E, R>(this);

  /// The elements, front first: `{a, b}`. Reading it subscribes.
  @override
  String toString() {
    _track();
    return Iterable.iterableToShortString(_value, '{', '}');
  }

  // ---- changes ----

  /// Adds [value] at the back.
  @override
  void add(E value) => addLast(value);

  /// Adds [value] at the back.
  @override
  void addLast(E value) {
    if (!_open()) return;
    final before = _before();
    _value.addLast(value);
    _changed(before);
  }

  /// Adds [value] at the front.
  @override
  void addFirst(E value) {
    if (!_open()) return;
    final before = _before();
    _value.addFirst(value);
    _changed(before);
  }

  /// Adds every element of [iterable] at the back, as one change.
  @override
  void addAll(Iterable<E> iterable) {
    final items = List<E>.of(iterable);
    if (items.isEmpty || !_open()) return;
    final before = _before();
    _value.addAll(items);
    _changed(before);
  }

  /// Removes and returns the front element; throws a [StateError] when
  /// empty, like `Queue`, and when the change is refused (a disposed cell,
  /// a cancelled run, time travel).
  @override
  E removeFirst() {
    final removed = _value.first; // throws StateError like Queue
    if (!_open()) _refusedRemoval();
    final before = _before();
    _value.removeFirst();
    _changed(before);
    return removed;
  }

  /// Removes and returns the back element; throws a [StateError] when
  /// empty, like `Queue`, and when the change is refused (a disposed cell,
  /// a cancelled run, time travel).
  @override
  E removeLast() {
    final removed = _value.last;
    if (!_open()) _refusedRemoval();
    final before = _before();
    _value.removeLast();
    _changed(before);
    return removed;
  }

  /// Removes the first element `==` [value]; whether one was found.
  @override
  bool remove(Object? value) {
    if (!_value.contains(value) || !_open()) return false;
    final before = _before();
    _value.remove(value);
    _changed(before);
    return true;
  }

  @override
  void removeWhere(bool Function(E element) test) => _removeWhere(test, true);

  @override
  void retainWhere(bool Function(E element) test) => _removeWhere(test, false);

  /// One pass of [test] per element; nothing changes (and no notification)
  /// when [test] throws or matches nothing.
  void _removeWhere(bool Function(E element) test, bool removeMatches) {
    final keep = <E>[
      for (final element in _value)
        if (test(element) != removeMatches) element,
    ];
    if (keep.length == _value.length || !_open()) return;
    final before = _before();
    _value
      ..clear()
      ..addAll(keep);
    _changed(before);
  }

  /// Removes every element.
  @override
  void clear() {
    if (_value.isEmpty || !_open()) return;
    final before = _before();
    _value.clear();
    _changed(before);
  }
}

/// The read-only queue a [QueueCell] returns from `state` (live, over the
/// cell's queue) and records in transitions (over a copy).
final class _QueueView<E> with IterableMixin<E> implements Queue<E>, _LiveView {
  _QueueView(this._source, this._owner);
  final Queue<E> _source;
  final QueueCell<E>? _owner;

  @override
  int get _ownerVersion => _owner?._version ?? 0;

  @override
  Iterator<E> get iterator => _source.iterator;

  @override
  int get length => _source.length;

  @override
  bool get isEmpty => _source.isEmpty;

  @override
  E get first => _source.first;

  @override
  E get last => _source.last;

  @override
  bool contains(Object? element) => _source.contains(element);

  @override
  Queue<R> cast<R>() => Queue.castFrom<E, R>(this);

  @override
  String toString() => Iterable.iterableToShortString(_source, '{', '}');

  static Never _readOnly() => throw UnsupportedError(
    'Lucia: QueueCell.state is read-only. Change the cell itself: '
    'cell.add(x), cell.removeFirst(), ...',
  );

  @override
  void add(E value) => _readOnly();
  @override
  void addAll(Iterable<E> iterable) => _readOnly();
  @override
  void addFirst(E value) => _readOnly();
  @override
  void addLast(E value) => _readOnly();
  @override
  void clear() => _readOnly();
  @override
  bool remove(Object? value) => _readOnly();
  @override
  E removeFirst() => _readOnly();
  @override
  E removeLast() => _readOnly();
  @override
  void removeWhere(bool Function(E element) test) => _readOnly();
  @override
  void retainWhere(bool Function(E element) test) => _readOnly();
}
