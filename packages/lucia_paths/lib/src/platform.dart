import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'desktop.dart';

/// Thrown when the platform cannot give a folder.
final class LuciaPathsException implements Exception {
  /// Creates the exception with a [message] and the platform [cause], if
  /// any.
  const LuciaPathsException(this.message, [this.cause]);

  /// What went wrong.
  final String message;

  /// The platform error behind it, if any.
  final Object? cause;

  @override
  String toString() =>
      'LuciaPathsException: $message${cause == null ? '' : ' ($cause)'}';
}

/// Where the folder paths come from on the current platform.
///
/// Lucia picks the right one by itself; set [instance] only to support
/// another platform or to fake folders in tests.
abstract base class LuciaPathsPlatform {
  /// Const constructor for subclasses.
  const LuciaPathsPlatform();

  static LuciaPathsPlatform? _instance;

  /// The implementation in use. Chosen from [defaultTargetPlatform] on
  /// first use, unless a plugin registration or the app set one before.
  static LuciaPathsPlatform get instance =>
      _instance ??= forPlatform(defaultTargetPlatform);

  static set instance(LuciaPathsPlatform value) => _instance = value;

  /// Forgets the chosen implementation, so the next use chooses again.
  @visibleForTesting
  static void debugReset() => _instance = null;

  /// The implementation Lucia uses on [platform].
  static LuciaPathsPlatform forPlatform(TargetPlatform platform) =>
      switch (platform) {
        TargetPlatform.android ||
        TargetPlatform.iOS ||
        TargetPlatform.macOS => const MethodChannelLuciaPaths(),
        TargetPlatform.linux => LuciaPathsLinux(),
        TargetPlatform.windows => LuciaPathsWindows(),
        TargetPlatform.fuchsia => throw UnsupportedError(
          'lucia_paths does not support Fuchsia. Set '
          'LuciaPathsPlatform.instance to your own implementation.',
        ),
      };

  /// Absolute path of the app data folder.
  Future<String> appDataPath();

  /// Absolute path of the cache folder.
  Future<String> cachePath();
}

/// Android, iOS and macOS: asks Lucia's native plugin (Kotlin, Swift) over
/// the `dev.lucia/paths` method channel. The native side creates the
/// folders.
final class MethodChannelLuciaPaths extends LuciaPathsPlatform {
  /// Creates the channel implementation.
  const MethodChannelLuciaPaths();

  /// The channel shared with the native plugin.
  static const MethodChannel channel = MethodChannel('dev.lucia/paths');

  @override
  Future<String> appDataPath() => _ask('appDataDirectory');

  @override
  Future<String> cachePath() => _ask('cacheDirectory');

  Future<String> _ask(String method) async {
    final String? path;
    try {
      path = await channel.invokeMethod<String>(method);
    } on MissingPluginException catch (error) {
      throw LuciaPathsException(
        'the lucia_paths native plugin is not registered. After adding '
        'lucia_paths, stop the app and run it again: hot restart and hot '
        'reload do not load new plugins',
        error,
      );
    } on PlatformException catch (error) {
      throw LuciaPathsException('the platform could not give $method', error);
    }
    if (path == null || path.isEmpty) {
      throw LuciaPathsException('the platform returned no path for $method');
    }
    return path;
  }
}
