/// Web stand-in for `FileStorage`: the web has no files, so `FileStorage`
/// there keeps the state in the browser's `localStorage` (Lucia's
/// `WebStorage`). An app that also runs on phones and desktops therefore
/// builds and runs for web unchanged: `Lucia.storage = await
/// FileStorage.open(directory)` just works, and the state survives
/// reloads.
library;

import 'package:lucia/lucia.dart';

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
      return FileStorage._(WebStorage(prefix: 'lucia:$fileName:'), null);
    }
    // Items an older version saved as `lucia:lucia_state.json:<key>` are
    // still read, and moved over when read.
    return FileStorage._(
      WebStorage(),
      WebStorage(prefix: 'lucia:$_defaultName:'),
    );
  }

  static const String _defaultName = 'lucia_state.json';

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
  @override
  Future<void> clear() async {
    await _web.clear();
    await _old?.clear();
  }
}
