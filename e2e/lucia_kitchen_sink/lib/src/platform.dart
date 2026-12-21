// Storage and folders, per platform: files in the app's data folder
// (lucia_paths) on phones and desktops, IndexedDB in a browser.
export 'platform_io.dart' if (dart.library.js_interop) 'platform_web.dart';
