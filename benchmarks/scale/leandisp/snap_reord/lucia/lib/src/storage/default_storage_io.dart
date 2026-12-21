// The default storage where dart:io exists: a FileStorage in the app's
// own data folder, the same one `openStorage()` gives.
import 'dart:io';

import '../../file_storage.dart';
import '../core.dart';
import 'app_folder_io.dart';

/// Whether this program runs under `flutter test` (it sets FLUTTER_TEST).
final bool runningFlutterTest = Platform.environment.containsKey(
  'FLUTTER_TEST',
);

/// The storage Lucia opens when `Lucia.storage` is not set. Throws an
/// [UnsupportedError] when the app's data folder cannot be found.
LuciaStorage? openDefaultStorage() =>
    FileStorage.openSync(Directory(appDataFolder()));
