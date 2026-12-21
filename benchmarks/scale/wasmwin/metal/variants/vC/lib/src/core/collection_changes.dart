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

/// Called by a collection cell after a change, with a copy of its contents
/// from before (null when only saving needs to know, see [_wantsBefore]).
void _emitCollectionChange(_StoreCore<Object?> cell, Object? before) {
  _collectionSaver?.call(cell);
  if (before == null) return;
  final emitters = _changeEmitters?[cell];
  if (emitters == null) return;
  for (final emitter in List.of(emitters)) {
    try {
      emitter(before);
    } catch (error, stackTrace) {
      Zone.current.handleUncaughtError(error, stackTrace);
    }
  }
}

/// Change listeners for [ListCell].
extension ListCellChanges<E> on ListCell<E> {
  /// Calls [listener] with what each change did (index, removed, added),
  /// right after the change and before widgets rebuild: drive an
  /// `AnimatedList` from it. Returns a [Disposable] that stops it.
  ///
  /// ```dart
  /// todos.onChange((c) {
  ///   if (c.kind == ChangeKind.insert) listKey.currentState!.insertItem(c.index);
  /// });
  /// ```
  Disposable onChange(void Function(ListChange<E> change) listener) =>
      _addChangeEmitter(this, (before) {
        final change = _listChange<E>(before as List<E>, _value);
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
ListChange<E>? _listChange<E>(List<E> before, List<E> after) {
  final oldLength = before.length;
  final newLength = after.length;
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
