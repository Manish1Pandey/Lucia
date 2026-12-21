// Lucia picks a storage when Lucia.storage is not set: a fresh in-memory
// one per test, the app's FileStorage in a program
// (v11_default_storage_program_test.dart, VM only). A change not yet saved
// is seen by another instance of the same key. Mutation.error.
import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

class Settings extends Store<bool> with Persist<bool> {
  Settings() : super(false);
  void toggle() => set(!state);
  @override
  String get persistKey => 'settings.dark';
  @override
  Object? toJson(bool state) => state;
  @override
  bool fromJson(Object? json) => json! as bool;
}

void main() {
  group('in a test, with no Lucia.storage', () {
    setUp(() => Lucia.storage = null);

    test('a saved value is read back by a new instance at once', () {
      PersistedCell('n', 0).value = 2;
      expect(PersistedCell('n', 0).value, 2);
      Settings().toggle();
      expect(Settings().state, isTrue);
      expect(Lucia.storage, isNull);
    });

    test('each test starts with an empty storage', () {
      expect(PersistedCell('n', 0).value, 0);
      expect(Settings().state, isFalse);
    });

    test('saves made after an await still go to this test', () async {
      PersistedCell('n', 0).value = 3;
      await Future<void>.delayed(const Duration(milliseconds: 5));
      expect(PersistedCell('n', 0).value, 3);
    });

    test('Lucia.clearPersisted clears it', () async {
      PersistedCell('n', 0).value = 4;
      await Future<void>.delayed(Duration.zero);
      await Lucia.clearPersisted();
      expect(PersistedCell('n', 0).value, 0);
    });

    test('collection cells use it too', () {
      ListCell<int>.persisted('list').add(1);
      expect(ListCell<int>.persisted('list'), [1]);
    });
  });

  test('a storage that is set wins, and pending saves still reach it', () {
    final storage = MemoryStorage();
    Lucia.storage = storage;
    addTearDown(() => Lucia.storage = null);
    PersistedCell('k', 0).value = 5;
    expect(PersistedCell('k', 0).value, 5);
    expect(storage.read('k'), 5);
  });

  test('a pending save of a disposed instance is not lost', () async {
    Lucia.storage = null;
    final first = PersistedCell('d', 0)..value = 9;
    first.dispose();
    expect(PersistedCell('d', 0).value, 9);
  });

  group('Mutation.error', () {
    test(
      'null when idle, running or done; the error after a failure',
      () async {
        final m = Mutation<int>();
        expect(m.error, isNull);
        final failing = m.run(() async => throw StateError('offline'));
        expect(m.isRunning, isTrue);
        expect(m.error, isNull);
        await failing;
        expect(m.error, isA<StateError>());
        await m.run(() async => 1);
        expect(m.error, isNull);
        m.reset();
        expect(m.error, isNull);
      },
    );
  });
}
