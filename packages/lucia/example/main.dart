// A runnable tour of the Lucia core in pure Dart: `dart run example/main.dart`.
// ignore_for_file: avoid_print
import 'package:lucia/lucia.dart';

/// A store: plain state, plain methods. Every change is recorded with the
/// name of the method that made it.
class CounterStore extends Store<int> {
  CounterStore() : super(0);

  void increment() => set(state + 1);
}

/// Async data with built-in loading, data and error states.
class QuoteStore extends AsyncStore<String> {
  Future<void> refresh() => load(() async {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    return 'Make it work, then make it simple.';
  });
}

/// Prints every transition, e.g. `CounterStore.increment: 0 -> 1`.
class PrintObserver extends LuciaObserver {
  @override
  void onTransition(Transition<Object?> t) => print(t);
}

Future<void> main() async {
  Lucia.observer = PrintObserver();

  final counter = CounterStore();
  final doubled = Derived(() => counter.state * 2);
  doubled.addListener(() => print('doubled: ${doubled.state}'));
  counter.increment(); // doubled: 2

  // A single value anyone may change, without a store class.
  final darkMode = false.cell;
  darkMode.value = !darkMode.value;
  print('dark mode: $darkMode');

  final quote = QuoteStore();
  await quote.refresh();
  print(
    quote.state.when(
      loading: () => 'loading...',
      error: (e) => 'failed: $e',
      data: (text) => text,
    ),
  );

  counter.dispose();
  quote.dispose();
}
