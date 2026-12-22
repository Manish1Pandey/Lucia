import 'dart:math';

import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:material_ui/material_ui.dart';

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
  Widget build(BuildContext context) =>
      MaterialApp(home: TodoPage(syncer: syncer));
}

/// The store lives in the page's State, as the MobX "Organizing Stores"
/// guide shows.
class TodoPage extends StatefulWidget {
  const TodoPage({super.key, required this.syncer});

  final Future<void> Function() syncer;

  @override
  State<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends State<TodoPage> {
  late final store = TodoStore(syncer: widget.syncer);
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    store.add(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) => Observer(
    builder: (_) => Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Badge(
              key: const Key('doneBadge'),
              label: Text('${store.doneCount}'),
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
            selected: {store.filter},
            onSelectionChanged: (s) => store.setFilter(s.first),
          ),
          switch (store.syncStatus) {
            SyncStatus.idle || SyncStatus.done => TextButton(
              key: const Key('sync'),
              onPressed: store.sync,
              child: Text(
                store.syncStatus == SyncStatus.idle
                    ? 'Sync'
                    : 'Synced - sync again',
              ),
            ),
            SyncStatus.running => const CircularProgressIndicator(),
            SyncStatus.failed => TextButton(
              key: const Key('retry'),
              onPressed: store.sync,
              child: Text('Failed: ${store.syncError} - Retry'),
            ),
          },
          Expanded(
            child: ListView(
              children: [
                for (final t in store.visible)
                  ListTile(
                    key: Key('todo-${t.id}'),
                    leading: Checkbox(
                      value: t.done,
                      onChanged: (_) => store.toggle(t.id),
                    ),
                    title: Text(t.title),
                    trailing: IconButton(
                      icon: const Icon(Icons.delete),
                      onPressed: () => store.delete(t.id),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
