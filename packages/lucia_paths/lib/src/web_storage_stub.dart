// Off the web `storageInAppData` (lucia_paths.dart) opens `FileStorage`,
// so this is never reached.
import 'package:lucia/lucia.dart' show WebStorage;

/// Stand-in: browser storage exists only on the web.
WebStorage openWebStorage(String fileName) =>
    throw UnsupportedError('localStorage exists only in a browser.');
