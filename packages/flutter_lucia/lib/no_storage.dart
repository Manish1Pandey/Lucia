/// Web stand-in for `FileStorage`: the web has no files, so `FileStorage`
/// there keeps the state in the browser's `localStorage` (Lucia's
/// `WebStorage`). An app that also runs on phones and desktops therefore
/// builds and runs for web unchanged: `Lucia.storage = await
/// FileStorage.open(directory)` just works, and the state survives
/// reloads.
library;

import 'dart:convert';

import 'package:lucia/lucia.dart';

import 'src/local_storage_stub.dart'
    if (dart.library.js_interop) 'src/local_storage_web.dart';

/// `FileStorage` for the browser: same calls as the file version, backed by
/// `localStorage` (about 5 MB per site; see `WebStorage`).
final class FileStorage implements ClearableStorage {
  FileStorage._(this._web, this._old);

  /// Opens browser storage. [directory] is accepted as any object and
  /// ignored, so code that passes a `Directory` still compiles; [fileName]
  /// keeps apart several storages on one site (it becomes part of every
  /// `localStorage` item name). With the default [fileName] it is the same
  /// storage as Lucia's default storage and `openStorage()`: items named
  /// `lucia:<key>`.
  static Future<FileStorage> open(
    Object? directory, {
    String fileName = 'lucia_state.json',
  }) async => openSync(directory, fileName: fileName);

  /// [open] without waiting, as on other platforms.
  static FileStorage openSync(
    Object? directory, {
    String fileName = 'lucia_state.json',
  }) {
    if (fileName != _defaultName) {
      final storage = WebStorage(prefix: 'lucia:$fileName:');
      _register(fileName);
      return FileStorage._(storage, null);
    }
    // Items an older version saved as `lucia:lucia_state.json:<key>` are
    // still read, and moved over when read.
    return FileStorage._(
      WebStorage(),
      WebStorage(prefix: 'lucia:$_defaultName:'),
    );
  }

  static const String _defaultName = 'lucia_state.json';

  /// The `localStorage` item listing the [fileName]s of named storages, so
  /// that clearing the default storage (prefix `lucia:`) leaves their
  /// items (`lucia:<fileName>:<key>`) alone. Its name does not start with
  /// `lucia:`, so no storage's clear removes it.
  static const String _namesItem = 'lucia-file-storage-names';

  static List<String> _registered() {
    try {
      final text = localStorageApi.getItem(_namesItem);
      if (text == null) return const [];
      final decoded = jsonDecode(text);
      if (decoded is! List) return const [];
      return [
        for (final name in decoded)
          if (name is String) name,
      ];
    } catch (_) {
      return const [];
    }
  }

  static void _register(String fileName) {
    try {
      final names = _registered();
      if (names.contains(fileName)) return;
      localStorageApi.setItem(_namesItem, jsonEncode([...names, fileName]));
    } catch (_) {
      // A full or refused localStorage: the storage itself still works.
    }
  }

  final WebStorage _web;
  final WebStorage? _old;

  @override
  Object? read(String key) {
    final value = _web.read(key);
    final old = _old;
    if (value != null || old == null) return value;
    final moved = old.read(key);
    if (moved != null) {
      _web
          .write(key, moved)
          .then((_) => old.delete(key), onError: (Object _) {});
    }
    return moved;
  }

  @override
  Future<void> write(String key, Object? value) => _web.write(key, value);

  @override
  Future<void> delete(String key) async {
    await _web.delete(key);
    await _old?.delete(key);
  }

  /// Removes every item of this storage (only its own `localStorage` items).
  /// Like `WebStorage().clear()`, the default storage keeps the items of
  /// named storages and of any other `WebStorage` whose prefix starts with
  /// `lucia:` (such as `WebStorage(prefix: 'lucia:admin:')`).
  @override
  Future<void> clear() async {
    final old = _old;
    if (old == null) {
      await _web.clear();
      return;
    }
    // Named storages an older version listed only here: list them with
    // Lucia's WebStorage too (opening one does that), so its clear keeps
    // their items.
    for (final name in _registered()) {
      if (name != _defaultName) WebStorage(prefix: 'lucia:$name:');
    }
    await _web.clear();
    // Items still under the old prefix belong to this storage too.
    await old.clear();
  }
}
