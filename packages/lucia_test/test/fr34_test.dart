import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

import 'support.dart';

class HistoryCounter extends Store<int> with Undo<int> {
  HistoryCounter() : super(0);
  void increment() => set(state + 1);
}

class Search extends Store<String> {
  Search() : super('');
  Future<void> type(String query) =>
      debounced(type, const Duration(milliseconds: 50), () => set(query));
}

void main() {
  storeTest<CounterStore>(
    'FR-34 seed sets the start state; it is not emitted',
    build: CounterStore.new,
    seed: () => 10,
    act: (s) => s.increment(),
    expect: [11],
  );

  storeTest<HistoryCounter>(
    'FR-34 seed leaves no undo history',
    build: HistoryCounter.new,
    seed: () => 5,
    act: (s) => s.increment(),
    expect: [6],
    verify: (s) {
      s.undo();
      expect(s.state, 5);
      expect(s.canUndo, isFalse);
    },
  );

  storeTest<CounterStore>(
    'FR-34 skip leaves out the first states',
    build: CounterStore.new,
    act: (s) => s
      ..increment()
      ..increment()
      ..increment(),
    skip: 2,
    expect: [3],
  );

  storeTest<Search>(
    'FR-34 wait lets debounced work finish',
    build: Search.new,
    act: (s) => unawaited(s.type('lucia')),
    wait: const Duration(milliseconds: 80),
    expect: ['lucia'],
  );

  test('FR-34 without wait the debounced state is not there yet', () async {
    await expectLater(
      runStoreTest<Search>(
        build: Search.new,
        act: (s) => unawaited(s.type('lucia')),
        expect: ['lucia'],
      ),
      throwsA(isA<TestFailure>()),
    );
  });

  test(
    'FR-34 seed on a Derived is refused; negative skip is refused',
    () async {
      final cell = Cell(1);
      await expectLater(
        runStoreTest<Derived<int>>(
          build: () => Derived(() => cell.state),
          seed: () => 2,
          expect: [],
        ),
        throwsArgumentError,
      );
      await expectLater(
        runStoreTest<CounterStore>(
          build: CounterStore.new,
          skip: -1,
          expect: [],
        ),
        throwsArgumentError,
      );
    },
  );

  test('FR-34 whenStates shows each state, spaced by interval', () async {
    final store = CounterStore();
    final seen = <int>[];
    store.addListener(() => seen.add(store.state));
    final done = whenStates(store, [
      1,
      2,
      3,
    ], interval: const Duration(milliseconds: 20));
    expect(seen, [1]); // first at once
    await done;
    expect(seen, [1, 2, 3]);
  });

  test('FR-34 whenStates bypasses history and the log', () async {
    Lucia.log = TransitionLog();
    addTearDown(() => Lucia.log = null);
    final store = HistoryCounter();
    await whenStates(store, [4, 7]);
    expect(store.state, 7);
    expect(store.canUndo, isFalse);
    expect(Lucia.log!.length, 0);
  });
}
