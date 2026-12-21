import 'dart:io';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:flutter_lucia/testing.dart';

void main() {
  test('R6 two FileStorage objects on one file clobber each other', () async {
    final dir = Directory.systemTemp.createTempSync('lucia_r6');
    // What the default storage opens, and what `await openStorage()` /
    // FileStorage.open(dir) would open for a SyncQueue on the same folder.
    final a = FileStorage.openSync(dir);
    final b = await FileStorage.open(dir);
    await a.write('settings', {'dark': true});
    await b.write('lucia.syncQueue', ['job']);
    final reopened = await FileStorage.open(dir);
    print('R6 settings=${reopened.read('settings')} '
        'queue=${reopened.read('lucia.syncQueue')}');
    expect(reopened.read('settings'), isNotNull,
        reason: 'the first storage\'s value was erased by the second');
    dir.deleteSync(recursive: true);
  });
}
