import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

import 'support.dart';

/// FR-15: these run under `flutter test` with no WidgetTester.
void main() {
  late CounterStore built;

  storeTest<CounterStore>(
    'FR-15 counter emits each new state',
    build: () => built = CounterStore(),
    act: (s) => s
      ..increment()
      ..increment()
      ..reset(),
    expect: [1, 2, 0],
  );

  test('FR-15 storeTest disposed the store afterwards', () {
    expect(built.isDisposed, isTrue);
  });

  storeTest<CounterStore>(
    'FR-15 equal states are not emitted',
    build: CounterStore.new,
    act: (s) => s.reset(),
    expect: [],
  );

  storeTest<UserStore>(
    'FR-15 async store with matchers',
    build: () => UserStore.seeded('ana'),
    act: (s) async {
      final done = s.refresh();
      s.next!.complete('bo');
      await done;
    },
    expect: [
      isA<AsyncLoading<String>>().having(
        (l) => l.previousData,
        'previousData',
        'ana',
      ),
      const AsyncData('bo'),
    ],
  );

  storeTest<SearchStore>(
    'FR-15 restartable keeps only the last result',
    build: SearchStore.new,
    act: (s) async {
      final calls = [s.latestSearch(), s.latestSearch()];
      s.pending[1].complete('new');
      s.pending[0].complete('old');
      await Future.wait(calls);
    },
    expect: [
      ['new'],
    ],
  );

  storeTest<Cell<int>>(
    'FR-16 cells work with storeTest',
    build: () => Cell(0),
    act: (c) => c.set(5),
    expect: [5],
  );

  storeTest<UserStore>(
    'FR-28 errors and verify',
    build: UserStore.new,
    act: (s) async {
      final done = s.refresh();
      s.next!.completeError(StateError('offline'));
      await done;
    },
    expect: [isA<AsyncError<String>>()],
    errors: [isStateError],
    verify: (s) => expect(s.state.hasError, isTrue),
  );

  test('FR-28 wrong errors or states fail the check', () async {
    await expectLater(
      runStoreTest<UserStore>(
        build: UserStore.new,
        act: (s) async {
          final done = s.refresh();
          s.next!.completeError(StateError('offline'));
          await done;
        },
        expect: [isA<AsyncError<String>>()],
        errors: [],
      ),
      throwsA(isA<TestFailure>()),
    );
    await expectLater(
      runStoreTest<CounterStore>(
        build: CounterStore.new,
        act: (s) => s.increment(),
        expect: [2],
      ),
      throwsA(isA<TestFailure>()),
    );
  });
}
