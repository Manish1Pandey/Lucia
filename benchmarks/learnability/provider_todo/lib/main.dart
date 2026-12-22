import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'todo.dart';

void main() => runApp(const TodoApp());

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key, this.syncer = fakeSync});

  final Future<void> Function() syncer;

  @override
  Widget build(BuildContext context) {
    return ChangeNotifierProvider(
      create: (_) => TodoModel(syncer: syncer),
      child: const MaterialApp(home: TodoPage()),
    );
  }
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
    context.read<TodoModel>().add(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<TodoModel>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Badge(
              key: const Key('doneBadge'),
              label: Text('${model.doneCount}'),
              child: const Icon(Icons.check_circle),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const Key('input'),
                  controller: _input,
                  onSubmitted: (_) => _submit(),
                ),
              ),
              IconButton(
                key: const Key('add'),
                icon: const Icon(Icons.add),
                onPressed: _submit,
              ),
            ],
          ),
          SegmentedButton<Filter>(
            segments: [
              for (final f in Filter.values)
                ButtonSegment(value: f, label: Text(f.name)),
            ],
            selected: {model.filter},
            onSelectionChanged: (s) => model.setFilter(s.first),
          ),
          switch (model.syncStatus) {
            SyncStatus.idle || SyncStatus.done => TextButton(
              key: const Key('sync'),
              onPressed: model.sync,
              child: Text(
                model.syncStatus == SyncStatus.idle
                    ? 'Sync'
                    : 'Synced - sync again',
              ),
            ),
            SyncStatus.running => const CircularProgressIndicator(),
            SyncStatus.failed => TextButton(
              key: const Key('retry'),
              onPressed: model.sync,
              child: Text('Failed: ${model.syncError} - Retry'),
            ),
          },
          Expanded(
            child: ListView(
              children: [
                for (final t in model.visible)
                  ListTile(
                    key: Key('todo-${t.id}'),
                    leading: Checkbox(
                      value: t.done,
                      onChanged: (_) => model.toggle(t.id),
                    ),
                    title: Text(t.title),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => model.delete(t.id),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
