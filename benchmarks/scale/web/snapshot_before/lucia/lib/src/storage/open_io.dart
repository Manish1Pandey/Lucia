import 'dart:io';

import '../../file_storage.dart';
import '../core.dart';

/// See `openStorage` in `lucia.dart`. This is the version for platforms
/// with files.
Future<LuciaStorage> openStorageImpl({
  String? directory,
  String fileName = 'lucia_state.json',
  String webPrefix = 'lucia:',
}) {
  if (directory == null) {
    throw ArgumentError(
      'openStorage needs directory: outside the browser the state is kept '
      'in a file there (package:lucia_paths gives the app folder).',
    );
  }
  return FileStorage.open(Directory(directory), fileName: fileName);
}
