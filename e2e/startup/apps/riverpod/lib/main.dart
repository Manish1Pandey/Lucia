import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'ui.dart';
import 'bench_hook.dart';

class CounterNotifier extends Notifier<int> {
  @override
  int build() => 0;
  void increment() => state++;
}

class TodoNotifier extends Notifier<List<Todo>> {
  @override
  List<Todo> build() => [];
  void add(String t) => state = [...state, Todo(state.length, t, false)];
  void toggle(int id) => state = [for (final t in state) t.id == id ? t.toggled() : t];
}

final counterProvider = NotifierProvider<CounterNotifier, int>(CounterNotifier.new);
final todoProvider = NotifierProvider<TodoNotifier, List<Todo>>(TodoNotifier.new);

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(ProviderScope(
      child: page(
        Consumer(builder: (_, ref, _) => CounterView(ref.watch(counterProvider), ref.read(counterProvider.notifier).increment)),
        Consumer(builder: (_, ref, _) {
          final n = ref.read(todoProvider.notifier);
          return TodoView(todos: ref.watch(todoProvider), onAdd: n.add, onToggle: n.toggle);
        }),
      ),
    ));
