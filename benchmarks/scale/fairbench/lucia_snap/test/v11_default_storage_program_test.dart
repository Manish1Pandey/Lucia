// In a program (not a test) with no Lucia.storage, Lucia opens the app's
// FileStorage in the app data folder. Runs a real `dart run` child
// process, so VM only; kept apart from v11_default_storage_test.dart so the
// browser suites do not compile dart:io process code.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('in a program (no test), with no Lucia.storage', () {
    late Directory home;
    final flutterRoot = Platform.environment['FLUTTER_ROOT'];
    final dart = flutterRoot == null ? 'dart' : '$flutterRoot/bin/dart';

    setUp(() => home = Directory.systemTemp.createTempSync('lucia_home'));
    tearDown(() => home.deleteSync(recursive: true));

    Future<String> run(String what) async {
      final result = await Process.run(
        dart,
        ['run', 'test/_default_storage_app.dart', what],
        environment: {
          'HOME': home.path,
          'XDG_DATA_HOME': '${home.path}/data',
          'PATH': Platform.environment['PATH'] ?? '',
          'PUB_CACHE': ?Platform.environment['PUB_CACHE'],
        },
        includeParentEnvironment: false,
      );
      expect(result.exitCode, 0, reason: '${result.stderr}');
      return '${result.stdout}'.trim().split('\n').last;
    }

    test(
      'opens FileStorage in the app folder; the next run reads it',
      () async {
        expect(await run('write'), 'wrote 7 FileStorage');
        expect(await run('read'), 'read 7 7');
      },
      testOn: 'mac-os || linux',
      timeout: const Timeout.factor(4),
    );

    test(
      'the folder is named after the script, not the shared dart binary',
      () async {
        expect(await run('write'), 'wrote 7 FileStorage');
        final base = Platform.isMacOS
            ? '${home.path}/Library/Application Support'
            : '${home.path}/data';
        expect(
          File('$base/dart/_default_storage_app/lucia_state.json').existsSync(),
          isTrue,
        );
        expect(File('$base/dart/lucia_state.json').existsSync(), isFalse);
      },
      testOn: 'mac-os || linux',
      timeout: const Timeout.factor(4),
    );

    test(
      'a default storage that fails to open: initial values, one report',
      () async {
        final base = Platform.isMacOS
            ? '${home.path}/Library/Application Support'
            : '${home.path}/data';
        Directory(base).createSync(recursive: true);
        File('$base/dart').writeAsStringSync('not a folder');
        // A FileSystemException (its subtype depends on the system).
        expect(
          await run('broken'),
          matches(r'^broken 0 3 MemoryStorage 1 \w*(FileSystem|Path)\w*$'),
        );
      },
      testOn: 'mac-os || linux',
      timeout: const Timeout.factor(4),
    );

    test(
      'setting another storage after that throws',
      () async {
        expect(await run('late-set'), 'StateError');
      },
      testOn: 'mac-os || linux',
      timeout: const Timeout.factor(4),
    );
  });
}
