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
      child: Builder(builder: (context) {
        final c = context.of<Counter>();
        final t = context.of<Todos>();
        return page(
          Watch((_) => CounterView(c.count.value, c.increment)),
          Watch((_) => TodoView(todos: t.items.value, onAdd: t.add, onToggle: t.toggle)),
        );
      }),
    ));
