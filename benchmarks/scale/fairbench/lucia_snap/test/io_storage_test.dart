// openStorage and the VM stub of WebStorage.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart';
import 'app_folder_shim.dart';

void main() {
  test('openStorage opens FileStorage in directory', () async {
    final dir = Directory.systemTemp.createTempSync('lucia_open');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = await openStorage(directory: dir.path, fileName: 'a.json');
    await s.write('k', [1]);
    expect(File('${dir.path}/a.json').existsSync(), isTrue);
  });

  group('openStorage() with no directory: the app data folder', () {
    test('Android: next to the cache folder Flutter gives dart:io', () {
      for (final temp in [
        '/data/user/0/com.example.notes/code_cache',
        '/data/user/0/com.example.notes/cache/',
      ]) {
        expect(
          appDataFolder(os: 'android', systemTemp: temp, environment: {}),
          '/data/user/0/com.example.notes/files',
        );
      }
      expect(
        appDataFolder(
          os: 'android',
          systemTemp: '/data/user/10/com.example.notes/code_cache',
          environment: {},
        ),
        '/data/user/10/com.example.notes/files',
      );
    });

    test('Android outside Flutter says how to fix it', () {
      expect(
        () => appDataFolder(
          os: 'android',
          systemTemp: '/data/local/tmp',
          environment: {},
        ),
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            allOf(contains('openStorage(directory:'), contains('lucia_paths')),
          ),
        ),
      );
    });

    test('iOS: Application Support in the app container', () {
      // Real iOS: the environment is empty; the temp folder is <container>/tmp.
      expect(
        appDataFolder(
          os: 'ios',
          environment: {},
          systemTemp: '/var/mobile/Containers/Data/Application/X/tmp/',
        ),
        '/var/mobile/Containers/Data/Application/X/Library/Application Support',
      );
      expect(
        appDataFolder(
          os: 'ios',
          environment: {'HOME': '/var/mobile/X/'},
          systemTemp: '/private/tmp/other',
        ),
        '/var/mobile/X/Library/Application Support',
      );
      expect(
        () => appDataFolder(os: 'ios', environment: {}, systemTemp: '/x/y'),
        throwsUnsupportedError,
      );
    });

    test('macOS: container when sandboxed, bundle id folder otherwise', () {
      expect(
        appDataFolder(
          os: 'macos',
          environment: {
            'HOME': '/Users/me/Library/Containers/com.example.notes/Data',
            'APP_SANDBOX_CONTAINER_ID': 'com.example.notes',
          },
          executable: '/Applications/Notes.app/Contents/MacOS/Notes',
        ),
        '/Users/me/Library/Containers/com.example.notes/Data/Library/'
        'Application Support',
      );
      final app = Directory.systemTemp.createTempSync('lucia_bundle');
      addTearDown(() => app.deleteSync(recursive: true));
      Directory(
        '${app.path}/Notes.app/Contents/MacOS',
      ).createSync(recursive: true);
      final exe = '${app.path}/Notes.app/Contents/MacOS/Notes';
      final plist = File('${app.path}/Notes.app/Contents/Info.plist');
      plist.writeAsStringSync(
        '<?xml version="1.0"?><plist><dict><key>CFBundleName</key>'
        '<string>Notes</string><key>CFBundleIdentifier</key>\n\t'
        '<string>com.example.notes</string></dict></plist>',
      );
      expect(
        appDataFolder(
          os: 'macos',
          environment: {'HOME': '/Users/me'},
          executable: exe,
        ),
        '/Users/me/Library/Application Support/com.example.notes',
      );
      // A binary plist or none: the executable's name, like lucia_paths.
      plist.writeAsBytesSync([0x62, 0x70, 0x6c, 0xff, 0xfe, 0x00]);
      expect(
        appDataFolder(
          os: 'macos',
          environment: {'HOME': '/Users/me'},
          executable: exe,
        ),
        '/Users/me/Library/Application Support/Notes',
      );
      expect(
        appDataFolder(
          os: 'macos',
          environment: {'HOME': '/Users/me'},
          executable: '/usr/local/bin/tool',
        ),
        '/Users/me/Library/Application Support/tool',
      );
    });

    test('Linux: XDG_DATA_HOME, else ~/.local/share, one folder per app', () {
      expect(
        appDataFolder(
          os: 'linux',
          environment: {'XDG_DATA_HOME': '/data/', 'HOME': '/home/me'},
          executable: '/opt/notes/notes',
        ),
        '/data/notes',
      );
      expect(
        appDataFolder(
          os: 'linux',
          environment: {'XDG_DATA_HOME': 'relative', 'HOME': '/home/me'},
          executable: '/opt/notes/notes',
        ),
        '/home/me/.local/share/notes',
      );
    });

    test('a dart run program: a folder per script, not one for all', () {
      const home = {'HOME': '/home/me'};
      expect(
        appDataFolder(
          os: 'linux',
          environment: home,
          executable: '/sdk/bin/dart',
          script: Uri.file('/work/tools/bin/sync_tool.dart'),
        ),
        '/home/me/.local/share/dart/sync_tool',
      );
      expect(
        appDataFolder(
          os: 'macos',
          environment: {'HOME': '/Users/me'},
          executable: '/sdk/bin/dart',
          script: Uri.file(
            '/work/app/.dart_tool/pub/bin/my_cli/serve.dart-3.14.3.snapshot',
          ),
        ),
        '/Users/me/Library/Application Support/dart/my_cli.serve',
      );
      expect(
        appDataFolder(
          os: 'linux',
          environment: home,
          executable: '/sdk/bin/dartaotruntime',
          script: Uri.file('/work/.dart_tool/pub/bin/my_cli/my_cli.aot'),
        ),
        '/home/me/.local/share/dart/my_cli',
      );
      expect(
        appDataFolder(
          os: 'windows',
          environment: {'APPDATA': r'C:\Users\me\AppData\Roaming'},
          executable: r'C:\sdk\bin\dart.exe',
          script: Uri.file(r'C:\work\tool.dart', windows: true),
        ),
        r'C:\Users\me\AppData\Roaming\dart\tool',
      );
      // Apps keep their folder.
      expect(
        appDataFolder(
          os: 'linux',
          environment: home,
          executable: '/opt/notes/notes',
          script: Uri.file('/work/tool.dart'),
        ),
        '/home/me/.local/share/notes',
      );
    });

    test('Windows: %APPDATA%, else the profile, safe folder name', () {
      expect(
        appDataFolder(
          os: 'windows',
          environment: {r'APPDATA': r'C:\Users\me\AppData\Roaming\'},
          executable: r'C:\Apps\Notes.exe',
        ),
        r'C:\Users\me\AppData\Roaming\Notes',
      );
      expect(
        appDataFolder(
          os: 'windows',
          environment: {'USERPROFILE': r'C:\Users\me'},
          executable: r'C:\Apps\a:b..exe',
        ),
        r'C:\Users\me\AppData\Roaming\a_b',
      );
      expect(
        () => appDataFolder(os: 'windows', environment: {}, executable: 'x'),
        throwsUnsupportedError,
      );
    });

    test('other systems say so', () {
      expect(
        () => appDataFolder(os: 'fuchsia', environment: {}),
        throwsUnsupportedError,
      );
    });
  });

  test('WebStorage outside a browser says so', () {
    expect(WebStorage.new, throwsUnsupportedError);
    expect(WebStorage.open(), throwsUnsupportedError);
    expect(IndexedDbStorage.open(), throwsUnsupportedError);
  });

  test('FileStorage.clear empties the file', () async {
    final dir = Directory.systemTemp.createTempSync('lucia_clear');
    addTearDown(() => dir.deleteSync(recursive: true));
    final s = await FileStorage.open(dir);
    await s.write('a', 1);
    await s.write('b', 2);
    Lucia.storage = s;
    await Lucia.clearPersisted();
    Lucia.storage = null;
    expect(s.read('a'), isNull);
    final again = await FileStorage.open(dir);
    expect(again.read('b'), isNull);
  });
}
