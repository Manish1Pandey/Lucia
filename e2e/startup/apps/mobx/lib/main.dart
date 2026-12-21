import 'package:material_ui/material_ui.dart';
import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:mobx/mobx.dart';
import 'ui.dart';

part 'main.g.dart';

class CounterStore = _CounterStore with _$CounterStore;

abstract class _CounterStore with Store {
  @observable
  int count = 0;
  @action
  void increment() => count++;
}

class TodoStore = _TodoStore with _$TodoStore;

abstract class _TodoStore with Store {
  @observable
  List<Todo> items = [];
  @action
  void add(String t) => items = [...items, Todo(items.length, t, false)];
  @action
  void toggle(int id) => items = [for (final t in items) t.id == id ? t.toggled() : t];
}

void main() {
  final c = CounterStore();
  final t = TodoStore();
  runApp(page(
    Observer(builder: (_) => CounterView(c.count, c.increment)),
    Observer(builder: (_) => TodoView(todos: t.items, onAdd: t.add, onToggle: t.toggle)),
  ));
}
