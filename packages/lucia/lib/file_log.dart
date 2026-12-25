/// Rolling log files for `Lucia.logger` (FR-46). Not for web.
library;

import 'dart:convert';
import 'dart:io';

import 'src/core.dart';

/// Writes log lines to `<name>.log` in a folder, rolling to
/// `<name>.1.log` ... `<name>.<keep>.log` when a file passes [maxBytes].
/// Each line is written straight away, so the lines before a crash are
/// on disk.
///
/// ```dart
/// final dir = await appDataDirectory(); // package:lucia_paths
/// Lucia.logger.sinks.add(FileSink(Directory('${dir.path}/logs')));
/// ```
final class FileSink extends LogSink {
  /// Logs to [directory] (created if missing).
  FileSink(
    this.directory, {
    this.name = 'lucia',
    this.maxBytes = 1024 * 1024,
    this.keep = 3,
  }) {
    if (maxBytes < 1) throw ArgumentError.value(maxBytes, 'maxBytes');
    if (keep < 0) throw ArgumentError.value(keep, 'keep');
    directory.createSync(recursive: true);
    _size = _current.existsSync() ? _current.lengthSync() : 0;
  }

  /// The folder holding the files.
  final Directory directory;

  /// The file name without extension.
  final String name;

  /// Size after which the file rolls over.
  final int maxBytes;

  /// How many rolled-over files to keep.
  final int keep;

  late int _size;
  RandomAccessFile? _open;

  File get _current => File('${directory.path}/$name.log');
  File _rolled(int i) => File('${directory.path}/$name.$i.log');

  /// The log files, newest first: for attaching to a bug report.
  List<File> get files => [
    if (_current.existsSync()) _current,
    for (var i = 1; i <= keep; i++)
      if (_rolled(i).existsSync()) _rolled(i),
  ];

  @override
  void write(LogRecord record) {
    final bytes = utf8.encode('$record\n');
    if ((_open != null || _size > 0) && !_current.existsSync()) {
      // The app deleted the file (say after uploading [files]), maybe
      // before the first write or after [close]: an open handle writes to
      // the removed file, and the old size no longer counts, so start a
      // new one.
      try {
        _open?.closeSync();
      } catch (_) {}
      _open = null;
      _size = 0;
    }
    if (_size > 0 && _size + bytes.length > maxBytes) _roll();
    (_open ??= _openCurrent()).writeFromSync(bytes);
    _size += bytes.length;
  }

  RandomAccessFile _openCurrent() {
    if (!directory.existsSync()) directory.createSync(recursive: true);
    return _current.openSync(mode: FileMode.append);
  }

  void _roll() {
    // The size resets even when a rename fails, so the next write opens a
    // fresh file instead of rolling (and throwing) again; files the app
    // deleted (say after uploading [files]) are skipped.
    _size = 0;
    _open?.closeSync();
    _open = null;
    if (keep == 0) {
      if (_current.existsSync()) _current.deleteSync();
    } else {
      final oldest = _rolled(keep);
      if (oldest.existsSync()) oldest.deleteSync();
      for (var i = keep - 1; i >= 1; i--) {
        final file = _rolled(i);
        if (file.existsSync()) file.renameSync(_rolled(i + 1).path);
      }
      if (_current.existsSync()) _current.renameSync(_rolled(1).path);
    }
  }

  @override
  Future<void> flush() async => _open?.flushSync();

  @override
  Future<void> close() async {
    _open?.closeSync();
    _open = null;
  }
}
