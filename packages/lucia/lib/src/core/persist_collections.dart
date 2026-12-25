part of '../core.dart';

/// Persistence and undo for [ListCell], [SetCell] and [MapCell] (FR-73 gap
/// "undo / persist on collections").
///
/// A cell made without `persistKey:` and without `undo: true` has none of
/// this: it holds no extra object and its change path is unchanged. A cell
/// that asks for it gets one [_CollectionHooks], kept outside the cell (in
/// [_collectionHooks]) and called from the cell's change path (the change
/// hook flag, see `collection_changes.dart`), not through a listener: the
/// cell's listeners stay the app's own, so `StoreRef` auto-dispose sees
/// them. Saving waits a microtask, so a batch of changes is saved once;
/// a batch is also one undo step.
final Expando<Object> _collectionHooks = Expando('lucia.collection');

/// Saved state and history of one collection cell.
final class _CollectionHooks<C extends Object> {
  _CollectionHooks(
    this.cell, {
    required this.key,
    this.encode,
    this.decode,
    required this.version,
    required this.migrate,
    required this.maxAge,
    required this.expiresAt,
    required this.undo,
    required this.limit,
    this.delta,
  });

  final _CollectionExtras<C> cell;
  final String? key;
  final Object? Function(C contents)? encode;
  final C Function(Object? json)? decode;
  final int version;
  final Object? Function(int fromVersion, Object? json)? migrate;
  final Duration? maxAge;
  final DateTime? Function(C contents)? expiresAt;
  final bool undo;
  final int limit;

  /// What changed between two contents. History keeps these, not whole
  /// copies: the small difference per step, applied to the contents of the
  /// moment.
  final _Delta<C> Function(C before, C after)? delta;

  final List<_Delta<C>> past = [];
  final List<_Delta<C>> future = [];

  /// The contents from before the first change of a batch, while that
  /// batch's changes are not yet one step in [past]; else null. Recorded
  /// at the next change after the batch, or when the history is read.
  C? pending;
  bool replaying = false;

  /// While [replaying] with an observer or log set: the contents from
  /// before the replayed step. An observer reports that step before its
  /// emit, and a change the observer makes then is emitted first (from
  /// the replayed contents); this tells the two apart.
  C? replayFrom;

  /// Followed by readers of `canUndo` / `canRedo`, so `clearHistory`
  /// updates them without a change of contents. Made by the first read.
  Atom? history;
  bool saveScheduled = false;

  /// `_saveEpoch` at the newest change waiting in the scheduled save.
  int scheduledAt = 0;

  /// The version a change by time travel or `debugReplaceState` produced:
  /// not recorded, not saved (like `Persist` and `Undo` stores).
  int skipVersion = -1;

  void start() {
    if (key != null) {
      _restore(_requireStorage("the collection cell with persistKey '$key'"));
      _collectionSaver ??= _saveCollection;
    }
    if (cell._bits & _hookFlag == 0) cell._bits += _hookFlag;
    if (undo) _addChangeEmitter(cell, _recordChange);
  }

  void _restore(LuciaStorage storage) {
    // Another cell's change to the same key that is not saved yet is saved
    // first, so this cell reads it (as `Persist` does).
    final waiting = _pendingCollectionSaves[key!];
    if (waiting != null && !identical(waiting, this)) waiting._save();
    final saved = storage.read(key!);
    if (saved == null) return;
    try {
      final opened = _openSaved(
        saved,
        version: version,
        migrate: migrate ?? (_, _) => null,
        maxAge: maxAge,
      );
      if (opened == null) {
        storage.delete(key!).catchError(_storageError);
        return;
      }
      cell._assign(decode!(opened.json));
      if (opened.migrated) {
        storage
            .write(
              key!,
              _sealSaved(
                opened.json,
                version,
                opened.savedAt,
                opened.expiresAt,
              ),
            )
            .catchError(_storageError);
      }
    } catch (error, stackTrace) {
      cell._reportError(error, stackTrace, '<restore>');
    }
  }

  void _storageError(Object error, StackTrace stackTrace) =>
      cell._reportError(error, stackTrace, '<persist>');

  /// After each change of a cell with a `persistKey`.
  void scheduleSave() {
    if (key == null || cell._version == skipVersion) return;
    scheduledAt = _saveEpoch;
    _newestSaveOf[key!] = _saveEpoch;
    if (saveScheduled) return;
    saveScheduled = true;
    _pendingCollectionSaves[key!] = this;
    scheduleMicrotask(_save);
  }

  /// Saves the contents again after a clear of everything failed, unless a
  /// change after the clear is already waiting (see `_dropSavesForClear`).
  void resaveAfterFailedClear(int clearEpoch) {
    if (key == null || scheduledAt > clearEpoch) return;
    scheduledAt = _saveEpoch;
    _newestSaveOf[key!] = _saveEpoch;
    if (saveScheduled) return;
    saveScheduled = true;
    _pendingCollectionSaves[key!] = this;
    scheduleMicrotask(_save);
  }

  /// After each change of a cell with `undo: true`, with the contents from
  /// before it. Inside a batch only the first change counts: the batch is
  /// recorded as one step once it is over.
  void _recordChange(Object before) {
    // The replayed step itself: skipped once. A change a listener then
    // makes is recorded as usual.
    if (replaying) {
      final from = replayFrom;
      if (from == null || delta!(before as C, from).empty) {
        replaying = false;
        replayFrom = null;
        return;
      }
      // Else a change an observer made while the replayed step was being
      // reported: recorded as usual, before the replayed step's own emit.
    }
    if (cell._version == skipVersion) {
      pending = null;
      return;
    }
    final open = pending;
    if (open != null) {
      // Still the same batch: the cell is already queued for its end.
      if (_batchDepth > 0 && _pendingNotify.contains(cell)) return;
      pending = null;
      _push(open, before as C);
    }
    if (_batchDepth > 0) {
      pending = before as C;
    } else {
      _push(before as C, cell._value);
    }
  }

  void _push(C before, C after) {
    final step = delta!(before, after);
    if (step.empty) return;
    past.add(step);
    if (past.length > limit) past.removeAt(0);
    future.clear();
  }

  /// Records a batch that is not yet in [past] (see [pending]).
  void flush() {
    final open = pending;
    if (open == null) return;
    pending = null;
    _push(open, cell._value);
  }

  // Saves also after dispose: the last change before it is not lost.
  void _save() {
    if (!saveScheduled) return; // already saved early by [_restore]
    saveScheduled = false;
    if (identical(_pendingCollectionSaves[key], this)) {
      _pendingCollectionSaves.remove(key);
    }
    // A clear after the change: it must not be written back.
    if (_clearedSince(key!, scheduledAt)) return;
    final storage = _currentStorage();
    if (storage == null) return;
    try {
      // During time travel the cell shows a past state: save the live one
      // (a change made in the same turn as `jumpTo`).
      final live = _traveling ? Lucia._log?._live : null;
      final contents = live != null && live.containsKey(cell)
          ? live[cell] as C
          : cell._snapshot();
      final json = encode!(contents);
      final expires = expiresAt?.call(contents)?.millisecondsSinceEpoch;
      final now = DateTime.now().millisecondsSinceEpoch;
      final expiry = _earlier(
        expires,
        maxAge == null ? null : now + maxAge!.inMilliseconds,
      );
      final Object? sealed =
          version == 1 && expiry == null && !_looksSealed(json)
          ? json
          : _sealSaved(json, version, now, expiry);
      storage.write(key!, sealed).catchError(_storageError);
    } catch (error, stackTrace) {
      cell._reportError(error, stackTrace, '<persist>');
    }
  }

  void undoStep() {
    flush();
    if (past.isEmpty || cell._disposed || _refused) return;
    final step = past.last;
    // Worked out before the history moves: if it throws, nothing moved.
    final target = step.revert(cell._value);
    past.removeLast();
    future.add(step);
    _replay(target, 'undo', step, past, future);
  }

  void redoStep() {
    flush();
    if (future.isEmpty || cell._disposed || _refused) return;
    final step = future.last;
    final target = step.reapply(cell._value);
    future.removeLast();
    past.add(step);
    _replay(target, 'redo', step, future, past);
  }

  /// Whether the cell would refuse a change now (time travel, a cancelled
  /// run): the history then stays as it is, as for `Undo` stores. While
  /// time traveling the contents are a past state that the steps do not
  /// apply to.
  bool get _refused =>
      _traveling || (_cancelledLive > 0 && cell._inCancelledRun());

  /// Forgets all history; readers of `canUndo` / `canRedo` update.
  void clear() {
    final had = past.isNotEmpty || future.isNotEmpty || pending != null;
    past.clear();
    future.clear();
    pending = null;
    if (had) history?.reportChanged();
  }

  /// Applies [target]; if nothing changed (the cell refused: a cancelled
  /// run, time travel; or the change threw), puts [step] back on [from] and
  /// takes it off [to].
  void _replay(
    C target,
    String name,
    _Delta<C> step,
    List<_Delta<C>> from,
    List<_Delta<C>> to,
  ) {
    final before = cell._version;
    final savedStore = _exemptStore;
    final savedVersion = _exemptVersion;
    _exemptStore = cell;
    _exemptVersion = before;
    replaying = true;
    replayFrom = _reportable && _reporting ? cell._snapshot() : null;
    try {
      _runAction(name, () => cell.set(target), null, cell);
    } finally {
      _exemptStore = savedStore;
      _exemptVersion = savedVersion;
      replaying = false;
      replayFrom = null;
      // Also when the change threw: the history matches the contents.
      if (cell._version == before && !cell._sameContents(target)) {
        to.removeLast();
        from.add(step);
      }
    }
  }
}

/// [_collectionSaver]: schedules the save of [cell], if it has a
/// `persistKey`.
void _saveCollection(Object cell) =>
    (_collectionHooks[cell] as _CollectionHooks<Object>?)?.scheduleSave();

/// One undo step: what changed between two contents, small however big the
/// collection is. [revert] and [reapply] take the contents now and return
/// the contents before / after the step.
/// The collection cell hooks whose save is scheduled, by `persistKey`.
final Map<String, _CollectionHooks<Object>> _pendingCollectionSaves = {};

final class _Delta<C> {
  const _Delta(this.revert, this.reapply, {required this.empty});
  final C Function(C now) revert;
  final C Function(C now) reapply;

  /// Whether the step changes nothing (a batch that put everything back).
  final bool empty;
}

_Delta<List<E>> _listDelta<E>(List<E> before, List<E> after) {
  final shorter = before.length < after.length ? before.length : after.length;
  var start = 0;
  while (start < shorter && before[start] == after[start]) {
    start++;
  }
  var endBefore = before.length;
  var endAfter = after.length;
  while (endBefore > start &&
      endAfter > start &&
      before[endBefore - 1] == after[endAfter - 1]) {
    endBefore--;
    endAfter--;
  }
  final removed = before.sublist(start, endBefore);
  final added = after.sublist(start, endAfter);
  List<E> swap(List<E> now, int out, List<E> put) => [
    ...now.sublist(0, start),
    ...put,
    ...now.sublist(start + out),
  ];
  return _Delta(
    (now) => swap(now, added.length, removed),
    (now) => swap(now, removed.length, added),
    empty: removed.isEmpty && added.isEmpty,
  );
}

_Delta<Set<E>> _setDelta<E>(Set<E> before, Set<E> after) {
  final removed = before.difference(after);
  final added = after.difference(before);
  return _Delta(
    (now) => Set<E>.of(now)
      ..removeAll(added)
      ..addAll(removed),
    (now) => Set<E>.of(now)
      ..removeAll(removed)
      ..addAll(added),
    empty: removed.isEmpty && added.isEmpty,
  );
}

_Delta<Map<K, V>> _mapDelta<K, V>(Map<K, V> before, Map<K, V> after) {
  final removed = <K, V>{}; // keys only before, with their values
  final added = <K, V>{}; // keys only after
  final oldValues = <K, V>{}; // keys in both whose value changed
  final newValues = <K, V>{};
  for (final e in before.entries) {
    if (!after.containsKey(e.key)) {
      removed[e.key] = e.value;
    } else if (after[e.key] != e.value) {
      oldValues[e.key] = e.value;
      newValues[e.key] = after[e.key] as V;
    }
  }
  for (final e in after.entries) {
    if (!before.containsKey(e.key)) added[e.key] = e.value;
  }
  return _Delta(
    (now) => Map<K, V>.of(now)
      ..removeWhere((k, _) => added.containsKey(k))
      ..addAll(removed)
      ..addAll(oldValues),
    (now) => Map<K, V>.of(now)
      ..removeWhere((k, _) => removed.containsKey(k))
      ..addAll(added)
      ..addAll(newValues),
    empty: removed.isEmpty && added.isEmpty && oldValues.isEmpty,
  );
}

/// The saved-state and undo members of [ListCell], [SetCell] and
/// [MapCell]: all of them do nothing on a cell made without `persistKey:`
/// or `undo: true`.
mixin _CollectionExtras<C extends Object> on _InPlace<C> {
  _CollectionHooks<C>? get _hooks =>
      _collectionHooks[this] as _CollectionHooks<C>?;

  /// Whether [undo] would do something. Tracked like `state` in a Watch.
  /// Always false unless the cell was made with `undo: true`.
  bool get canUndo {
    _track();
    final hooks = _hooks;
    if (hooks == null) return false;
    _trackHistory(hooks);
    hooks.flush();
    return hooks.past.isNotEmpty;
  }

  /// Whether [redo] would do something. Tracked like `state` in a Watch.
  bool get canRedo {
    _track();
    final hooks = _hooks;
    if (hooks == null) return false;
    _trackHistory(hooks);
    hooks.flush();
    return hooks.future.isNotEmpty;
  }

  void _trackHistory(_CollectionHooks<C> hooks) {
    if (_current != null) (hooks.history ??= Atom()).reportRead();
  }

  /// Goes back to the contents before the last change (a `batch` is one
  /// change). Does nothing unless the cell was made with `undo: true`.
  void undo() => _hooks?.undoStep();

  /// Goes forward again after [undo]. Does nothing unless the cell was
  /// made with `undo: true`.
  void redo() => _hooks?.redoStep();

  /// Forgets all undo and redo history.
  void clearHistory() => _hooks?.clear();

  /// Deletes the saved copy. The current contents are kept (and saved again
  /// at the next change). Does nothing unless the cell has a `persistKey`.
  Future<void> clearPersisted() {
    final key = _hooks?.key;
    if (key == null) return Future<void>.value();
    final storage = _currentStorage();
    if (storage == null) return Future<void>.value();
    final deleted = storage.delete(key);
    // The save still scheduled for a change made before this call is
    // dropped, and put back when the delete fails.
    final clear = _dropSavesForKey(key);
    return deleted.then<void>(
      (_) => clear.succeeded(),
      onError: (Object error, StackTrace stackTrace) {
        clear.failed();
        return Future<void>.error(error, stackTrace);
      },
    );
  }

  @override
  void _travelTo(Object? value) {
    _hooks?.skipVersion = _version + _versionStep;
    super._travelTo(value);
  }

  @override
  void _replaceForTest(C value) {
    final hooks = _hooks;
    hooks?.skipVersion = _version + _versionStep;
    if (hooks != null && !_disposed && !_sameContents(value)) {
      // The recorded steps describe the contents being replaced: applied
      // to the new ones they would go wrong.
      hooks.clear();
    }
    super._replaceForTest(value);
  }
}

/// Starts persistence and history for [cell] when asked for. Called from
/// the constructors of the collection cells.
void _hookCollection<C extends Object>(
  _CollectionExtras<C> cell, {
  String? persistKey,
  Object? Function(C contents)? encode,
  C Function(Object? json)? decode,
  int version = 1,
  Object? Function(int fromVersion, Object? json)? migrate,
  Duration? maxAge,
  DateTime? Function(C contents)? expiresAt,
  _Delta<C> Function(C before, C after)? delta,
  required bool undo,
  required int historyLimit,
}) {
  if (version < 1) {
    throw ArgumentError.value(version, 'persistVersion', 'must be 1 or more');
  }
  if (historyLimit < 1) {
    throw ArgumentError.value(
      historyLimit,
      'historyLimit',
      'must be 1 or more',
    );
  }
  final hooks = _CollectionHooks<C>(
    cell,
    key: persistKey,
    encode: encode,
    decode: decode,
    version: version,
    migrate: migrate,
    maxAge: maxAge,
    expiresAt: expiresAt,
    undo: undo,
    limit: historyLimit,
    delta: delta,
  );
  _collectionHooks[cell] = hooks;
  hooks.start();
}

/// [json] for a value of type [E] that needs no conversion (JSON scalars):
/// a whole number saved on the web for a `double` is read as a double.
E _scalarFromJson<E>(Object? json) {
  if (json is int && <E>[] is List<double?> && <E>[] is! List<int?>) {
    return json.toDouble() as E;
  }
  return json as E;
}

void _needsFromJson<E>(String cell, bool given) {
  if (!given && !_isJsonScalar<E>()) {
    throw ArgumentError(
      '$cell<$E> with persistKey needs fromJson: (and toJson: unless the '
      'value is already JSON); only bool, int, double, num and String '
      'values are read back without it.',
    );
  }
}

Object? _jsonList<E>(Iterable<E> items, Object? Function(E value)? toJson) =>
    toJson == null
    ? List<Object?>.of(items)
    : [for (final e in items) toJson(e)];
