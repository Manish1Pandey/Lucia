import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia/src/storage/app_folder_io.dart';
import 'package:lucia_paths/lucia_paths.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('openStorage() uses the lucia_paths app data folder', (_) async {
    // ignore: avoid_print
    print('LUCIA_ENV temp=${Directory.systemTemp.path} keys=${Platform.environment.keys.toList()} exe=${Platform.resolvedExecutable}');
    final native0 = (await appDataDirectory()).path;
    // ignore: avoid_print
    print('LUCIA_NATIVE $native0');
    final dart = appDataFolder();
    final native = (await appDataDirectory()).path;
    // ignore: avoid_print
    print('LUCIA_FOLDER dart=$dart native=$native temp=${Directory.systemTemp.path}');
    expect(Directory(dart).resolveSymbolicLinksSync(),
        Directory(native).resolveSymbolicLinksSync());
    final s = await openStorage(fileName: 'folder_check.json');
    await s.write('k', 42);
    expect(File('$native/folder_check.json').existsSync(), isTrue);
    final again = await openStorage(fileName: 'folder_check.json');
    expect(again.read('k'), 42);
  });
}
