// FileStorage objects on one file share their data: none erases the keys
// another one wrote (FRESH_REVIEW A2). dart:io, so VM only.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('lucia_shared'));
  tearDown(() => dir.deleteSync(recursive: true));

  Map<String, Object?> onDisk([String name = 'lucia_state.json']) =>
      jsonDecode(File('${dir.path}/$name').readAsStringSync())
          as Map<String, Object?>;

  test('openSync and open on one folder keep each other\'s keys', () async {
    final a = FileStorage.openSync(dir); // what the default storage opens
    final b = await FileStorage.open(dir); // what openStorage() opens
    await a.write('settings', {'dark': true});
    await b.write('lucia.syncQueue', ['job']);
    expect(a.read('lucia.syncQueue'), ['job']);
    expect(b.read('settings'), {'dark': true});
    expect(onDisk(), {
      'settings': {'dark': true},
      'lucia.syncQueue': ['job'],
    });
    final reopened = await FileStorage.open(dir);
    expect(reopened.read('settings'), {'dark': true});
    expect(reopened.read('lucia.syncQueue'), ['job']);
  });

  test('openStorage(directory:) shares the file too, also through a link '
      'or another spelling of the path', () async {
    final a = FileStorage.openSync(dir);
    final link = Link('${Directory.systemTemp.path}/lucia_link_${dir.hashCode}')
      ..createSync(dir.path);
    addTearDown(link.deleteSync);
    final b = await openStorage(directory: link.path);
    final c = FileStorage.openSync(Directory('${dir.path}/./sub/..'));
    await Future.wait([a.write('x', 1), b.write('y', 2), c.write('z', 3)]);
    expect(onDisk(), {'x': 1, 'y': 2, 'z': 3});
    await b.delete('x');
    expect(a.read('x'), isNull);
    expect(onDisk(), {'y': 2, 'z': 3});
  });

  test('other file names stay apart', () async {
    final a = FileStorage.openSync(dir);
    final b = FileStorage.openSync(dir, fileName: 'other.json');
    await a.write('k', 'a');
    await b.write('k', 'b');
    expect(a.read('k'), 'a');
    expect(onDisk('other.json'), {'k': 'b'});
  });

  test('a file changed by something else is read again at open', () async {
    final a = FileStorage.openSync(dir);
    await a.write('k', 1);
    File('${dir.path}/lucia_state.json').writeAsStringSync('{"k": 22}');
    expect(FileStorage.openSync(dir).read('k'), 22);
    expect(a.read('k'), 22, reason: 'one shared copy');
    File('${dir.path}/lucia_state.json').writeAsStringSync('{broken');
    final c = await FileStorage.open(dir);
    expect(c.read('k'), isNull);
    expect(File('${dir.path}/lucia_state.json.corrupt').existsSync(), isTrue);
  });

  test('an open during a write keeps the change not yet on disk', () async {
    final a = FileStorage.openSync(dir);
    final writing = a.write('k', 'new');
    final b = FileStorage.openSync(dir);
    expect(b.read('k'), 'new');
    await writing;
    expect(onDisk(), {'k': 'new'});
  });
}
