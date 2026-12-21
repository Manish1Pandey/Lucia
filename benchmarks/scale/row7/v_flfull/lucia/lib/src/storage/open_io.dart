import 'dart:io';

import '../../file_storage.dart';
import '../core.dart';
import 'app_folder_io.dart';
import 'storage_backend.dart';

/// See `openStorage` in `lucia.dart`. This is the version for platforms
/// with files: [directory], or the app's own data folder when it is null.
Future<LuciaStorage> openStorageImpl({
  String? directory,
  String fileName = 'lucia_state.json',
  String webPrefix = 'lucia:',
  WebBackend web = WebBackend.localStorage,
}) async => FileStorage.open(
  Directory(directory ?? appDataFolder()),
  fileName: fileName,
);
