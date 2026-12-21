part of '../core.dart';

/// Persistence and undo for [ListCell], [SetCell] and [MapCell] (FR-73 gap
/// "undo / persist on collections").
///
/// A cell made without `persistKey:` and without `undo: true` has none of
/// this: it holds no extra object and its change path is unchanged. A cell
/// that asks for it gets one [_CollectionHooks], kept outside the cell (in
/// [_collectionHooks]) and fed by an ordinary listener, so a batch of
/// changes is saved and recorded once.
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

  final List<C> past = [];
  final List<C> future = [];
  late C last;
  bool replaying = false;
  bool saveScheduled = false;

  /// The version a change by time travel or `debugReplaceState` produced:
  /// not recorded, not saved (like `Persist` and `Undo` stores).
  int skipVersion = -1;

  void start() {
    final storage = Lucia.storage;
    if (key != null) {
      if (storage == null) {
        throw StateError(
          'Lucia.storage is not set, but a collection cell was made with '
          "persistKey: '$key'. Set it at startup, before the cell is "
          'created: Lucia.storage = await FileStorage.open(directory);',
        );
      }
      _restore(storage);
    }
    if (undo) last = cell._snapshot();
    cell.addListener(_changed);
  }

  void _restore(LuciaStorage storage) {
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

  void _changed() {
    if (cell._version == skipVersion) {
      if (undo) last = cell._snapshot();
      return;
    }
    if (undo) {
      if (!replaying) {
        past.add(last);
        if (past.length > limit) past.removeAt(0);
        future.clear();
      }
      last = cell._snapshot();
    }
    if (key != null && !saveScheduled) {
      saveScheduled = true;
      scheduleMicrotask(_save);
    }
  }

  void _save() {
    saveScheduled = false;
    if (cell._disposed) return;
    final storage = Lucia.storage;
    if (storage == null) return;
    try {
      final contents = cell._snapshot();
      final json = encode!(contents);
      final expires = expiresAt?.call(contents)?.millisecondsSinceEpoch;
      final now = DateTime.now().millisecondsSinceEpoch;
      final expiry = _earlier(
        expires,
        maxAge == null ? null : now + maxAge!.inMilliseconds,
      );
      final Object? sealed = version == 1 && expiry == null
          ? json
          : _sealSaved(json, version, now, expiry);
      storage.write(key!, sealed).catchError(_storageError);
    } catch (error, stackTrace) {
      cell._reportError(error, stackTrace, '<persist>');
    }
  }

  void undoStep() {
    if (past.isEmpty || cell._disposed) return;
    final target = past.removeLast();
    future.add(last);
    _replay(target, 'undo', past, future);
  }

  void redoStep() {
    if (future.isEmpty || cell._disposed) return;
    final target = future.removeLast();
    past.add(last);
    _replay(target, 'redo', future, past);
  }

  /// Applies [target]; if nothing changed (the cell refused: a cancelled
  /// run, time travel), puts [target] back on [from] and drops the entry
  /// just pushed on [to].
  void _replay(C target, String name, List<C> from, List<C> to) {
    final before = cell._version;
    replaying = true;
    _actionExempt++;
    try {
      _runAction(name, () => cell.set(target), null, cell);
    } finally {
      _actionExempt--;
      replaying = false;
    }
    if (cell._version == before && !cell._sameContents(target)) {
      to.removeLast();
      from.add(target);
    }
  }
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
    return _hooks?.past.isNotEmpty ?? false;
  }

  /// Whether [redo] would do something. Tracked like `state` in a Watch.
  bool get canRedo {
    _track();
    return _hooks?.future.isNotEmpty ?? false;
  }

  /// Goes back to the contents before the last change (a `batch` is one
  /// change). Does nothing unless the cell was made with `undo: true`.
  void undo() => _hooks?.undoStep();

  /// Goes forward again after [undo]. Does nothing unless the cell was
  /// made with `undo: true`.
  void redo() => _hooks?.redoStep();

  /// Forgets all undo and redo history.
  void clearHistory() {
    final hooks = _hooks;
    if (hooks == null) return;
    hooks.past.clear();
    hooks.future.clear();
  }

  /// Deletes the saved copy. The current contents are kept (and saved again
  /// at the next change). Does nothing unless the cell has a `persistKey`.
  Future<void> clearPersisted() {
    final key = _hooks?.key;
    final storage = Lucia.storage;
    if (key == null || storage == null) return Future<void>.value();
    return storage.delete(key);
  }

  @override
  void _travelTo(Object? value) {
    super._travelTo(value);
    _hooks?.skipVersion = _version;
  }

  @override
  void _replaceForTest(C value) {
    super._replaceForTest(value);
    _hooks?.skipVersion = _version;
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
  required bool undo,
  required int historyLimit,
}) {
  if (version < 1)
    throw ArgumentError.value(version, 'persistVersion', 'must be 1 or more');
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
