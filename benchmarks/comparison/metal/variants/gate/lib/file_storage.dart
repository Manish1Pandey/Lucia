/// File-backed storage for `Persist` stores (FR-26). Not for web.
library;

import 'dart:convert';
import 'dart:io';

import 'src/core.dart';

/// Keeps all persisted state in one JSON file, loaded once at [open] and
/// rewritten atomically (temp file + rename) after changes.
///
/// ```dart
/// // package:lucia_paths finds the app's folder, no other packages needed:
/// Lucia.storage = await FileStorage.open(await appDataDirectory());
/// // or in one call: Lucia.storage = await fileStorageInAppData();
/// ```
final class FileStorage implements ClearableStorage {
  FileStorage._(this._file, this._data);

  /// Opens (or creates) the storage file in [directory]. A file that cannot
  /// be parsed is kept as `<name>.corrupt` and storage starts empty.
  static Future<FileStorage> open(
    Directory directory, {
    String fileName = 'lucia_state.json',
  }) async {
    await directory.create(recursive: true);
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    var data = <String, Object?>{};
    if (file.existsSync()) {
      try {
        final decoded = jsonDecode(await file.readAsString());
        if (decoded is! Map<String, Object?>) {
          throw const FormatException('not a JSON object');
        }
        data = decoded;
      } on FormatException {
        await file.rename('${file.path}.corrupt');
      }
    }
    return FileStorage._(file, data);
  }

  final File _file;
  final Map<String, Object?> _data;
  Future<void> _writing = Future<void>.value();
  Future<void>? _queued;

  @override
  Object? read(String key) => _data[key];

  @override
  Future<void> write(String key, Object? value) {
    _data[key] = jsonDecode(jsonEncode(value));
    return _flush();
  }

  @override
  Future<void> delete(String key) {
    _data.remove(key);
    return _flush();
  }

  @override
  Future<void> clear() {
    _data.clear();
    return _flush();
  }

  /// One write at a time; changes made while a write waits join it.
  Future<void> _flush() {
    final queued = _queued;
    if (queued != null) return queued;
    final next = _writing.then((_) {
      _queued = null;
      return _writeNow();
    });
    _queued = next;
    _writing = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Future<void> _writeNow() async {
    final temp = File('${_file.path}.tmp');
    await temp.writeAsString(jsonEncode(_data), flush: true);
    await temp.rename(_file.path);
  }
}
