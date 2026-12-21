import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'ui.dart';
import 'bench_hook.dart';

// The README / doc/start.md shape: top-level cells read by Watch, no Scope.
final count = LeanIntCell(0);
final todos = ItemsCell<Todo>();

void add(String t) => todos.add(Todo(todos.length, t, false));
void toggle(int id) => todos.set([for (final t in todos.state) t.id == id ? t.toggled() : t]);

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(page(
      Watch((_) => CounterView(count.value, () => count.value++)),
      Watch((_) => TodoView(todos: todos.state, onAdd: add, onToggle: toggle)),
    ));
