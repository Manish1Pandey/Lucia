// Web FileStorage (localStorage) clears like the file version. Run with
// `flutter test --platform chrome test/web_file_storage_test.dart`.
@TestOn('browser')
library;

import 'package:flutter_lucia/no_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart' show WebStorage;

void main() {
  test('clear removes the saved keys', () async {
    final storage = await FileStorage.open(null, fileName: 'clear_test');
    await storage.write('a', 1);
    await storage.write('b', 'x');
    expect(storage.read('a'), 1);
    await storage.clear();
    expect(storage.read('a'), isNull);
    expect(storage.read('b'), isNull);
  });

  test(
    'the default FileStorage is the default storage (same prefix)',
    () async {
      final storage = await FileStorage.open(null);
      await WebStorage().write('fresh_shared', {'dark': true});
      expect(storage.read('fresh_shared'), {'dark': true});
      await storage.write('fresh_back', 2);
      expect(WebStorage().read('fresh_back'), 2);
      await storage.delete('fresh_shared');
      await storage.delete('fresh_back');
    },
  );

  test('items saved under the old prefix are read and moved', () async {
    final old = WebStorage(prefix: 'lucia:lucia_state.json:');
    await old.write('fresh_old', [1, 2]);
    final storage = FileStorage.openSync(null);
    expect(storage.read('fresh_old'), [1, 2]);
    await Future<void>.delayed(Duration.zero);
    expect(WebStorage().read('fresh_old'), [1, 2]);
    expect(old.read('fresh_old'), isNull);
    await storage.delete('fresh_old');
    expect(storage.read('fresh_old'), isNull);
  });
}
