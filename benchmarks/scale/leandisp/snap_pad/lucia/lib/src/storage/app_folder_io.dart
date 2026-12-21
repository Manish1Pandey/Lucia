import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

/// The app's own folder for data it must keep, found in Dart alone (no
/// plugin, no platform channel, so no `WidgetsFlutterBinding` is needed).
/// It is the same folder as `appDataDirectory()` in `package:lucia_paths`:
///
/// | Platform | Folder                                                   |
/// | -------- | -------------------------------------------------------- |
/// | Android  | `Context.getFilesDir()`                                  |
/// | iOS      | `Library/Application Support` in the app's container      |
/// | macOS    | `~/Library/Application Support` (sandboxed: the container's; otherwise with a `/<bundle id>` subfolder) |
/// | Linux    | `$XDG_DATA_HOME/<app id>` or `~/.local/share/<app id>`   |
/// | Windows  | `%APPDATA%\<app>`                                        |
///
/// A program started with `dart run` (or `dart script.dart`,
/// `dartaotruntime`) runs in the shared `dart` executable, so on macOS,
/// Linux and Windows its folder is named after the script instead:
/// `<base>/dart/<script>`, or `<base>/dart/<package>.<script>` for
/// `dart run package:script`.
///
/// [environment], [systemTemp], [executable], [script] and [os] replace
/// the process values (for tests). Throws [UnsupportedError] when the
/// folder cannot be found; the message names `package:lucia_paths` as the
/// way out.
String appDataFolder({
  Map<String, String>? environment,
  String? systemTemp,
  String? executable,
  Uri? script,
  String? os,
}) {
  final env = environment ?? Platform.environment;
  final exe = executable ?? Platform.resolvedExecutable;
  String name(String separator) => _appName(exe, separator, script);
  switch (os ?? Platform.operatingSystem) {
    case 'android':
      // Flutter's engine sets dart:io's temp folder to
      // Context.getCodeCacheDir() (or getCacheDir() when that is missing).
      // Both sit directly in the app's data folder, next to `files`.
      final temp = _trimEnd(systemTemp ?? Directory.systemTemp.path, '/');
      final cut = temp.lastIndexOf('/');
      final name = temp.substring(cut + 1);
      if (cut <= 0 || (name != 'code_cache' && name != 'cache')) {
        throw _unsupported(
          'the temp folder $temp is not an Android app cache folder '
          '(is this a Flutter app?)',
        );
      }
      return '${temp.substring(0, cut)}/files';
    case 'ios':
      // Dart gives iOS apps an empty environment (no HOME), but its temp
      // folder is NSTemporaryDirectory(): `tmp` in the app's container.
      final temp = _trimEnd(systemTemp ?? Directory.systemTemp.path, '/');
      final cut = temp.lastIndexOf('/');
      final home = cut > 0 && temp.substring(cut + 1) == 'tmp'
          ? temp.substring(0, cut)
          : _home(env);
      return '$home/Library/Application Support';
    case 'macos':
      final support = '${_home(env)}/Library/Application Support';
      // Inside the App Sandbox HOME is already the app's own container.
      if (env['APP_SANDBOX_CONTAINER_ID'] != null) return support;
      return '$support/${_bundleId(exe) ?? name('/')}';
    case 'linux':
      final data = env['XDG_DATA_HOME'];
      final base = data != null && data.startsWith('/')
          ? _trimEnd(data, '/')
          : '${_home(env)}/.local/share';
      final id = _gtkApplicationId();
      return '$base/${id != null && id.isNotEmpty ? id : name('/')}';
    case 'windows':
      final appData = env['APPDATA'];
      String base;
      if (appData != null && appData.isNotEmpty) {
        base = _trimEnd(appData, r'\');
      } else {
        final profile = env['USERPROFILE'];
        if (profile == null || profile.isEmpty) {
          throw _unsupported('neither %APPDATA% nor %USERPROFILE% is set');
        }
        base = '${_trimEnd(profile, r'\')}\\AppData\\Roaming';
      }
      final app = name(r'\');
      final parts = [
        for (final part
            in app.startsWith('dart/') ? ['dart', app.substring(5)] : [app])
          part
              .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
              .replaceFirst(RegExp(r'[. ]+$'), ''),
      ];
      final folder = parts.map((p) => p.isEmpty ? 'app' : p).join(r'\');
      return '$base\\$folder';
    case final other:
      throw _unsupported('no app folder is known on $other');
  }
}

UnsupportedError _unsupported(String why) => UnsupportedError(
  'openStorage() could not find the app folder: $why. Pass '
  'openStorage(directory: ...) with a folder of your choice, or use '
  "package:lucia_paths' fileStorageInAppData().",
);

String _home(Map<String, String> env) {
  final home = env['HOME'];
  if (home == null || !home.startsWith('/')) {
    throw _unsupported('HOME is not set to an absolute path');
  }
  return _trimEnd(home, '/');
}

/// `CFBundleIdentifier` from the app bundle's Info.plist
/// (`<App>.app/Contents/MacOS/<exe>` -> `<App>.app/Contents/Info.plist`),
/// or null outside a bundle or when the file is not an XML plist.
String? _bundleId(String exe) {
  final macOs = exe.lastIndexOf('/');
  final contents = macOs > 0 ? exe.lastIndexOf('/', macOs - 1) : -1;
  if (contents <= 0 || exe.substring(contents + 1, macOs) != 'MacOS') {
    return null;
  }
  final plist = File('${exe.substring(0, contents)}/Info.plist');
  try {
    final match = RegExp(
      r'<key>CFBundleIdentifier</key>\s*<string>([^<]+)</string>',
    ).firstMatch(plist.readAsStringSync());
    final id = match?.group(1)?.trim();
    return id == null || id.isEmpty ? null : id;
  } on FileSystemException {
    return null;
  } on FormatException {
    return null; // a binary plist: not UTF-8 text
  }
}

/// The id of the running GTK application (`g_application_get_default()`),
/// or null when the process has none. Flutter's Linux runner links GTK, so
/// GIO's functions are found in the process itself.
String? _gtkApplicationId() {
  try {
    final process = DynamicLibrary.process();
    final getDefault = process
        .lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>(
          'g_application_get_default',
        );
    final app = getDefault();
    if (app == nullptr) return null;
    final getId = process
        .lookupFunction<
          Pointer<Uint8> Function(Pointer<Void>),
          Pointer<Uint8> Function(Pointer<Void>)
        >('g_application_get_application_id');
    final id = getId(app);
    if (id == nullptr) return null;
    var length = 0;
    while (id[length] != 0) {
      length++;
    }
    return utf8.decode(id.asTypedList(length));
  } on ArgumentError {
    return null; // GIO is not loaded in this process (not a GTK app)
  }
}

/// The app's folder name: the executable's name, or `dart/<script>` when
/// the executable is the Dart VM itself (see `appDataFolder`).
String _appName(String exe, String separator, Uri? script) {
  final name = _executableName(exe, separator);
  if (name != 'dart' && name != 'dartaotruntime') return name;
  final path = (script ?? Platform.script).pathSegments
      .where((s) => s.isNotEmpty)
      .toList();
  if (path.isEmpty) return name;
  var file = path.last;
  final dot = file.indexOf('.');
  if (dot > 0) file = file.substring(0, dot);
  // `dart run package:tool` runs `.dart_tool/pub/bin/<package>/<tool>...`.
  final n = path.length;
  if (n >= 4 && path[n - 3] == 'bin' && path[n - 4] == 'pub') {
    final package = path[n - 2];
    if (package != file) file = '$package.$file';
  }
  return 'dart/$file';
}

/// The last part of [path] without a `.exe` ending.
String _executableName(String path, String separator) {
  var name = path.substring(path.lastIndexOf(separator) + 1);
  if (name.toLowerCase().endsWith('.exe')) {
    name = name.substring(0, name.length - 4);
  }
  return name;
}

String _trimEnd(String value, String char) {
  var end = value.length;
  while (end > 1 && value[end - 1] == char) {
    end--;
  }
  return value.substring(0, end);
}
