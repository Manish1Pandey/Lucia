import 'dart:math';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia/file_storage.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'todo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  Lucia.storage = await FileStorage.open(await getApplicationDocumentsDirectory());
  runApp(const TodoApp());
}

final _random = Random();

/// Fake network call: waits, then fails about half the time.
Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key, this.syncer = fakeSync});

  final Future<void> Function() syncer;

  @override
  Widget build(BuildContext context) => Scope(
        create: [
          DoneCounterStore.new,
          () => TodoStore(Scope.read(), syncer),
        ],
        child: const MaterialApp(home: TodoPage()),
      );
}

class TodoPage extends StatefulWidget {
  const TodoPage({super.key});

  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    context.of<TodoStore>().add(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final todos = context.of<TodoStore>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          Watch((context) => Padding(
                padding: const EdgeInsets.all(16),
                child: Badge(
                  key: const Key('doneBadge'),
                  label: Text('${context.of<DoneCounterStore>().state}'),
                  child: const Icon(Icons.check_circle),
                ),
              )),
        ],
      ),
      body: Column(children: [
        Row(children: [
          Expanded(
            child: TextField(
              key: const Key('input'),
              controller: _input,
              onSubmitted: (_) => _submit(),
            ),
          ),
          IconButton(key: const Key('add'), icon: const Icon(Icons.add), onPressed: _submit),
        ]),
        Watch((context) => SegmentedButton<Filter>(
              segments: [
                for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
              ],
              selected: {todos.filter.value},
              onSelectionChanged: (s) => todos.filter.value = s.first,
            )),
        Watch((context) => switch (todos.sync.state) {
              null || AsyncData() => TextButton(
                  key: const Key('sync'),
                  onPressed: todos.runSync,
                  child: Text(todos.sync.state == null ? 'Sync' : 'Synced - sync again'),
                ),
              AsyncLoading() => const CircularProgressIndicator(),
              AsyncError(:final error) => TextButton(
                  key: const Key('retry'),
                  onPressed: todos.runSync,
                  child: Text('Failed: $error - Retry'),
                ),
            }),
        Expanded(
          child: Watch((context) => ListView(children: [
                for (final t in todos.visible)
                  ListTile(
                    key: Key('todo-${t.id}'),
                    leading: Checkbox(value: t.done, onChanged: (_) => todos.toggle(t.id)),
                    title: Text(t.title),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => todos.delete(t.id),
                    ),
                  ),
              ])),
        ),
      ]),
    );
  }
}
