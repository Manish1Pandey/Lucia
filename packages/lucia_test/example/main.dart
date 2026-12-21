// Tests for a Lucia store. Run with: `flutter test example/main.dart`.
import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';

/// The store under test.
class Counter extends Store<int> {
  Counter() : super(0);

  void increment() => set(state + 1);
}

void main() {
  // Starts at 0 and expects the states after each change.
  storeTest<Counter>(
    'increment emits the next value',
    build: Counter.new,
    act: (s) => s.increment(),
    expect: [1],
  );

  // Starts from a seeded value, then changes twice.
  storeTest<Counter>(
    'increments from a seed',
    build: Counter.new,
    seed: () => 1,
    act: (s) => s
      ..increment()
      ..increment(),
    expect: [2, 3],
  );
}
