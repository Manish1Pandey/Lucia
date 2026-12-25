part of '../core.dart';

// What changed inside a ListCell, SetCell or MapCell, for animated lists
// and incremental work. Only a cell with a change listener pays for it:
// it then keeps a copy of its contents before each change and compares.

/// What one change did to a [ListCell]: at [index], [removed] elements were
/// taken out and [added] elements put in their place.
///
/// One `add` is `insert` at the old length, `removeAt(i)` is `remove` at
/// `i`, `list[i] = x` is `replace` at `i`, `clear()` is `remove` at 0 of
/// everything. A call that moves many elements (`sort`, `shuffle`, `set`)
/// is one `replace` of the smallest range that differs.
final class ListChange<E> {
  /// Creates a change record.
  const ListChange(this.index, this.removed, this.added);

  /// Where the change starts.
  final int index;

  /// The elements taken out, in order (empty for an insert).
  final List<E> removed;

  /// The elements put in, in order (empty for a remove).
  final List<E> added;

  /// [ChangeKind.insert], [ChangeKind.remove] or [ChangeKind.replace].
  ChangeKind get kind => removed.isEmpty
      ? ChangeKind.insert
      : added.isEmpty
      ? ChangeKind.remove
      : ChangeKind.replace;

  @override
  String toString() =>
      'ListChange(${kind.name} at $index, '
      'removed: $removed, added: $added)';
}

/// What kind of change a [ListChange] is.
enum ChangeKind {
  /// Elements were added, nothing removed.
  insert,

  /// Elements were removed, nothing added.
  remove,

  /// Elements were replaced by others.
  replace,
}

/// What one change did to a [SetCell].
final class SetChange<E> {
  /// Creates a change record.
  const SetChange(this.added, this.removed);

  /// Elements that are new.
  final Set<E> added;

  /// Elements that are gone.
  final Set<E> removed;

  @override
  String toString() => 'SetChange(added: $added, removed: $removed)';
}

/// What one change did to a [MapCell].
final class MapChange<K, V> {
  /// Creates a change record.
  const MapChange(this.added, this.removed, this.updated);

  /// Entries whose key is new.
  final Map<K, V> added;

  /// Entries that are gone, with the values they had.
  final Map<K, V> removed;

  /// Entries whose key stayed but whose value changed, with the new value.
  final Map<K, V> updated;

  @override
  String toString() =>
      'MapChange(added: $added, removed: $removed, updated: $updated)';
}

/// Per cell: the functions that turn "contents before" into change records
/// for each listener.
/// Created by the first change listener, so an app without one links
/// none of this.
Expando<List<void Function(Object before)>>? _changeEmitters;

Disposable _addChangeEmitter(
  _StoreCore<Object?> cell,
  void Function(Object before) emitter,
) {
  if (cell._disposed) return _DisposeCallback(null);
  cell.peek; // restores a persisted cell first: that is not a change
  final table = _changeEmitters ??= Expando('lucia.changeEmitters');
  final emitters = table[cell] ??= [];
  emitters.add(emitter);
  if (cell._bits & _hookFlag == 0) cell._bits += _hookFlag;
  return _DisposeCallback(() {
    final list = table[cell];
    if (list == null || !list.remove(emitter)) return;
    if (list.isEmpty) {
      table[cell] = null;
      // Collection cells carry the flag only for change listeners and for
      // saving (persist_collections.dart).
      if (cell._bits & _hookFlag != 0 && _collectionHooks[cell] == null) {
        cell._bits -= _hookFlag;
      }
    }
  });
}

/// Whether a change of [cell] needs a copy of the contents from before:
/// it has change listeners (undo history is one).
bool _wantsBefore(Object cell) => _changeEmitters?[cell] != null;

/// Schedules the save of a collection cell made with `persistKey:`
/// (persist_collections.dart). Set by the first such cell, so an app
/// without one links none of it.
void Function(Object cell)? _collectionSaver;

/// The change emits in progress, innermost last, as pairs of the cell and
/// its [_EmitFrame] (see [_emitCollectionChange]).
List<Object>? _emittingCells;

/// The emitters one change of a cell calls, and the index of the one
/// running.
final class _EmitFrame {
  _EmitFrame(this.emitters);

  final List<void Function(Object before)> emitters;
  int index = -1;
}

/// Called by a collection cell after a change, with a copy of its contents
/// from before (null when only saving needs to know, see [_wantsBefore]).
void _emitCollectionChange(_StoreCore<Object?> cell, Object? before) {
  // The hint belongs to [cell] only when [cell] set it: a change made from
  // another cell's observer or listener must not take that cell's position.
  final outerCell = _listOpCell;
  final outerAt = _listOpAt;
  final outerRemoved = _listOpRemoved;
  final outerAdded = _listOpAdded;
  final hinted = identical(outerCell, cell);
  final at = hinted ? outerAt : -1;
  _listOpCell = null;
  _listOpAt = -1;
  try {
    _collectionSaver?.call(cell);
    if (before == null) return;
    final emitters = _changeEmitters?[cell];
    if (emitters == null) return;
    // A listener that changes [cell] while an earlier change of it is being
    // emitted: the listeners that have not had that earlier change yet skip
    // this one. They get one change from the earlier contents to the
    // newest instead, so the changes each listener gets replay in order.
    List<void Function(Object before)>? waiting;
    final active = _emittingCells ??= [];
    for (var i = active.length - 2; i >= 0; i -= 2) {
      if (identical(active[i], cell)) {
        final outer = active[i + 1] as _EmitFrame;
        waiting = outer.emitters.sublist(outer.index + 1);
        break;
      }
    }
    final frame = _EmitFrame(List.of(emitters));
    active
      ..add(cell)
      ..add(frame);
    try {
      for (final emitter in frame.emitters) {
        frame.index++;
        if (waiting != null && waiting.any((e) => identical(e, emitter))) {
          continue;
        }
        // Set again for each: a listener may change a cell itself.
        _listOpCell = cell;
        _listOpAt = at;
        _listOpRemoved = outerRemoved;
        _listOpAdded = outerAdded;
        try {
          emitter(before);
        } catch (error, stackTrace) {
          Zone.current.handleUncaughtError(error, stackTrace);
        }
      }
    } finally {
      active.length -= 2;
    }
  } finally {
    // Give an outer cell, whose observer made this change before its own
    // change was emitted, its hint back (set aside by [_hintListOp] when
    // this change hinted over it).
    if (hinted) {
      _endListHint(cell);
    } else {
      _listOpCell = outerCell;
      _listOpAt = outerAt;
      _listOpRemoved = outerRemoved;
      _listOpAdded = outerAdded;
    }
  }
}

/// The [ListCell] change being emitted as the call that made it knows it:
/// at [_listOpAt] (-1: not known), [_listOpRemoved] elements out and
/// [_listOpAdded] in. Next to equal elements the smallest range that
/// differs is ambiguous (`removeAt(0)` of `[a, a, b]` looks like a remove
/// at 1), so `removeAt(i)`, `insert(i, x)` and the like say where.
int _listOpAt = -1;
int _listOpRemoved = 0;

/// The cell that set the hint above ([_hintListOp]).
Object? _listOpCell;
int _listOpAdded = 0;

/// Hints of outer cells set aside while a change made from their observer
/// is emitted: groups of (cell, at, removed, added, inner cell).
List<Object?>? _heldListOps;

/// Ends the hint [cell] set: gives an outer cell, set aside by
/// [_hintListOp], its hint back, or clears it.
void _endListHint(Object cell) {
  final held = _heldListOps;
  if (held != null && held.isNotEmpty && identical(held.last, cell)) {
    held.removeLast();
    _listOpAdded = held.removeLast()! as int;
    _listOpRemoved = held.removeLast()! as int;
    _listOpAt = held.removeLast()! as int;
    _listOpCell = held.removeLast();
  } else {
    _listOpCell = null;
    _listOpAt = -1;
  }
}

/// Called by a [ListCell] change right before `_changed`; only a cell with
/// change hooks, whose `_changed` emits (and so clears it).
@pragma('vm:prefer-inline')
void _hintListOp(_StoreCore<Object?> cell, int at, int removed, int added) {
  if (cell._bits & _hookFlag == 0) return;
  final outer = _listOpCell;
  if (outer != null && !identical(outer, cell)) {
    // Another cell's change, not yet emitted, is changing this one from
    // its observer: keep its hint for when this change has been emitted.
    (_heldListOps ??= <Object?>[]).addAll([
      outer,
      _listOpAt,
      _listOpRemoved,
      _listOpAdded,
      cell,
    ]);
  }
  _listOpCell = cell;
  _listOpAt = at;
  _listOpRemoved = removed;
  _listOpAdded = added;
}

/// Change listeners for [ListCell].
extension ListCellChanges<E> on ListCell<E> {
  /// Calls [listener] with what each change did (index, removed, added),
  /// right after the change and before widgets rebuild: drive an
  /// `AnimatedList` from it. Returns a [Disposable] that stops it.
  ///
  /// When a listener changes the cell itself, the listeners after it get
  /// one change covering both, so the changes each listener gets replay in
  /// order.
  ///
  /// ```dart
  /// todos.onChange((c) {
  ///   if (c.kind == ChangeKind.insert) listKey.currentState!.insertItem(c.index);
  /// });
  /// ```
  Disposable onChange(void Function(ListChange<E> change) listener) =>
      _addChangeEmitter(this, (before) {
        final change = _listChange<E>(
          before as List<E>,
          _value,
          identical(_listOpCell, this) ? _listOpAt : -1,
          _listOpRemoved,
          _listOpAdded,
        );
        // Clear the hint before user code: a change it makes to another
        // ListCell must not read this cell's position.
        _listOpCell = null;
        _listOpAt = -1;
        if (change != null) listener(change);
      });
}

/// Change listeners for [SetCell].
extension SetCellChanges<E> on SetCell<E> {
  /// Calls [listener] with the elements each change added and removed.
  /// Returns a [Disposable] that stops it.
  Disposable onChange(void Function(SetChange<E> change) listener) =>
      _addChangeEmitter(this, (before) {
        final old = before as Set<E>;
        final now = _value;
        final added = now.difference(old);
        final removed = old.difference(now);
        if (added.isEmpty && removed.isEmpty) return;
        listener(SetChange<E>(added, removed));
      });
}

/// Change listeners for [MapCell].
extension MapCellChanges<K, V> on MapCell<K, V> {
  /// Calls [listener] with the entries each change added, removed and
  /// updated. Returns a [Disposable] that stops it.
  Disposable onChange(void Function(MapChange<K, V> change) listener) =>
      _addChangeEmitter(this, (before) {
        final old = before as Map<K, V>;
        final now = _value;
        final added = <K, V>{};
        final updated = <K, V>{};
        final removed = <K, V>{};
        now.forEach((key, value) {
          if (!old.containsKey(key)) {
            added[key] = value;
          } else if (old[key] != value) {
            updated[key] = value;
          }
        });
        old.forEach((key, value) {
          if (!now.containsKey(key)) removed[key] = value;
        });
        if (added.isEmpty && removed.isEmpty && updated.isEmpty) return;
        listener(MapChange<K, V>(added, removed, updated));
      });
}

/// The smallest single range where [before] and [after] differ, or null.
/// When the call that made the change said where ([at], with [removed] and
/// [added] counts) and that matches the contents, that range instead.
ListChange<E>? _listChange<E>(
  List<E> before,
  List<E> after, [
  int at = -1,
  int removed = 0,
  int added = 0,
]) {
  final oldLength = before.length;
  final newLength = after.length;
  if (at >= 0 &&
      (removed > 0 || added > 0) &&
      _rangeFits(before, after, at, removed, added)) {
    return ListChange<E>(
      at,
      List<E>.unmodifiable(before.sublist(at, at + removed)),
      List<E>.unmodifiable(after.sublist(at, at + added)),
    );
  }
  final shorter = oldLength < newLength ? oldLength : newLength;
  var start = 0;
  while (start < shorter && before[start] == after[start]) {
    start++;
  }
  var end = 0;
  while (end < shorter - start &&
      before[oldLength - 1 - end] == after[newLength - 1 - end]) {
    end++;
  }
  if (start == oldLength && start == newLength) return null;
  return ListChange<E>(
    start,
    List<E>.unmodifiable(before.sublist(start, oldLength - end)),
    List<E>.unmodifiable(after.sublist(start, newLength - end)),
  );
}

/// Whether [after] is [before] with [removed] elements at [at] replaced by
/// [added] others (the elements around them equal).
bool _rangeFits<E>(
  List<E> before,
  List<E> after,
  int at,
  int removed,
  int added,
) {
  final oldLength = before.length;
  final newLength = after.length;
  if (at + removed > oldLength ||
      at + added > newLength ||
      oldLength - removed != newLength - added) {
    return false;
  }
  for (var i = 0; i < at; i++) {
    if (before[i] != after[i]) return false;
  }
  final tail = oldLength - at - removed;
  for (var i = 0; i < tail; i++) {
    if (before[at + removed + i] != after[at + added + i]) return false;
  }
  return true;
}
