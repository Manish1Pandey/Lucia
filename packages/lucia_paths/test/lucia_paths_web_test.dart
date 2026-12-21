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
}
