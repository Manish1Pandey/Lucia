import '../core.dart';
import 'open_io.dart' if (dart.library.js_interop) 'open_web.dart';

/// Opens the storage that works on this platform, for `Lucia.storage`:
/// `WebStorage` (browser `localStorage`) in a web build, `FileStorage` in
/// [directory] everywhere else.
///
/// ```dart
/// Lucia.storage = await openStorage(directory: appDir.path);
/// ```
///
/// [directory] is needed outside the browser (a path, from `dart:io` or
/// `package:lucia_paths`); the browser ignores it. [fileName] is the
/// `FileStorage` file; [webPrefix] starts every `localStorage` item name.
/// Throws an [ArgumentError] when [directory] is missing where files are
/// used.
Future<LuciaStorage> openStorage({
  String? directory,
  String fileName = 'lucia_state.json',
  String webPrefix = 'lucia:',
}) => openStorageImpl(
  directory: directory,
  fileName: fileName,
  webPrefix: webPrefix,
);
