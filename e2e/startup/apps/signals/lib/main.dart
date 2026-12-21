import 'package:material_ui/material_ui.dart';
import 'package:signals_flutter/signals_flutter.dart';
import 'ui.dart';
import 'bench_hook.dart';

final count = signal(0);
final todos = signal<List<Todo>>([]);

void add(String t) => todos.value = [...todos.value, Todo(todos.value.length, t, false)];
void toggle(int id) => todos.value = [for (final t in todos.value) t.id == id ? t.toggled() : t];

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(page(
      SignalBuilder(builder: (_) => CounterView(count.value, () => count.value++)),
      SignalBuilder(builder: (_) => TodoView(todos: todos.value, onAdd: add, onToggle: toggle)),
    ));
