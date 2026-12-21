// WebStorage and openStorage in a real browser:
//   flutter test --platform chrome test/web_storage_test.dart
@TestOn('browser')
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';

import 'support.dart';

class Settings extends Store<bool> with Persist<bool> {
  Settings() : super(false);
  @override
  String get persistKey => 'settings.dark';
  @override
  Object? toJson(bool s) => s;
  @override
  bool fromJson(Object? json) => json! as bool;
  void turnOn() => set(true);
}

void main() {
  tearDown(() => Lucia.storage = null);

  test('read, write, delete; survives a new WebStorage', () async {
    final a = WebStorage(prefix: 't1:');
    expect(a.read('x'), isNull);
    await a.write('x', {
      'n': [1, 2.5, 'three', null, true],
    });
    final b = WebStorage(prefix: 't1:');
    expect(b.read('x'), {
      'n': [1, 2.5, 'three', null, true],
    });
    await b.delete('x');
    expect(a.read('x'), isNull);
  });

  test('prefixes keep apart', () async {
    final a = WebStorage(prefix: 'pa:');
    final b = WebStorage(prefix: 'pb:');
    await a.write('k', 1);
    expect(b.read('k'), isNull);
    await a.delete('k');
  });

  test('non-JSON values fail the write', () async {
    await expectLater(
      WebStorage(prefix: 't2:').write('k', Object()),
      throwsA(anything),
    );
  });

  test('clear removes only this prefix', () async {
    final a = WebStorage(prefix: 'ca:');
    final b = WebStorage(prefix: 'cb:');
    await a.write('x', 1);
    await b.write('x', 2);
    await a.clear();
    expect(a.read('x'), isNull);
    expect(b.read('x'), 2);
    await b.clear();
  });

  test('IndexedDbStorage: round trip, reopen, delete, clear', () async {
    final a = await IndexedDbStorage.open(name: 'lucia_test_1');
    expect(a.read('x'), isNull);
    await a.write('x', {
      'n': [1, 'two', null],
    });
    await a.write('y', 'big' * 100000); // 300 KB text
    final b = await IndexedDbStorage.open(name: 'lucia_test_1');
    expect(b.read('x'), {
      'n': [1, 'two', null],
    });
    expect((b.read('y')! as String).length, 300000);
    await b.delete('x');
    expect(
      (await IndexedDbStorage.open(name: 'lucia_test_1')).read('x'),
      isNull,
    );
    await b.clear();
    final c = await IndexedDbStorage.open(name: 'lucia_test_1');
    expect(c.read('y'), isNull);
  });

  test('IndexedDbStorage holds more than localStorage can', () async {
    final s = await IndexedDbStorage.open(name: 'lucia_test_2');
    final text = 'x' * (3 * 1024 * 1024); // 6 MB as UTF-16 in localStorage
    await s.write('a', text);
    await s.write('b', text);
    expect((await IndexedDbStorage.open(name: 'lucia_test_2')).read('b'), text);
    await s.clear();
  });

  test('Persist and Lucia.clearPersisted over IndexedDbStorage', () async {
    final s = await IndexedDbStorage.open(name: 'lucia_test_3');
    Lucia.storage = s;
    Settings().turnOn();
    await flush();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(
      (await IndexedDbStorage.open(name: 'lucia_test_3')).read('settings.dark'),
      isTrue,
    );
    await Lucia.clearPersisted();
    expect(
      (await IndexedDbStorage.open(name: 'lucia_test_3')).read('settings.dark'),
      isNull,
    );
  });

  test('IndexedDbStorage: a new store name in an existing database', () async {
    // Run id: the database outlives the test run.
    final name = 'lucia_test_4_${DateTime.now().microsecondsSinceEpoch}';
    final a = await IndexedDbStorage.open(name: name, store: 'one');
    await a.write('k', 'a');
    final b = await IndexedDbStorage.open(name: name, store: 'two');
    await b.write('k', 'b');
    // The first connection was reopened for the upgrade and still works.
    await a.write('k2', 'a2');
    final again = await IndexedDbStorage.open(name: name, store: 'one');
    expect(again.read('k'), 'a');
    expect(again.read('k2'), 'a2');
    expect(
      (await IndexedDbStorage.open(name: name, store: 'two')).read('k'),
      'b',
    );
    // Two new stores at once.
    final both = await Future.wait([
      IndexedDbStorage.open(name: name, store: 'three'),
      IndexedDbStorage.open(name: name, store: 'four'),
    ]);
    await both[0].write('k', 3);
    await both[1].write('k', 4);
    expect(
      (await IndexedDbStorage.open(name: name, store: 'four')).read('k'),
      4,
    );
  });

  test('openStorage can pick IndexedDB', () async {
    final s = await openStorage(web: WebBackend.indexedDb, webPrefix: 't9');
    expect(s, isA<IndexedDbStorage>());
    await s.clear();
  });

  test('openStorage gives WebStorage in the browser', () async {
    final s = await openStorage(webPrefix: 't3:');
    expect(s, isA<WebStorage>());
  });

  test('Persist works over WebStorage', () async {
    final storage = await WebStorage.open(prefix: 't4:');
    Lucia.storage = storage;
    Settings().turnOn();
    await flush();
    expect(storage.read('settings.dark'), isTrue);
    expect(Settings().state, isTrue);
    await storage.delete('settings.dark');
  });

  test('CipherStorage over WebStorage', () async {
    final inner = WebStorage(prefix: 't5:');
    final s = CipherStorage(inner: inner, cipher: _Flip());
    await s.write('a', 'v');
    expect(inner.read('a'), isA<String>());
    expect(s.read('a'), 'v');
    await s.delete('a');
  });
}

final class _Flip implements StorageCipher {
  @override
  String encrypt(String plain) => plain.split('').reversed.join();
  @override
  String decrypt(String sealed) => sealed.split('').reversed.join();
}
