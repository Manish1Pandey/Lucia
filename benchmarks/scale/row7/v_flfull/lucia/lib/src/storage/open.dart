import '../core.dart';
import 'open_io.dart' if (dart.library.js_interop) 'open_web.dart';
import 'storage_backend.dart';

/// Opens the storage that works on this platform, for `Lucia.storage`:
/// `WebStorage` (browser `localStorage`) in a web build, `FileStorage`
/// everywhere else. With no [directory] the file goes in the app's own data
/// folder, so one line at startup is enough on every platform:
///
/// ```dart
/// Future<void> main() async {
///   Lucia.storage = await openStorage();
///   runApp(const App());
/// }
/// ```
///
/// The app folder is found in Dart alone (no plugin, no
/// `WidgetsFlutterBinding.ensureInitialized()` first). It is the folder
/// `appDataDirectory()` of `package:lucia_paths` gives: Android
/// `Context.getFilesDir()`, iOS and macOS `Library/Application Support`
/// (outside the macOS App Sandbox with a `/<bundle id>` subfolder), Linux
/// `$XDG_DATA_HOME/<app id>`, Windows `%APPDATA%\<app>`. Pass [directory] (a
/// path) to use another folder; the browser ignores it. Throws an
/// [UnsupportedError] when no app folder can be found (for example a plain
/// Dart program on Android); pass [directory] there.
///
/// [web] picks the browser store: `WebBackend.localStorage` (the default:
/// simple, about 5 MB) or `WebBackend.indexedDb` (far more room; loaded
/// into memory at start). [fileName] is the `FileStorage` file;
/// [webPrefix] starts every `localStorage` item name (or names the
/// database `lucia<webPrefix>`).
Future<LuciaStorage> openStorage({
  String? directory,
  String fileName = 'lucia_state.json',
  String webPrefix = 'lucia:',
  WebBackend web = WebBackend.localStorage,
}) => openStorageImpl(
  directory: directory,
  fileName: fileName,
  webPrefix: webPrefix,
  web: web,
);
