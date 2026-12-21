import 'dart:io';

import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_paths/lucia_paths.dart';

/// The file the kitchen sink keeps its state in.
const stateFile = 'kitchen_sink.json';

/// Whether this build runs in a browser.
const isWeb = false;

/// Opens the storage under the cipher: `kitchen_sink.json` in
/// `appDataDirectory()`.
Future<LuciaStorage> openBaseStorage() =>
    fileStorageInAppData(fileName: stateFile);

/// The app's data and cache folders, from lucia_paths.
Future<({String data, String cache})> folders() async =>
    (data: (await appDataDirectory()).path, cache: (await cacheDirectory()).path);

/// The state file as it is on disk (null before the first save).
Future<String?> rawStateFile() async {
  final file = File('${(await appDataDirectory()).path}/$stateFile');
  return file.existsSync() ? file.readAsString() : null;
}

/// Writes and reads a file in the cache folder; returns what was read.
Future<String> cacheRoundTrip(String text) async {
  final file = File('${(await cacheDirectory()).path}/ks_probe.txt');
  await file.writeAsString(text, flush: true);
  return file.readAsString();
}

/// Removes the state file (a fresh install).
Future<void> deleteStateFile() async {
  final file = File('${(await appDataDirectory()).path}/$stateFile');
  if (file.existsSync()) await file.delete();
}

/// The FileStorage the app uses, opened again from disk.
Future<LuciaStorage> reopenFromDisk() async =>
    FileStorage.open(await appDataDirectory(), fileName: stateFile);
