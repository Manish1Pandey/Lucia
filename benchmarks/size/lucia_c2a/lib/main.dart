import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'ui.dart';

final count = 0.cell;
final todos = <Todo>[].cell;

void add(String t) => todos.value = [...todos.value, Todo(todos.value.length, t, false)];
void toggle(int id) => todos.value = [for (final t in todos.value) t.id == id ? t.toggled() : t];

void main() => runApp(page(
      Watch((_) => CounterView(count.value, () => count.value++)),
      Watch((_) => TodoView(todos: todos.value, onAdd: add, onToggle: toggle)),
    ));
