import 'dart:math';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import 'todo.dart';

void main() => runApp(const TodoApp());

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
  Widget build(BuildContext context) => MaterialApp(
        home: Scope.watch(() => TodoStore(syncer), (todos) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          Watch((context) => Padding(
                padding: const EdgeInsets.all(16),
                child: Badge(
                  key: const Key('doneBadge'),
                  label: Text('${todos.doneCount.value}'),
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
              controller: todos.input.controller,
              onSubmitted: (_) => todos.submit(),
            ),
          ),
          IconButton(key: const Key('add'), icon: const Icon(Icons.add), onPressed: todos.submit),
        ]),
        Watch((context) => SegmentedButton<Filter>(
              segments: [
                for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
              ],
              selected: {todos.filter.value},
              onSelectionChanged: (s) => todos.filter.value = s.first,
            )),
        Watch((context) => todos.sync.isRunning
            ? const CircularProgressIndicator()
            : TextButton(
                key: Key(todos.sync.error == null ? 'sync' : 'retry'),
                onPressed: todos.runSync,
                child: Text(todos.sync.error != null
                    ? 'Failed: ${todos.sync.error} - Retry'
                    : todos.sync.isIdle
                        ? 'Sync'
                        : 'Synced - sync again'),
              )),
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
  }),
      );
}
