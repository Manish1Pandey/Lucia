import 'package:lucia/lucia.dart';

/// The file the kitchen sink keeps its state in (not used in a browser).
const stateFile = 'kitchen_sink.json';

/// Whether this build runs in a browser.
const isWeb = true;

/// IndexedDB, database `lucia` + 'ks:'.
Future<LuciaStorage> openBaseStorage() =>
    openStorage(web: WebBackend.indexedDb, webPrefix: 'ks:');

/// Browsers have no folders: lucia_paths throws UnsupportedError there.
Future<({String data, String cache})> folders() async =>
    (data: 'none (web)', cache: 'none (web)');

/// No file in a browser.
Future<String?> rawStateFile() async => null;

/// No folders in a browser.
Future<String> cacheRoundTrip(String text) async =>
    throw UnsupportedError('no folders on the web');

/// Nothing to delete in a browser.
Future<void> deleteStateFile() async {}

/// The IndexedDB storage, opened again (loads everything from the database).
Future<LuciaStorage> reopenFromDisk() => openBaseStorage();
