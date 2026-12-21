import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';

class CounterStore extends Store<int> {
  CounterStore() : super(0);
  void increment() => set(state + 1);
}

class QuoteStore extends AsyncStore<String> {
  QuoteStore() {
    refresh();
  }

  Future<void> refresh() => load(() async {
    await Future<void>.delayed(const Duration(milliseconds: 300));
    return 'Make it work, then make it simple.';
  });
}

class PrintObserver extends LuciaObserver {
  @override
  void onTransition(Transition<Object?> t) => debugPrint('$t');
}

void main() {
  Lucia.observer =
      PrintObserver(); // logs e.g. "CounterStore.increment: 0 -> 1"
  runApp(
    const Scope(
      create: [CounterStore.new, QuoteStore.new],
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Center(child: Home()),
      ),
    ),
  );
}

class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Watch(
          (c) => GestureDetector(
            onTap: c.of<CounterStore>().increment,
            child: Text('Tapped ${c.of<CounterStore>().state} times'),
          ),
        ),
        Watch(
          (c) => switch (c.of<QuoteStore>().state) {
            AsyncLoading() => const Text('Loading…'),
            AsyncData(:final value) => Text(value),
            AsyncError(:final error) => Text('Failed: $error'),
          },
        ),
      ],
    );
  }
}
