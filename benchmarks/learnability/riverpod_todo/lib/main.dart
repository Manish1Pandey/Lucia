import 'dart:math';

import 'package:flutter_riverpod/experimental/mutation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'todo.dart';

void main() {
  runApp(ProviderScope(
    overrides: [syncerProvider.overrideWithValue(fakeSync)],
    child: const TodoApp(),
  ));
}

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(home: TodoPage());
}

class TodoPage extends ConsumerStatefulWidget {
  const TodoPage({super.key});

  @override
  ConsumerState<TodoPage> createState() => _TodoPageState();
}

class _TodoPageState extends ConsumerState<TodoPage> {
  final _input = TextEditingController();

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _submit() {
    ref.read(todosProvider.notifier).add(_input.text);
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    final todos = ref.watch(visibleTodosProvider);
    final filter = ref.watch(filterProvider);
    final sync = ref.watch(syncMutation);
    final doneCount = ref.watch(doneCounterProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Badge(
              key: const Key('doneBadge'),
              label: Text('$doneCount'),
              child: const Icon(Icons.check_circle),
            ),
          ),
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
        SegmentedButton<Filter>(
          segments: [
            for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
          ],
          selected: {filter},
          onSelectionChanged: (s) => ref.read(filterProvider.notifier).select(s.first),
        ),
        switch (sync) {
          MutationIdle() || MutationSuccess() => TextButton(
              key: const Key('sync'),
              // run() rethrows a failure; the UI shows it from MutationError instead.
              onPressed: () => runSync(ref.container).ignore(),
              child: Text(sync is MutationIdle ? 'Sync' : 'Synced - sync again'),
            ),
          MutationPending() => const CircularProgressIndicator(),
          MutationError(:final error) => TextButton(
              key: const Key('retry'),
              // run() rethrows a failure; the UI shows it from MutationError instead.
              onPressed: () => runSync(ref.container).ignore(),
              child: Text('Failed: $error - Retry'),
            ),
        },
        Expanded(
          child: ListView(children: [
            for (final t in todos)
              ListTile(
                key: Key('todo-${t.id}'),
                leading: Checkbox(
                  value: t.done,
                  onChanged: (_) => ref.read(todosProvider.notifier).toggle(t.id),
                ),
                title: Text(t.title),
                trailing: IconButton(
                  icon: const Icon(Icons.delete),
                  onPressed: () => ref.read(todosProvider.notifier).delete(t.id),
                ),
              ),
          ]),
        ),
      ]),
    );
  }
}
