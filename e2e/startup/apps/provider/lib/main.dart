import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'ui.dart';
import 'bench_hook.dart';

class CounterModel extends ChangeNotifier {
  int count = 0;
  void increment() {
    count++;
    notifyListeners();
  }
}

class TodoModel extends ChangeNotifier {
  List<Todo> items = [];
  void add(String t) {
    items = [...items, Todo(items.length, t, false)];
    notifyListeners();
  }

  void toggle(int id) {
    items = [for (final t in items) t.id == id ? t.toggled() : t];
    notifyListeners();
  }
}

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => CounterModel()),
        ChangeNotifierProvider(create: (_) => TodoModel()),
      ],
      child: page(
        Consumer<CounterModel>(builder: (_, c, _) => CounterView(c.count, c.increment)),
        Consumer<TodoModel>(builder: (_, t, _) => TodoView(todos: t.items, onAdd: t.add, onToggle: t.toggle)),
      ),
    ));
