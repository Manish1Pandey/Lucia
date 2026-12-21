import 'package:material_ui/material_ui.dart';
import 'ui.dart';
import 'bench_hook.dart';

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(const App());

class App extends StatefulWidget {
  const App({super.key});
  @override
  State<App> createState() => _AppState();
}

class _AppState extends State<App> {
  int count = 0;
  List<Todo> todos = [];
  @override
  Widget build(BuildContext context) => page(
        CounterView(count, () => setState(() => count++)),
        TodoView(
          todos: todos,
          onAdd: (t) => setState(() => todos = [...todos, Todo(todos.length, t, false)]),
          onToggle: (id) => setState(() => todos = [for (final t in todos) t.id == id ? t.toggled() : t]),
        ),
      );
}
