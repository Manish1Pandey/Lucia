// On the web there are no app folders: the folder functions throw a clear
// UnsupportedError and storageInAppData gives browser localStorage.
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_paths/lucia_paths.dart';

void main() {
  test('appDataDirectory and cacheDirectory say the web has no folders', () {
    for (final call in [appDataDirectory, cacheDirectory]) {
      expect(
        call,
        throwsA(
          isA<UnsupportedError>().having(
            (e) => e.message,
            'message',
            contains('storageInAppData'),
          ),
        ),
      );
    }
  });

  test('fileStorageInAppData throws the same error', () {
    expect(fileStorageInAppData, throwsA(isA<UnsupportedError>()));
  });

  test('storageInAppData opens WebStorage that keeps values', () async {
    final storage = await storageInAppData(fileName: 'web_test.json');
    expect(storage, isA<WebStorage>());
    await storage.write('k', {'n': 1});
    final again = await storageInAppData(fileName: 'web_test.json');
    expect(again.read('k'), {'n': 1});
    await again.write('k', null);
  });

  test('storageInAppData with the default name is Lucia\'s default '
      'storage', () async {
    // Lucia's default storage and openStorage() use WebStorage() on the web.
    await WebStorage().write('paths_k', 'v');
    final storage = await storageInAppData();
    expect(storage.read('paths_k'), 'v');
    await storage.write('paths_k2', 2);
    expect(WebStorage().read('paths_k2'), 2);
    await WebStorage().delete('paths_k');
    await WebStorage().delete('paths_k2');
  });

  test('storageInAppData moves items saved under the old prefix', () async {
    await WebStorage(prefix: 'lucia:lucia_state.json:').write('old_k', 7);
    final storage = await storageInAppData();
    expect(storage.read('old_k'), 7);
    expect(WebStorage(prefix: 'lucia:lucia_state.json:').read('old_k'), null);
    await storage.delete('old_k');
  });

  test('a named storageInAppData is registered like FileStorage', () async {
    await storageInAppData(fileName: 'named_paths.json');
    final names = WebStorage(prefix: '').read('lucia-file-storage-names');
    expect(names, contains('named_paths.json'));
  });
}
