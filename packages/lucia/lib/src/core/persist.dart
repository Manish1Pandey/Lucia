part of '../core.dart';

/// Where `Persist` stores keep their state (FR-26). Reads are synchronous,
/// so implementations load everything up front (see `FileStorage.open`).
abstract interface class LuciaStorage {
  /// The JSON value saved under [key], or null.
  Object? read(String key);

  /// Saves a JSON value under [key].
  Future<void> write(String key, Object? value);

  /// Removes [key].
  Future<void> delete(String key);
}

/// A [LuciaStorage] that can delete everything it holds. Kept apart from
/// [LuciaStorage] so that storages written before it existed keep working.
/// `MemoryStorage`, `FileStorage`, `WebStorage`, `IndexedDbStorage` and
/// `CipherStorage` over a clearable storage are all clearable. Call it on
/// any [LuciaStorage] with `storage.clear()` (see [LuciaStorageClear]) or
/// `Lucia.clearPersisted()`.
abstract interface class ClearableStorage implements LuciaStorage {
  /// Removes every saved key.
  Future<void> clear();
}

/// `storage.clear()` on any [LuciaStorage]: deletes everything when the
/// storage is a [ClearableStorage], otherwise fails with an
/// [UnsupportedError] (a storage you wrote yourself: add `implements
/// ClearableStorage` and a `clear` method).
extension LuciaStorageClear on LuciaStorage {
  /// Removes every saved key.
  Future<void> clear() {
    final self = this;
    if (self is ClearableStorage) return self.clear();
    return Future<void>.error(
      UnsupportedError(
        '${luciaShownType(self)} cannot clear: implement ClearableStorage on it.',
      ),
    );
  }
}

/// Keeps state in memory only: for tests and for platforms without files.
/// Values go through a JSON round trip, so non-JSON values fail here just
/// as they would on disk.
final class MemoryStorage implements ClearableStorage {
  /// Creates an empty in-memory storage.
  MemoryStorage();

  final Map<String, Object?> _data = {};

  @override
  Object? read(String key) => _data[key];

  @override
  Future<void> write(String key, Object? value) {
    _data[key] = jsonDecode(jsonEncode(value));
    return Future<void>.value();
  }

  @override
  Future<void> delete(String key) {
    _data.remove(key);
    return Future<void>.value();
  }

  @override
  Future<void> clear() {
    _data.clear();
    return Future<void>.value();
  }
}

/// Saves the state to [Lucia.storage] after changes and restores it when the
/// store is first used (FR-26).
///
/// ```dart
/// class SettingsStore extends Store<Settings> with Persist<Settings> {
///   SettingsStore() : super(Settings.defaults);
///   @override String get persistKey => 'settings';
///   @override Object? toJson(Settings s) => s.toJson();
///   @override Settings fromJson(Object? json) => Settings.fromJson(json! as Map<String, Object?>);
/// }
/// ```
///
/// Saved data that cannot be read falls back to the initial state and is
/// reported to the observer as `<restore>`. Several changes in a row are
/// saved once.
///
/// Optional, each costing nothing until you override it:
///
/// * [persistVersion] and [migrate]: change what you save without losing
///   what users already saved.
/// * [persistMaxAge] and [persistExpiresAt]: saved state that goes stale.
mixin Persist<T> on Store<T> implements _OptIn {
  /// See [_optIn].
  void _persistOptIn() {
    _bits += _persistFlag;
    _persistUndoUsed = true;
  }

  bool _restored = false;
  bool _saveScheduled = false;

  /// What the scheduled save writes: the newest state that [_persistable]
  /// accepted, taken at its change (a later `AsyncLoading` does not undo
  /// it), or [_nothingToSave].
  Object? _unsaved = _nothingToSave;

  /// [_saveEpoch] at the newest change waiting in the scheduled save: a
  /// clear of this key at or after it drops that save (see [_clearedSince]).
  int _scheduledAt = 0;

  @override
  T get peek {
    _restore();
    return _value;
  }

  @override
  T get state {
    _restore();
    return super.state;
  }

  /// Unique storage key for this store.
  String get persistKey;

  /// Converts the state to a JSON value (maps, lists, strings, numbers,
  /// bools, null).
  Object? toJson(T state);

  /// Converts a saved JSON value back to the state. It always gets JSON
  /// in the shape of the current [persistVersion].
  T fromJson(Object? json);

  /// The version of the JSON that [toJson] writes. Start at 1 (the
  /// default); raise it by one each time you change that JSON, and teach
  /// [migrate] the step. Data saved before versions existed counts as
  /// version 1.
  int get persistVersion => 1;

  /// Turns JSON saved as version [fromVersion] into JSON of version
  /// `fromVersion + 1`. It is called once per step: data saved as version
  /// 1 for a store at version 3 goes through `migrate(1, ...)` and then
  /// `migrate(2, ...)`. Return null to throw the old data away (the
  /// default: the store then starts from its initial state).
  ///
  /// ```dart
  /// @override int get persistVersion => 2;
  /// @override
  /// Object? migrate(int fromVersion, Object? json) => switch (fromVersion) {
  ///   1 => {...json! as Map<String, Object?>, 'theme': 'light'}, // new field
  ///   _ => null,
  /// };
  /// ```
  ///
  /// Data saved by a newer version of the app (a downgrade) is never
  /// migrated: it is ignored and reported as `<restore>`. It stays in
  /// storage until the store's next change saves the current state over
  /// it.
  Object? migrate(int fromVersion, Object? json) => null;

  /// How long saved state stays valid, counted from when it was saved.
  /// Older saved state is deleted and ignored: the store starts from its
  /// initial state. Null (the default) keeps it forever. Saved state that
  /// has no save time (written before this was set) counts as expired.
  Duration? get persistMaxAge => null;

  /// When the state about to be saved expires, or null for never. Called
  /// at each save with the state being saved: a session that ends at a
  /// time inside it, say. The earlier of this and [persistMaxAge] counts.
  DateTime? persistExpiresAt(T state) => null;

  /// Deletes the saved state. The current state is kept.
  Future<void> clearPersisted() {
    final deleted = _storage.delete(persistKey);
    // The save still scheduled for a change made before this call is
    // dropped, and put back when the delete fails.
    final clear = _dropSavesForKey(persistKey);
    return deleted.then<void>(
      (_) => clear.succeeded(),
      onError: (Object error, StackTrace stackTrace) {
        clear.failed();
        return Future<void>.error(error, stackTrace);
      },
    );
  }

  LuciaStorage get _storage => _requireStorage("persistKey '$persistKey'");

  /// Whether [state] should be written. `PersistedAsyncStore` skips
  /// loading, error and cached states.
  bool _persistable(T state) => true;

  void _restore() {
    if (!_restored) {
      _restored = true;
      final storage = _storage; // throws when no storage can be found
      // A change to the same key that is not saved yet (another instance,
      // say the store of a screen that was just closed) is saved first,
      // so this instance reads it.
      final pending = _pendingSaves[persistKey];
      if (pending != null && !identical(pending, this)) pending._save();
      try {
        final saved = storage.read(persistKey);
        if (saved != null) {
          final opened = _openSaved(
            saved,
            version: persistVersion,
            migrate: migrate,
            maxAge: persistMaxAge,
          );
          if (opened == null) {
            // Expired, or too old to migrate.
            _storage.delete(persistKey).catchError(_reportStorageError);
          } else {
            _value = fromJson(opened.json);
            if (opened.migrated) {
              _storage
                  .write(
                    persistKey,
                    _sealSaved(
                      opened.json,
                      persistVersion,
                      opened.savedAt,
                      opened.expiresAt,
                    ),
                  )
                  .catchError(_reportStorageError);
            }
          }
        }
      } catch (error, stackTrace) {
        _reportError(error, stackTrace, '<restore>');
      }
    }
  }

  void _reportStorageError(Object error, StackTrace stackTrace) =>
      _reportError(error, stackTrace, '<persist>');

  void _scheduleSave() {
    final current = _value;
    // The epoch moves only with the value that is saved: a loading or error
    // state after a clear must not carry the data from before it past it.
    if (_persistable(current)) {
      _unsaved = current;
      _scheduledAt = _saveEpoch;
      _newestSaveOf[persistKey] = _saveEpoch;
    }
    if (_saveScheduled) return;
    _saveScheduled = true;
    _pendingSaves[persistKey] = this;
    scheduleMicrotask(_save);
  }

  /// Schedules [unsaved] again after a clear of everything failed (see
  /// [_dropSavesForClear]), unless a change after the clear is waiting.
  void _resaveAfterFailedClear(Object? unsaved, int clearEpoch) {
    if (_scheduledAt > clearEpoch) return;
    if (identical(_unsaved, _nothingToSave)) _unsaved = unsaved;
    _scheduledAt = _saveEpoch;
    _newestSaveOf[persistKey] = _saveEpoch;
    if (_saveScheduled) return;
    _saveScheduled = true;
    _pendingSaves[persistKey] = this;
    scheduleMicrotask(_save);
  }

  void _save() {
    _saveScheduled = false;
    final key = persistKey;
    if (identical(_pendingSaves[key], this)) _pendingSaves.remove(key);
    final unsaved = _unsaved;
    if (identical(unsaved, _nothingToSave)) return;
    _unsaved = _nothingToSave;
    // A clear after the change: it must not be written back.
    if (_clearedSince(key, _scheduledAt)) return;
    try {
      final current = unsaved as T;
      final version = persistVersion;
      final json = toJson(current);
      final maxAge = persistMaxAge;
      final expires = persistExpiresAt(current);
      final Object? sealed =
          version == 1 &&
              maxAge == null &&
              expires == null &&
              !_looksSealed(json)
          ? json
          : _sealSaved(
              json,
              version,
              DateTime.now().millisecondsSinceEpoch,
              _earlier(
                expires?.millisecondsSinceEpoch,
                maxAge == null
                    ? null
                    : DateTime.now().millisecondsSinceEpoch +
                          maxAge.inMilliseconds,
              ),
            );
      _storage
          .write(persistKey, sealed)
          .catchError(
            (Object error, StackTrace stackTrace) =>
                _reportError(error, stackTrace, '<persist>'),
          );
    } catch (error, stackTrace) {
      _reportError(error, stackTrace, '<persist>');
    }
  }
}

/// `Persist._unsaved` when no change waits to be saved.
const Object _nothingToSave = Object();

/// The instance whose save is scheduled, by `persistKey`, so that another
/// instance restoring the same key first saves that change.
final Map<String, Persist<Object?>> _pendingSaves = {};

/// Counts clears of saved state (`Lucia.clearPersisted`, a store's or a
/// collection cell's `clearPersisted`). A save scheduled for a change made
/// before a clear is dropped, so the clear is not undone by it; a change
/// after the clear is saved as usual.
int _saveEpoch = 0;

/// The [_saveEpoch] of the last clear of everything, or -1.
int _clearedAll = -1;

/// The [_saveEpoch] of the last clear of each key.
final Map<String, int> _clearedKeys = {};

/// The [_saveEpoch] of the newest save scheduled for each key, by any store
/// or collection cell instance: a failed clear does not put back an older
/// instance's dropped save over a newer one of the same key.
final Map<String, int> _newestSaveOf = {};

/// Records a clear of [key], or of every key when [key] is null.
void _markCleared(String? key) {
  if (key == null) {
    _clearedAll = _saveEpoch;
    _clearedKeys.clear();
  } else {
    _clearedKeys[key] = _saveEpoch;
  }
  _saveEpoch++;
}

/// Records a clear of every key (see [_markCleared]) and returns it as a
/// [_Clear]: its `failed` puts back the saves it drops, so changes made just
/// before a failed clear are still written.
_Clear _dropSavesForClear() {
  final stores = [
    for (final store in _pendingSaves.values)
      if (store._saveScheduled && !identical(store._unsaved, _nothingToSave))
        (store, store._unsaved),
  ];
  final cells = [
    for (final hooks in _pendingCollectionSaves.values)
      if (hooks.saveScheduled) hooks,
  ];
  final clearEpoch = _saveEpoch;
  _markCleared(null);
  return _Clear(null, clearEpoch, () {
    for (final (store, unsaved) in stores) {
      _resaveUnlessClearedAgain(
        store.persistKey,
        clearEpoch,
        () => store._resaveAfterFailedClear(unsaved, clearEpoch),
      );
    }
    for (final hooks in cells) {
      final key = hooks.key;
      if (key == null) continue;
      _resaveUnlessClearedAgain(
        key,
        clearEpoch,
        () => hooks.resaveAfterFailedClear(clearEpoch),
      );
    }
  });
}

/// Records a clear of [key] (see [_markCleared]) and returns it as a
/// [_Clear]: its `failed` puts back the save it drops (of a store or a
/// collection cell with that key), so a change made just before a failed
/// `clearPersisted` is still written.
_Clear _dropSavesForKey(String key) {
  final store = _pendingSaves[key];
  final unsaved =
      store != null &&
          store._saveScheduled &&
          !identical(store._unsaved, _nothingToSave)
      ? store._unsaved
      : _nothingToSave;
  final hooks = _pendingCollectionSaves[key];
  final cell = hooks != null && hooks.saveScheduled ? hooks : null;
  final clearEpoch = _saveEpoch;
  _markCleared(key);
  return _Clear(key, clearEpoch, () {
    if (!identical(unsaved, _nothingToSave)) {
      _resaveUnlessClearedAgain(
        key,
        clearEpoch,
        () => store!._resaveAfterFailedClear(unsaved, clearEpoch),
      );
    }
    if (cell != null) {
      _resaveUnlessClearedAgain(
        key,
        clearEpoch,
        () => cell.resaveAfterFailedClear(clearEpoch),
      );
    }
  });
}

/// A clear of saved state whose storage call has not finished yet, made by
/// [_dropSavesForClear] / [_dropSavesForKey]. The caller reports the
/// outcome with [succeeded] or [failed].
final class _Clear {
  _Clear(this.key, this.epoch, this._undo) {
    _pendingClears.add(this);
  }

  /// The key cleared, or null for every key.
  final String? key;

  /// The [_saveEpoch] this clear was recorded at.
  final int epoch;

  final void Function() _undo;

  /// Saves an earlier failed clear put off until this one ends: run when
  /// this one fails too, dropped when it succeeds.
  final List<void Function()> _onFail = [];

  void succeeded() {
    _pendingClears.remove(this);
    if (key == null) {
      if (epoch > _succeededAll) _succeededAll = epoch;
    } else if (epoch > (_succeededKeys[key!] ?? -1)) {
      _succeededKeys[key!] = epoch;
    }
    _onFail.clear();
  }

  void failed() {
    _pendingClears.remove(this);
    _undo();
    final waiting = [..._onFail];
    _onFail.clear();
    for (final resave in waiting) {
      resave();
    }
  }
}

/// Clears whose storage call has not finished, oldest first.
final List<_Clear> _pendingClears = [];

/// The [_saveEpoch] of the newest clear of everything that succeeded, or -1.
int _succeededAll = -1;

/// The [_saveEpoch] of the newest clear of each key that succeeded.
final Map<String, int> _succeededKeys = {};

/// Runs [resave] (the save a clear at [clearEpoch] dropped, put back as that
/// clear failed) unless [key] was cleared again after it (not when a later
/// clear succeeded, and only once a later clear still running fails) or a
/// newer save of [key] was scheduled after it.
void _resaveUnlessClearedAgain(
  String key,
  int clearEpoch,
  void Function() resave,
) {
  if (_succeededAll > clearEpoch ||
      (_succeededKeys[key] ?? -1) > clearEpoch) {
    return;
  }
  // A change after the clear, by this or another instance with the same key,
  // was saved or is waiting: the older dropped value must not overwrite it.
  if ((_newestSaveOf[key] ?? -1) > clearEpoch) return;
  for (final later in _pendingClears) {
    if (later.epoch > clearEpoch && (later.key == null || later.key == key)) {
      later._onFail.add(
        () => _resaveUnlessClearedAgain(key, clearEpoch, resave),
      );
      return;
    }
  }
  resave();
}

/// Whether [key] was cleared after a change made at [epoch].
bool _clearedSince(String key, int epoch) =>
    _clearedAll >= epoch || (_clearedKeys[key] ?? -1) >= epoch;

/// The storage saved values go to: [Lucia.storage], or, when it is not
/// set, the default one (see [Lucia.storage]). Null when there is none.
LuciaStorage? _currentStorage() => Lucia._storage ?? _defaultStorage();

/// [_currentStorage], or a [StateError] naming [what] needs it.
LuciaStorage _requireStorage(String what) {
  final storage = _currentStorage();
  if (storage == null) {
    throw StateError(
      'Lucia.storage is not set, and this platform has no default storage, '
      'but $what needs one. Set it at startup, before the first saved value '
      'is read: Lucia.storage = await openStorage(directory: path);',
    );
  }
  return storage;
}

/// The in-memory storage of the running test, or null outside tests.
LuciaStorage? _testStorage() {
  final Object? test = Zone.current[#test.invoker];
  if (test != null) {
    try {
      return _storagePerTest[test] ??= MemoryStorage();
    } on ArgumentError {
      // Not usable as an Expando key; fall back to the shared one.
    }
  } else if (!runningFlutterTest) {
    return null;
  }
  return _sharedTestStorage ??= MemoryStorage();
}

final Expando<MemoryStorage> _storagePerTest = Expando('Lucia test storage');
MemoryStorage? _sharedTestStorage;

/// The storage Lucia picks when [Lucia.storage] is not set: the test's
/// in-memory one inside a test, otherwise the app's default storage,
/// opened now and kept in [Lucia.storage]. When it fails to open (a
/// read-only folder, say), the error is recorded once and this run keeps
/// saved values in memory: stores start from their initial state.
LuciaStorage? _defaultStorage() {
  final test = _testStorage();
  if (test != null) return test;
  LuciaStorage? opened;
  try {
    opened = openDefaultStorage();
  } on UnsupportedError {
    return null;
  } catch (error, stackTrace) {
    opened = MemoryStorage();
    Lucia.recordError(
      error,
      stackTrace,
      reason:
          'Lucia could not open its default storage, so saved values are '
          'kept in memory for this run only: $error',
    );
  }
  if (opened == null) return null;
  Lucia._storage = opened;
  Lucia._storagePicked = true;
  return opened;
}

/// The key that marks a saved value as wrapped with a version and times.
/// State written without versions or expiry is saved bare, exactly as
/// `toJson` made it, so older data and older Lucia versions read it.
const String _sealKey = r'$lucia';

/// Whether [json] saved bare would read back as an envelope: a map with
/// the [_sealKey] entry. Such a value is always saved wrapped.
bool _looksSealed(Object? json) => json is Map && json.containsKey(_sealKey);

int? _earlier(int? a, int? b) => a == null
    ? b
    : b == null
    ? a
    : (a < b ? a : b);

/// Wraps [json] with its [version], when it was saved ([savedAt], epoch
/// milliseconds) and when it expires ([expiresAt], epoch milliseconds, or
/// null).
Object? _sealSaved(Object? json, int version, int? savedAt, int? expiresAt) => {
  _sealKey: 1,
  'v': version,
  'at': ?savedAt,
  'exp': ?expiresAt,
  'data': json,
};

/// A saved value opened: current-version [json], and what the envelope said.
final class _Opened {
  _Opened(this.json, this.migrated, this.savedAt, this.expiresAt);
  final Object? json;
  final bool migrated;
  final int? savedAt;
  final int? expiresAt;
}

/// Unwraps [saved] for a store at [version]: checks expiry (the envelope's
/// own, and [maxAge] from the save time) and runs [migrate] one version at
/// a time. Null means the saved value is expired or has no migration.
/// Throws a [StateError] for data saved by a newer version.
_Opened? _openSaved(
  Object? saved, {
  required int version,
  required Object? Function(int fromVersion, Object? json) migrate,
  required Duration? maxAge,
}) {
  var json = saved;
  var savedVersion = 1;
  int? savedAt;
  int? expiresAt;
  // An envelope always has `data`; a bare map that an older version saved
  // with a `$lucia` entry usually has not.
  if (saved is Map && saved[_sealKey] == 1 && saved.containsKey('data')) {
    final v = saved['v'];
    savedVersion = v is int ? v : 1;
    final at = saved['at'];
    savedAt = at is int ? at : null;
    final exp = saved['exp'];
    expiresAt = exp is int ? exp : null;
    json = saved['data'];
  }
  final now = DateTime.now().millisecondsSinceEpoch;
  if (expiresAt != null && now >= expiresAt) return null;
  if (maxAge != null &&
      (savedAt == null || now - savedAt >= maxAge.inMilliseconds)) {
    return null;
  }
  if (savedVersion > version) {
    throw StateError(
      'Saved state is version $savedVersion but this app reads up to '
      'version $version (saved by a newer app version?). It was ignored; '
      'the next change saves over it.',
    );
  }
  var migrated = false;
  for (var from = savedVersion; from < version; from++) {
    final next = migrate(from, json);
    if (next == null) return null;
    json = next;
    migrated = true;
  }
  return _Opened(json, migrated, savedAt, expiresAt);
}
