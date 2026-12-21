import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'ui.dart';

class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}

class Todos {
  final items = <Todo>[].cell;
  void add(String t) => items.value = [...items.value, Todo(items.value.length, t, false)];
  void toggle(int id) => items.value = [for (final t in items.value) t.id == id ? t.toggled() : t];
}

void main() => runApp(Scope(
      create: [Counter.new, Todos.new],
      child: page(
        Watch((context) {
          final c = context.of<Counter>();
          return CounterView(c.count.value, c.increment);
        }),
        Watch((context) {
          final t = context.of<Todos>();
          return TodoView(todos: t.items.value, onAdd: t.add, onToggle: t.toggle);
        }),
      ),
    ));
