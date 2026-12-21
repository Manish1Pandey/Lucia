import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import '../core.dart';

@JS('indexedDB')
external _IdbFactory get _indexedDB;

extension type _IdbFactory._(JSObject _) implements JSObject {
  external _IdbOpenRequest open(String name, [int version]);
}

extension type _IdbRequest._(JSObject _) implements JSObject {
  external JSAny? get result;
  external JSAny? get error;
  external set onsuccess(JSFunction? handler);
  external set onerror(JSFunction? handler);
}

extension type _IdbOpenRequest._(JSObject _) implements _IdbRequest {
  external set onupgradeneeded(JSFunction? handler);
  external set onblocked(JSFunction? handler);
}

extension type _IdbDb._(JSObject _) implements JSObject {
  external _IdbTx transaction(String store, String mode);
  external _IdbStore createObjectStore(String name);
  external JSObject get objectStoreNames;
  external int get version;
  external void close();
  external set onversionchange(JSFunction? handler);
}

extension type _IdbTx._(JSObject _) implements JSObject {
  external _IdbStore objectStore(String name);
  external JSAny? get error;
  external set oncomplete(JSFunction? handler);
  external set onerror(JSFunction? handler);
  external set onabort(JSFunction? handler);
}

extension type _IdbStore._(JSObject _) implements JSObject {
  external _IdbRequest put(JSAny value, String key);
  external _IdbRequest delete(String key);
  external _IdbRequest clear();
  external _IdbRequest getAll();
  external _IdbRequest getAllKeys();
}

Future<JSAny?> _done(_IdbRequest request) {
  final completer = Completer<JSAny?>();
  request.onsuccess = ((JSAny _) => completer.complete(request.result)).toJS;
  request.onerror = ((JSAny _) => completer.completeError(
    StateError('IndexedDB request failed: ${request.error}'),
  )).toJS;
  return completer.future;
}

/// Keeps `Persist` state in the browser's IndexedDB: for more data than
/// `localStorage` takes (about 5 MB), such as saved offline copies of
/// large lists.
///
/// ```dart
/// Lucia.storage = await IndexedDbStorage.open();
/// // or: await openStorage(web: WebBackend.indexedDb)
/// ```
///
/// `LuciaStorage` reads are synchronous but IndexedDB is not, so [open]
/// loads every saved value into memory once; reads then come from memory
/// and each write goes to the database in its own transaction, in order.
/// The whole content therefore must fit in memory. A write's future
/// completes when the browser has committed it, and fails if it cannot
/// (quota, blocked). Data is readable by scripts of the site: wrap in
/// `CipherStorage` for secrets.
final class IndexedDbStorage implements ClearableStorage {
  IndexedDbStorage._(this._name, this._db, this._store, this._data);

  /// Opens (creating if needed) the database [name] and loads its values.
  /// [store] names the object store inside it. Throws a [StateError] when
  /// the browser has no IndexedDB or refuses it (some private windows).
  static Future<IndexedDbStorage> open({
    String name = 'lucia',
    String store = 'state',
  }) async {
    if (!globalContext.has('indexedDB')) {
      throw StateError('This browser has no IndexedDB.');
    }
    try {
      final db = await _openDb(name, store);
      // Until the storage below follows it: close for an upgrade elsewhere
      // (reads already asked for still complete), reopen once made.
      var closed = false;
      db.onversionchange = ((JSAny _) {
        closed = true;
        db.close();
      }).toJS;
      final tx = db.transaction(store, 'readonly');
      final objects = tx.objectStore(store);
      final keys = _done(objects.getAllKeys());
      final values = _done(objects.getAll());
      final keyList = (await keys as JSArray<JSAny?>).toDart;
      final valueList = (await values as JSArray<JSAny?>).toDart;
      final data = <String, Object?>{};
      for (var i = 0; i < keyList.length; i++) {
        // `isA`, not `is`: under dart2wasm `is` cannot test JS types.
        final key = keyList[i];
        final text = valueList[i];
        if (!key.isA<JSString>() || !text.isA<JSString>()) continue;
        try {
          data[(key as JSString).toDart] = jsonDecode(
            (text as JSString).toDart,
          );
        } on FormatException {
          // Damaged: skipped, state starts fresh for that key.
        }
      }
      final storage = IndexedDbStorage._(name, db, store, data);
      closed ? storage._reopen() : storage._follow(db);
      return storage;
    } catch (error) {
      if (error is StateError) rethrow;
      throw StateError('This browser refused IndexedDB: $error');
    }
  }

  /// Opens the database [name] with the object store [store] in it. A
  /// database that exists without that store (another store name was
  /// opened first) is upgraded to the next version to add it; the
  /// connections of this page close and reopen for that (see [_follow]).
  static Future<_IdbDb> _openDb(String name, String store) async {
    for (var attempt = 0; ; attempt++) {
      // No version: the current one (1 for a new database).
      var db = await _openAt(name, store, null);
      if (_holds(db, store)) return db;
      final next = db.version + 1;
      db.close();
      try {
        db = await _openAt(name, store, next);
      } on StateError {
        // Another tab upgraded first (VersionError): look again.
        if (attempt < 3) continue;
        rethrow;
      }
      if (_holds(db, store)) return db;
      db.close();
      if (attempt >= 3) throw StateError('IndexedDB: cannot add "$store".');
    }
  }

  static Future<_IdbDb> _openAt(String name, String store, int? version) {
    final request = version == null
        ? _indexedDB.open(name)
        : _indexedDB.open(name, version);
    request.onupgradeneeded = ((JSAny _) {
      final db = request.result as _IdbDb;
      if (!_holds(db, store)) db.createObjectStore(store);
    }).toJS;
    return _done(request).then((db) => db as _IdbDb);
  }

  static bool _holds(_IdbDb db, String store) => db.objectStoreNames
      .callMethod<JSBoolean>('contains'.toJS, store.toJS)
      .toDart;

  final String _name;
  _IdbDb _db;
  final String _store;
  final Map<String, Object?> _data;

  /// Set while [_db] is reopened after another connection upgraded the
  /// database; writes wait for it, in order.
  Future<_IdbDb>? _reopening;

  /// Closes [db] when another connection needs a newer version (it would
  /// wait for that forever), then reopens it at that version.
  void _follow(_IdbDb db) {
    db.onversionchange = ((JSAny _) {
      db.close();
      if (identical(db, _db)) _reopen();
    }).toJS;
  }

  void _reopen() {
    final reopened = _openDb(_name, _store);
    _reopening = reopened;
    reopened.then(
      (fresh) {
        if (identical(_reopening, reopened)) _reopening = null;
        _db = fresh;
        _follow(fresh);
      },
      onError: (Object _) {
        // Writes waiting on it fail with this error; later ones with the
        // closed database's.
        if (identical(_reopening, reopened)) _reopening = null;
      },
    );
  }

  @override
  Object? read(String key) => _data[key];

  @override
  Future<void> write(String key, Object? value) {
    final text = jsonEncode(value);
    _data[key] = jsonDecode(text);
    return _commit((store) => store.put(text.toJS, key));
  }

  @override
  Future<void> delete(String key) {
    _data.remove(key);
    return _commit((store) => store.delete(key));
  }

  @override
  Future<void> clear() {
    _data.clear();
    return _commit((store) => store.clear());
  }

  /// Runs [body] in one write transaction; completes when it is committed.
  Future<void> _commit(void Function(_IdbStore store) body) {
    final reopening = _reopening;
    if (reopening != null) return reopening.then((_) => _commit(body));
    final completer = Completer<void>();
    try {
      final tx = _db.transaction(_store, 'readwrite');
      tx.oncomplete = ((JSAny _) => completer.complete()).toJS;
      tx.onerror = ((JSAny _) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('IndexedDB write failed: ${tx.error}'),
          );
        }
      }).toJS;
      tx.onabort = ((JSAny _) {
        if (!completer.isCompleted) {
          completer.completeError(
            StateError('IndexedDB write aborted (storage full?): ${tx.error}'),
          );
        }
      }).toJS;
      body(tx.objectStore(_store));
    } catch (error, stackTrace) {
      if (!completer.isCompleted) completer.completeError(error, stackTrace);
    }
    return completer.future;
  }
}
