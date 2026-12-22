import 'dart:math';

import 'package:flutter_mobx/flutter_mobx.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'todo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(TodoApp(store: TodoStore(syncer: fakeSync, prefs: prefs)));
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
  Widget build(BuildContext context) => MaterialApp(home: TodoPage(store: store));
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
          Observer(
            builder: (_) => Padding(
              padding: const EdgeInsets.all(16),
              child: Badge(
                key: const Key('doneBadge'),
                label: Text('${store.doneCount}'),
                child: const Icon(Icons.check_circle),
              ),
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
        Observer(
          builder: (_) => SegmentedButton<Filter>(
            segments: [
              for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
            ],
            selected: {store.filter},
            onSelectionChanged: (s) => store.filter = s.first,
          ),
        ),
        Observer(
          builder: (_) => switch (store.syncFuture?.status) {
            null || FutureStatus.fulfilled => TextButton(
                key: const Key('sync'),
                onPressed: store.sync,
                child: Text(store.syncFuture == null ? 'Sync' : 'Synced - sync again'),
              ),
            FutureStatus.pending => const CircularProgressIndicator(),
            FutureStatus.rejected => TextButton(
                key: const Key('retry'),
                onPressed: store.sync,
                child: Text('Failed: ${store.syncFuture!.error} - Retry'),
              ),
          },
        ),
        Expanded(
          child: Observer(
            builder: (_) => ListView(children: [
              for (final t in store.visible)
                ListTile(
                  key: Key('todo-${t.id}'),
                  leading: Checkbox(value: t.done, onChanged: (_) => store.toggle(t.id)),
                  title: Text(t.title),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () => store.delete(t.id),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
