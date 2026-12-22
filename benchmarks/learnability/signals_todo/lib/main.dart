import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:signals_flutter/signals_flutter.dart';

import 'todo.dart';

void main() {
  SignalsKeyValueStore.defaultStore = PrefsStore();
  runApp(TodoApp(store: TodoStore(syncer: fakeSync)));
}

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key, required this.store});

  final TodoStore store;

  @override
  Widget build(BuildContext context) =>
      MaterialApp(home: TodoPage(store: store));
}

class TodoPage extends StatefulWidget {
  const TodoPage({super.key, required this.store});

  final TodoStore store;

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
    widget.store.add(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final store = widget.store;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          SignalBuilder(
            builder: (_) => Padding(
              padding: const EdgeInsets.all(16),
              child: Badge(
                key: const Key('doneBadge'),
                label: Text('${store.doneCount.value}'),
                child: const Icon(Icons.check_circle),
              ),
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
          SignalBuilder(
            builder: (_) => SegmentedButton<Filter>(
              segments: [
                for (final f in Filter.values)
                  ButtonSegment(value: f, label: Text(f.name)),
              ],
              selected: {store.filter.value},
              onSelectionChanged: (s) => store.filter.value = s.first,
            ),
          ),
          SignalBuilder(
            builder: (_) => switch (store.synced.value) {
              AsyncData(:final value) => TextButton(
                key: const Key('sync'),
                onPressed: store.sync,
                child: Text(value ? 'Synced - sync again' : 'Sync'),
              ),
              AsyncLoading() => const CircularProgressIndicator(),
              AsyncError(:final error) => TextButton(
                key: const Key('retry'),
                onPressed: store.sync,
                child: Text('Failed: $error - Retry'),
              ),
            },
          ),
          Expanded(
            child: SignalBuilder(
              builder: (_) => ListView(
                children: [
                  for (final t in store.visible.value)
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
          ),
        ],
      ),
    );
  }
}
