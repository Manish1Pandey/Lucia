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
  FileStorage._(this._shared);

  /// Opens (or creates) the storage file in [directory]. A file that cannot
  /// be parsed is kept as `<name>.corrupt` and storage starts empty.
  ///
  /// Every `FileStorage` of this program on the same file (the default
  /// storage Lucia opens, `openStorage()`, a second [open]) shares one
  /// in-memory copy and one writer, so none of them erases the keys
  /// another one wrote.
  static Future<FileStorage> open(
    Directory directory, {
    String fileName = 'lucia_state.json',
  }) async {
    await directory.create(recursive: true);
    final shared = _SharedFile.of(
      '${await directory.resolveSymbolicLinks()}'
      '${Platform.pathSeparator}$fileName',
    );
    if (shared.stale) {
      final changes = shared.changes;
      final file = shared.file;
      final text = file.existsSync()
          ? _decode(await file.readAsBytes())
          : null;
      // Another storage on this file may have changed it meanwhile.
      if (changes == shared.changes && shared.stale) {
        if (!shared.load(text)) await file.rename('${file.path}.corrupt');
      }
    }
    return FileStorage._(shared);
  }

  /// [open] without waiting: reads the file at once. Lucia uses it to open
  /// its default storage when `Lucia.storage` is not set; prefer [open]
  /// at startup for a large file.
  static FileStorage openSync(
    Directory directory, {
    String fileName = 'lucia_state.json',
  }) {
    directory.createSync(recursive: true);
    final shared = _SharedFile.of(
      '${directory.resolveSymbolicLinksSync()}'
      '${Platform.pathSeparator}$fileName',
    );
    if (shared.stale) {
      final file = shared.file;
      final text = file.existsSync() ? _decode(file.readAsBytesSync()) : null;
      if (!shared.load(text)) {
        file.renameSync('${file.path}.corrupt');
      }
    }
    return FileStorage._(shared);
  }

  /// The file's bytes as UTF-8 text. Bytes that are not UTF-8 give `''`,
  /// which is not JSON either: the file is kept as `.corrupt` like any
  /// other file that cannot be parsed.
  static String _decode(List<int> bytes) {
    try {
      return utf8.decode(bytes);
    } on FormatException {
      return '';
    }
  }

  final _SharedFile _shared;

  @override
  Object? read(String key) => _shared.data[key];

  @override
  Future<void> write(String key, Object? value) {
    _shared.data[key] = jsonDecode(jsonEncode(value));
    return _shared.flush();
  }

  @override
  Future<void> delete(String key) {
    _shared.data.remove(key);
    return _shared.flush();
  }

  @override
  Future<void> clear() {
    _shared.data.clear();
    return _shared.flush();
  }
}

/// The in-memory copy and the writer of one storage file, shared by every
/// [FileStorage] on that file in this program.
final class _SharedFile {
  _SharedFile(String path) : file = File(path);

  static final Map<String, _SharedFile> _open = {};

  static _SharedFile of(String path) => _open[path] ??= _SharedFile(path);

  final File file;
  final Map<String, Object?> data = {};
  Future<void> _writing = Future<void>.value();
  Future<void>? _queued;

  /// Writes started and not finished.
  int _busy = 0;

  /// Counts changes, to notice one made while the file was being read.
  int changes = 0;

  /// What the file looked like when last read or written (see [_stamp]);
  /// null when it did not exist, `''` before the first read.
  String? _seen = '';

  /// Whether the file must be read again: never read, or changed by
  /// something else since (deleted, replaced). Never while a write waits.
  bool get stale => _busy == 0 && _seen != _stamp();

  String? _stamp() {
    final stat = file.statSync();
    if (stat.type == FileSystemEntityType.notFound) return null;
    return '${stat.modified.microsecondsSinceEpoch}:${stat.size}';
  }

  /// Replaces [data] with the file's [text] (null: no file). Returns false
  /// when the text is not a JSON object; [data] is then empty.
  bool load(String? text) {
    data.clear();
    var ok = true;
    if (text != null) {
      try {
        final decoded = jsonDecode(text);
        if (decoded is! Map<String, Object?>) {
          throw const FormatException('not a JSON object');
        }
        data.addAll(decoded);
      } on FormatException {
        ok = false;
      }
    }
    _seen = ok ? _stamp() : null;
    return ok;
  }

  /// One write at a time; changes made while a write waits join it.
  Future<void> flush() {
    changes++;
    final queued = _queued;
    if (queued != null) return queued;
    _busy++;
    final next = _writing.then((_) {
      _queued = null;
      return _writeNow();
    });
    _queued = next;
    _writing = next.then<void>(
      (_) {
        _busy--;
      },
      onError: (Object _) {
        _busy--;
        _seen = ''; // unknown now: read the file again at the next open
      },
    );
    return next;
  }

  Future<void> _writeNow() async {
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(jsonEncode(data), flush: true);
    await temp.rename(file.path);
    _seen = _stamp();
  }
}
