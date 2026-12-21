// The native and desktop folders (method channel, Linux, Windows): these
// use real temp folders, so VM only. The web behaviour is in
// lucia_paths_web_test.dart.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_paths/lucia_paths.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('lucia_paths_test');
    LuciaPathsPlatform.debugReset();
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(MethodChannelLuciaPaths.channel, null);
    debugDefaultTargetPlatformOverride = null;
    LuciaPathsPlatform.debugReset();
    temp.deleteSync(recursive: true);
  });

  /// Answers the channel like the native plugin would, recording calls.
  List<String> fakeNative(Map<String, Object?> answers) {
    final calls = <String>[];
    messenger.setMockMethodCallHandler(MethodChannelLuciaPaths.channel, (
      call,
    ) async {
      calls.add(call.method);
      final answer = answers[call.method];
      if (answer is PlatformException) throw answer;
      return answer;
    });
    return calls;
  }

  for (final platform in [
    TargetPlatform.android,
    TargetPlatform.iOS,
    TargetPlatform.macOS,
  ]) {
    group('${platform.name} (method channel)', () {
      setUp(() => debugDefaultTargetPlatformOverride = platform);

      test('uses the native plugin', () {
        expect(LuciaPathsPlatform.instance, isA<MethodChannelLuciaPaths>());
      });

      test('appDataDirectory and cacheDirectory return the native folders, '
          'created if missing', () async {
        final data = '${temp.path}/files';
        final cache = '${temp.path}/cache';
        final calls = fakeNative({
          'appDataDirectory': data,
          'cacheDirectory': cache,
        });
        final dataDir = await appDataDirectory();
        final cacheDir = await cacheDirectory();
        expect(dataDir.path, data);
        expect(cacheDir.path, cache);
        expect(dataDir.existsSync() && cacheDir.existsSync(), isTrue);
        expect(calls, ['appDataDirectory', 'cacheDirectory']);
      });

      test('a native error becomes a LuciaPathsException', () async {
        fakeNative({
          'appDataDirectory': PlatformException(
            code: 'lucia_paths_failed',
            message: 'disk full',
          ),
        });
        await expectLater(
          appDataDirectory(),
          throwsA(
            isA<LuciaPathsException>()
                .having((e) => e.cause, 'cause', isA<PlatformException>())
                .having((e) => '$e', 'text', contains('disk full')),
          ),
        );
      });

      test('no path from the platform is an error', () async {
        fakeNative({'cacheDirectory': null});
        await expectLater(
          cacheDirectory(),
          throwsA(
            isA<LuciaPathsException>().having(
              (e) => e.message,
              'message',
              contains('no path'),
            ),
          ),
        );
      });

      test('a missing plugin says to restart the app', () async {
        await expectLater(
          appDataDirectory(),
          throwsA(
            isA<LuciaPathsException>()
                .having((e) => e.cause, 'cause', isA<MissingPluginException>())
                .having((e) => e.message, 'message', contains('hot restart')),
          ),
        );
      });

      test('fileStorageInAppData opens FileStorage there', () async {
        fakeNative({'appDataDirectory': '${temp.path}/files'});
        final storage = await fileStorageInAppData(fileName: 'state.json');
        await storage.write('k', {'n': 1});
        expect(
          File('${temp.path}/files/state.json').readAsStringSync(),
          '{"k":{"n":1}}',
        );
        final reopened = await fileStorageInAppData(fileName: 'state.json');
        expect(reopened.read('k'), {'n': 1});
      });
    });
  }

  group('linux (Dart)', () {
    test('is chosen on Linux', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      expect(LuciaPathsPlatform.instance, isA<LuciaPathsLinux>());
    });

    test('registerWith installs it', () {
      LuciaPathsLinux.registerWith();
      expect(LuciaPathsPlatform.instance, isA<LuciaPathsLinux>());
    });

    test('uses XDG_DATA_HOME and XDG_CACHE_HOME', () async {
      final linux = LuciaPathsLinux(
        environment: {
          'HOME': '/home/u',
          'XDG_DATA_HOME': '/data/',
          'XDG_CACHE_HOME': '/tmp/c',
        },
        applicationId: 'com.example.notes',
      );
      expect(await linux.appDataPath(), '/data/com.example.notes');
      expect(await linux.cachePath(), '/tmp/c/com.example.notes');
    });

    test('falls back to ~/.local/share and ~/.cache; relative XDG values '
        'are ignored', () async {
      final linux = LuciaPathsLinux(
        environment: {'HOME': '/home/u/', 'XDG_DATA_HOME': 'relative'},
        applicationId: 'notes',
      );
      expect(await linux.appDataPath(), '/home/u/.local/share/notes');
      expect(await linux.cachePath(), '/home/u/.cache/notes');
    });

    test('without HOME or XDG it fails clearly', () async {
      final linux = LuciaPathsLinux(environment: {}, applicationId: 'notes');
      await expectLater(
        linux.appDataPath(),
        throwsA(isA<LuciaPathsException>()),
      );
    });

    test('without an app id it uses the executable name', () {
      final linux = LuciaPathsLinux(environment: {'HOME': '/home/u'});
      expect(linux.applicationId, isNotEmpty);
      expect(linux.applicationId, isNot(contains('/')));
    });

    test('appDataDirectory creates the folder', () async {
      LuciaPathsPlatform.instance = LuciaPathsLinux(
        environment: {'HOME': temp.path},
        applicationId: 'com.example.notes',
      );
      final dir = await appDataDirectory();
      expect(dir.path, '${temp.path}/.local/share/com.example.notes');
      expect(dir.existsSync(), isTrue);
    });
  });

  group('windows (Dart)', () {
    test('is chosen on Windows', () {
      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      expect(LuciaPathsPlatform.instance, isA<LuciaPathsWindows>());
    });

    test('registerWith installs it', () {
      LuciaPathsWindows.registerWith();
      expect(LuciaPathsPlatform.instance, isA<LuciaPathsWindows>());
    });

    test(r'uses %APPDATA% and %LOCALAPPDATA%', () async {
      final windows = LuciaPathsWindows(
        environment: {
          'APPDATA': r'C:\Users\u\AppData\Roaming\',
          'LOCALAPPDATA': r'C:\Users\u\AppData\Local',
        },
        appName: 'notes',
      );
      expect(await windows.appDataPath(), r'C:\Users\u\AppData\Roaming\notes');
      expect(await windows.cachePath(), r'C:\Users\u\AppData\Local\notes');
    });

    test(r'falls back to %USERPROFILE%', () async {
      final windows = LuciaPathsWindows(
        environment: {'USERPROFILE': r'C:\Users\u'},
        appName: 'notes',
      );
      expect(await windows.appDataPath(), r'C:\Users\u\AppData\Roaming\notes');
      expect(await windows.cachePath(), r'C:\Users\u\AppData\Local\notes');
    });

    test('without any folder variable it fails clearly', () async {
      final windows = LuciaPathsWindows(environment: {}, appName: 'notes');
      await expectLater(
        windows.cachePath(),
        throwsA(isA<LuciaPathsException>()),
      );
    });

    test('app names lose characters Windows forbids', () {
      expect(LuciaPathsWindows(appName: 'my:app?. ').appName, 'my_app_');
      expect(LuciaPathsWindows(appName: '...').appName, 'app');
    });

    test('without a name it uses the executable name', () {
      final name = LuciaPathsWindows(environment: {}).appName;
      expect(name, isNotEmpty);
      expect(name.toLowerCase(), isNot(endsWith('.exe')));
    });
  });

  test('Fuchsia is refused with a clear message', () {
    expect(
      () => LuciaPathsPlatform.forPlatform(TargetPlatform.fuchsia),
      throwsA(isA<UnsupportedError>()),
    );
  });

  test('Lucia.storage can be set from fileStorageInAppData', () async {
    LuciaPathsPlatform.instance = LuciaPathsLinux(
      environment: {'XDG_DATA_HOME': temp.path},
      applicationId: 'app',
    );
    Lucia.storage = await fileStorageInAppData();
    addTearDown(() => Lucia.storage = null);
    expect(Lucia.storage, isA<LuciaStorage>());
    expect(Directory('${temp.path}/app').existsSync(), isTrue);
  });
}
