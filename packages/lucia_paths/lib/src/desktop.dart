import 'dart:io';

import 'platform.dart';
import 'linux_app_id_none.dart'
    if (dart.library.ffi) 'linux_app_id_ffi.dart'
    as gio;

/// Linux, in Dart: the XDG base directories, with one folder per app.
///
/// - data: `$XDG_DATA_HOME/<app id>`, or `~/.local/share/<app id>`
/// - cache: `$XDG_CACHE_HOME/<app id>`, or `~/.cache/<app id>`
///
/// The app id is the GTK application id (`APPLICATION_ID` in the app's
/// `linux/CMakeLists.txt`, e.g. `com.example.notes`), or the executable's
/// name when the app has none.
final class LuciaPathsLinux extends LuciaPathsPlatform {
  /// Creates the Linux implementation. [environment] and [applicationId]
  /// replace the process environment and the detected app id (for tests).
  LuciaPathsLinux({Map<String, String>? environment, String? applicationId})
    : _environment = environment,
      _applicationId = applicationId;

  /// Called by Flutter's plugin registrant on Linux.
  static void registerWith() => LuciaPathsPlatform.instance = LuciaPathsLinux();

  final Map<String, String>? _environment;
  final String? _applicationId;

  Map<String, String> get _env => _environment ?? Platform.environment;

  /// The folder name used for this app.
  String get applicationId {
    final given = _applicationId;
    if (given != null && given.isNotEmpty) return given;
    final id = gio.applicationId();
    if (id != null && id.isNotEmpty) return id;
    return executableName(Platform.resolvedExecutable, separator: '/');
  }

  @override
  Future<String> appDataPath() async =>
      '${_base('XDG_DATA_HOME', '.local/share')}/$applicationId';

  @override
  Future<String> cachePath() async =>
      '${_base('XDG_CACHE_HOME', '.cache')}/$applicationId';

  /// The XDG folder [variable], or [fallback] under the home folder. Per
  /// the XDG spec, a relative or empty value is ignored.
  String _base(String variable, String fallback) {
    final value = _env[variable];
    if (value != null && value.startsWith('/')) return _trimEnd(value, '/');
    final home = _env['HOME'];
    if (home == null || !home.startsWith('/')) {
      throw LuciaPathsException(
        'neither $variable nor HOME is set to an absolute path',
      );
    }
    return '${_trimEnd(home, '/')}/$fallback';
  }
}

/// Windows, in Dart: one folder per app under the user's profile.
///
/// - data: `%APPDATA%\<app>` (roams with the user's profile)
/// - cache: `%LOCALAPPDATA%\<app>` (stays on this machine)
///
/// `<app>` is the executable's name without `.exe`, e.g. `notes` for
/// `notes.exe` (the `BINARY_NAME` in the app's `windows/CMakeLists.txt`).
final class LuciaPathsWindows extends LuciaPathsPlatform {
  /// Creates the Windows implementation. [environment] and [appName]
  /// replace the process environment and the detected name (for tests).
  LuciaPathsWindows({Map<String, String>? environment, String? appName})
    : _environment = environment,
      _appName = appName;

  /// Called by Flutter's plugin registrant on Windows.
  static void registerWith() =>
      LuciaPathsPlatform.instance = LuciaPathsWindows();

  final Map<String, String>? _environment;
  final String? _appName;

  Map<String, String> get _env => _environment ?? Platform.environment;

  /// The folder name used for this app.
  String get appName {
    final given = _appName;
    final name = given != null && given.isNotEmpty
        ? given
        : executableName(Platform.resolvedExecutable, separator: r'\');
    // Characters Windows forbids in file names, and trailing dots/spaces.
    final safe = name
        .replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_')
        .replaceFirst(RegExp(r'[. ]+$'), '');
    return safe.isEmpty ? 'app' : safe;
  }

  @override
  Future<String> appDataPath() async =>
      '${_base('APPDATA', r'AppData\Roaming')}\\$appName';

  @override
  Future<String> cachePath() async =>
      '${_base('LOCALAPPDATA', r'AppData\Local')}\\$appName';

  String _base(String variable, String fallback) {
    final value = _env[variable];
    if (value != null && value.isNotEmpty) return _trimEnd(value, r'\');
    final profile = _env['USERPROFILE'];
    if (profile == null || profile.isEmpty) {
      throw LuciaPathsException('neither %$variable% nor %USERPROFILE% is set');
    }
    return '${_trimEnd(profile, r'\')}\\$fallback';
  }
}

/// The last part of [path] without a `.exe` ending.
String executableName(String path, {required String separator}) {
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
