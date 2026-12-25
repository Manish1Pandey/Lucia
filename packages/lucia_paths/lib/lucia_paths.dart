/// The app's own data and cache folders, found with Lucia's own platform
/// code (no other packages), and Lucia's `FileStorage` opened in one call.
///
/// ```dart
/// Future<void> main() async {
///   WidgetsFlutterBinding.ensureInitialized();
///   Lucia.storage = await fileStorageInAppData();
///   runApp(const App());
/// }
/// ```
///
/// | Platform | [appDataDirectory]                       | [cacheDirectory]                     |
/// | -------- | ---------------------------------------- | ------------------------------------ |
/// | Android  | `Context.getFilesDir()`                  | `Context.getCacheDir()`              |
/// | iOS      | `Library/Application Support`            | `Library/Caches`                     |
/// | macOS    | `~/Library/Application Support[/<id>]`   | `~/Library/Caches[/<id>]`            |
/// | Linux    | `$XDG_DATA_HOME/<app id>`                | `$XDG_CACHE_HOME/<app id>`           |
/// | Windows  | `%APPDATA%\<app>`                        | `%LOCALAPPDATA%\<app>`               |
///
/// On macOS `<id>` (the bundle id) is added only outside the App Sandbox;
/// inside it the folders are already the app's own. The web has no
/// folders: there these functions throw [UnsupportedError]; use
/// [storageInAppData] for saved state on every platform.
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart' show LuciaStorage;

import 'src/platform.dart';
import 'src/web_storage_stub.dart'
    if (dart.library.js_interop) 'src/web_storage_web.dart';

export 'src/desktop.dart' show LuciaPathsLinux, LuciaPathsWindows;
export 'src/platform.dart'
    show LuciaPathsException, LuciaPathsPlatform, MethodChannelLuciaPaths;

/// The folder for the app's own files that must be kept: settings, saved
/// state, databases. Private to the app, created if missing, and the same
/// on every call. Not cleared by the system.
///
/// Throws [UnsupportedError] on the web, and [LuciaPathsException] when the
/// platform cannot give the folder.
Future<Directory> appDataDirectory() =>
    _directory('appDataDirectory', (p) => p.appDataPath());

/// The folder for files the app can rebuild: downloads, thumbnails. The
/// system may clear it when space runs low (Android, iOS, macOS). Created
/// if missing.
///
/// Throws [UnsupportedError] on the web, and [LuciaPathsException] when the
/// platform cannot give the folder.
Future<Directory> cacheDirectory() =>
    _directory('cacheDirectory', (p) => p.cachePath());

/// Opens Lucia's [FileStorage] in [appDataDirectory]: the usual way to set
/// `Lucia.storage` at startup.
///
/// ```dart
/// Lucia.storage = await fileStorageInAppData();
/// ```
///
/// [fileName] is passed to [FileStorage.open]; apps that keep several
/// storages give each its own name.
Future<FileStorage> fileStorageInAppData({
  String fileName = 'lucia_state.json',
}) async => FileStorage.open(await appDataDirectory(), fileName: fileName);

/// The storage that works on this platform, for `Lucia.storage`: browser
/// `localStorage` (`WebStorage`) on the web, [FileStorage] in
/// [appDataDirectory] everywhere else.
///
/// ```dart
/// Lucia.storage = await storageInAppData();
/// ```
///
/// On the web the default [fileName] gives the same storage Lucia opens by
/// itself and `openStorage()` (items named `lucia:<key>`); items an older
/// version saved as `lucia:lucia_state.json:<key>` are moved over. Another
/// [fileName] keeps its items as `lucia:<fileName>:<key>`, the same as
/// flutter_lucia's web `FileStorage`, out of reach of the default
/// storage's clear there.
Future<LuciaStorage> storageInAppData({
  String fileName = 'lucia_state.json',
}) async => kIsWeb
    ? openWebStorage(fileName)
    : await fileStorageInAppData(fileName: fileName);

Future<Directory> _directory(
  String name,
  Future<String> Function(LuciaPathsPlatform platform) path,
) async {
  if (kIsWeb) {
    throw UnsupportedError(
      'lucia_paths: $name() is not available on the web, which has no '
      'app folders. For saved state on the web use '
      'Lucia.storage = await storageInAppData() (browser localStorage).',
    );
  }
  final directory = Directory(await path(LuciaPathsPlatform.instance));
  await directory.create(recursive: true);
  return directory;
}
