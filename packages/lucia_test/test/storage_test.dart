import 'dart:convert';

import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

class ThemeStore extends Store<bool> with Persist<bool> {
  ThemeStore() : super(false);

  void setDark(bool dark) => set(dark);

  @override
  String get persistKey => 'theme.dark';

  @override
  Object? toJson(bool state) => state;

  @override
  bool fromJson(Object? json) => json! as bool;
}

/// Lets scheduled saves (microtasks) run.
Future<void> flush() => Future<void>.delayed(Duration.zero);

void main() {
  group('MemoryStorage', () {
    test('reads what was written, after a JSON round trip', () async {
      final storage = MemoryStorage();
      expect(storage.read('k'), isNull);
      final list = [1, 2];
      await storage.write('k', {'a': list});
      list.add(3); // the stored copy must not change
      expect(storage.read('k'), {
        'a': [1, 2],
      });
      await storage.delete('k');
      expect(storage.read('k'), isNull);
    });

    test('rejects values JSON cannot hold, as a file would', () {
      expect(
        () => MemoryStorage().write('k', DateTime(2026)),
        throwsA(isA<JsonUnsupportedObjectError>()),
      );
    });
  });

  group('useMemoryStorage', () {
    useMemoryStorage();

    test('a second store restores what the first saved', () async {
      ThemeStore().setDark(true);
      await flush();
      expect(Lucia.storage!.read('theme.dark'), isTrue);
      expect(ThemeStore().state, isTrue);
    });

    test('each test starts with empty storage', () {
      expect(Lucia.storage, isA<MemoryStorage>());
      expect(Lucia.storage!.read('theme.dark'), isNull);
      expect(ThemeStore().state, isFalse);
    });

    test('clearPersisted removes the saved state', () async {
      final store = ThemeStore()..setDark(true);
      await flush();
      await store.clearPersisted();
      expect(ThemeStore().state, isFalse);
    });
  });

  group('without storage', () {
    test('Lucia.storage is put back after useMemoryStorage tests', () {
      expect(Lucia.storage, isNull);
    });

    storeTest<ThemeStore>(
      'storeTest supplies a fresh MemoryStorage',
      build: ThemeStore.new,
      act: (s) => s.setDark(true),
      expect: [true],
      verify: (s) async {
        expect(Lucia.storage, isA<MemoryStorage>());
        expect(Lucia.storage!.read('theme.dark'), isTrue);
        expect(ThemeStore().state, isTrue);
      },
    );

    test('storeTest removed its storage afterwards', () {
      expect(Lucia.storage, isNull);
    });

    storeTest<ThemeStore>(
      'the next storeTest does not see earlier saves',
      build: ThemeStore.new,
      act: (s) => s.setDark(false),
      expect: [],
      verify: (s) => expect(s.state, isFalse),
    );

    test('whenStates works on a persisted store without storage', () async {
      final store = ThemeStore();
      await whenStates(store, [true]);
      expect(store.state, isTrue);
      expect(Lucia.storage, isNull);
    });
  });

  group('existing storage', () {
    final mine = MemoryStorage();
    setUp(() => Lucia.storage = mine);
    tearDown(() => Lucia.storage = null);

    storeTest<ThemeStore>(
      'storeTest keeps a storage the test set',
      build: ThemeStore.new,
      act: (s) => s.setDark(true),
      expect: [true],
      verify: (_) => expect(Lucia.storage, same(mine)),
    );

    test('its saves stayed in that storage', () {
      expect(mine.read('theme.dark'), isTrue);
    });

    test('whenStates states are not overwritten by saved data', () async {
      final store = ThemeStore();
      await whenStates(store, [false]);
      expect(store.state, isFalse);
    });
  });
}
