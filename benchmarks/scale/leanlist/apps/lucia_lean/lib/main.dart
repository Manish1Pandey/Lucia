import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
import 'ui.dart';
import 'bench_hook.dart';

class Counter {
  final count = LeanIntCell(0);
  void increment() => count.value++;
}

class Todos {
  final items = ItemsCell<Todo>();
  void add(String t) => items.add(Todo(items.length, t, false));
  void toggle(int id) => items.set([for (final t in items.state) t.id == id ? t.toggled() : t]);
}

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(Scope(
      create: [Counter.new, Todos.new],
      child: Builder(builder: (context) {
        final c = context.of<Counter>();
        final t = context.of<Todos>();
        return page(
          Watch((_) => CounterView(c.count.value, c.increment)),
          Watch((_) => TodoView(todos: t.items.state, onAdd: t.add, onToggle: t.toggle)),
        );
      }),
    ));
