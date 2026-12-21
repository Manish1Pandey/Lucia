// FR-26 persistence through FileStorage (dart:io, so VM only). Moved out of
// v02_core_test.dart so the rest of that file also runs in the browser.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class Settings extends Store<int> with Persist<int> {
  Settings() : super(1);
  @override
  String get persistKey => 'settings';
  @override
  Object? toJson(int state) => {'v': state};
  @override
  int fromJson(Object? json) => (json! as Map<String, Object?>)['v']! as int;
  void change(int v) => set(v);
}

void main() {
  setUp(() => Lucia.observer = RecordingObserver());
  tearDown(() {
    Lucia.observer = null;
    Lucia.storage = null;
    Lucia.captureMethodNames = true;
  });

  group('FR-26 persist', () {
    group('FileStorage', () {
      late Directory dir;
      setUp(() async => dir = await Directory.systemTemp.createTemp('lucia'));
      tearDown(() => dir.delete(recursive: true));

      test('round trip through the file, with coalesced writes', () async {
        final storage = await FileStorage.open(dir);
        Lucia.storage = storage;
        final settings = Settings()..change(5);
        await flush();
        await Future.wait([storage.write('a', 1), storage.write('b', 2)]);
        await storage.delete('a');
        final reopened = await FileStorage.open(dir);
        expect(reopened.read('settings'), {'v': 5});
        expect(reopened.read('a'), isNull);
        expect(reopened.read('b'), 2);
        expect(settings.state, 5);
        expect(File('${dir.path}/lucia_state.json.tmp').existsSync(), isFalse);
      });

      test('a corrupt file is kept aside and storage starts empty', () async {
        File('${dir.path}/lucia_state.json').writeAsStringSync('{broken');
        final storage = await FileStorage.open(dir);
        expect(storage.read('settings'), isNull);
        expect(
          File('${dir.path}/lucia_state.json.corrupt').existsSync(),
          isTrue,
        );

        File('${dir.path}/other.json').writeAsStringSync(jsonEncode([1, 2]));
        final notObject = await FileStorage.open(dir, fileName: 'other.json');
        expect(notObject.read('x'), isNull);
      });
    });
  });
}
