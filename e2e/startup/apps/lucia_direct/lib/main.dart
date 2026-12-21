import 'package:flutter/widgets.dart';
// Diagnostic only: imports just the libraries this app uses instead of the flutter_lucia barrel,
// to measure how much of the iOS debug first frame is the size of the kernel the barrel pulls in.
import 'package:flutter_lucia/src/scope.dart';
import 'package:flutter_lucia/src/watch.dart';
import 'package:lucia/src/core.dart';
import 'ui.dart';
import 'bench_hook.dart';

class Counter {
  final count = 0.cell;
  void increment() => count.value++;
}

class Todos {
  final items = ListCell<Todo>();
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
