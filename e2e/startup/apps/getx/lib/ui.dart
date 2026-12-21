import 'package:material_ui/material_ui.dart';
import 'bench_hook.dart';

class Todo {
  const Todo(this.id, this.title, this.done);
  final int id;
  final String title;
  final bool done;
  Todo toggled() => Todo(id, title, !done);
}

class CounterView extends StatelessWidget {
  const CounterView(this.count, this.onInc, {super.key});
  final int count;
  final VoidCallback onInc;
  @override
  Widget build(BuildContext context) {
    Bench.inc = onInc;
    return ListTile(
        title: Text('Count: $count'),
        trailing: IconButton(icon: const Icon(Icons.add), onPressed: onInc),
    );
  }
}

class TodoView extends StatefulWidget {
  const TodoView({super.key, required this.todos, required this.onAdd, required this.onToggle});
  final List<Todo> todos;
  final void Function(String) onAdd;
  final void Function(int) onToggle;
  @override
  State<TodoView> createState() => _TodoViewState();
}

class _TodoViewState extends State<TodoView> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Bench.add = widget.onAdd;
    Bench.toggle = widget.onToggle;
    return Column(children: [
        Row(children: [
          Expanded(child: TextField(controller: _c)),
          IconButton(
              icon: const Icon(Icons.send),
              onPressed: () {
                widget.onAdd(_c.text);
                _c.clear();
              }),
        ]),
        for (final t in widget.todos)
          CheckboxListTile(value: t.done, title: Text(t.title), onChanged: (_) => widget.onToggle(t.id)),
      ]);
  }
}

Widget page(Widget counter, Widget todos) {
  Bench.start();
  return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('Size')),
        body: ListView(children: [counter, todos]),
      ),
    );
}
