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

  test('clearing the default storage keeps items a 0.8.1 named storage '
      'saved', () async {
    // lucia_paths 0.8.1 wrote storageInAppData(fileName: 'notes.json')
    // items as 'lucia:notes.json:<key>' and listed the name nowhere. Its
    // default storage used 'lucia:lucia_state.json:<key>', the sign that
    // the site ran 0.8.1.
    final old = WebStorage(prefix: '');
    await old.write('lucia:lucia_state.json:paths_moved', 3);
    await old.write('lucia:lucia_state.json:moved.group:k', 4);
    await old.write('lucia:old_notes.json:k', 1);
    await old.write('lucia:old_plain:k', 5);
    await old.write('lucia:paths_own', 2);
    final storage = await storageInAppData();
    await (storage as ClearableStorage).clear();
    expect(old.read('lucia:old_notes.json:k'), 1);
    expect(old.read('lucia:old_plain:k'), 5);
    expect(old.read('lucia:paths_own'), null);
    expect(old.read('lucia:paths_moved'), null);
    expect(old.read('lucia:moved.group:k'), null);
    final notes = await storageInAppData(fileName: 'old_notes.json');
    expect(notes.read('k'), 1);
    await notes.delete('k');
    await old.delete('lucia:old_plain:k');
  });

  test('clearing the default storage removes its keys shaped like '
      '`a.b:c`', () async {
    // Without a 0.8.1 default item, 'lucia:cart.items:user1' is the
    // default storage's key 'cart.items:user1', not a named storage.
    await WebStorage().write('cart.items:user1', 1);
    final storage = await storageInAppData();
    await (storage as ClearableStorage).clear();
    expect(WebStorage().read('cart.items:user1'), null);
    expect(
      WebStorage(prefix: '').read('lucia-file-storage-names'),
      isNot(contains('cart.items')),
    );
  });
}
