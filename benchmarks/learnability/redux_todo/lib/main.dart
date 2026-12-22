import 'dart:math';

import 'package:flutter_redux/flutter_redux.dart';
import 'package:material_ui/material_ui.dart';
import 'package:redux/redux.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'todo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(TodoApp(store: createStore(fakeSync, prefs)));
}

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key, required this.store});

  final Store<AppState> store;

  @override
  Widget build(BuildContext context) => StoreProvider(
        store: store,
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
    StoreProvider.of<AppState>(context).dispatch(AddTodo(_input.text));
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          StoreConnector<AppState, int>(
            converter: (store) => store.state.doneCount,
            distinct: true,
            builder: (_, doneCount) => Padding(
              padding: const EdgeInsets.all(16),
              child: Badge(
                key: const Key('doneBadge'),
                label: Text('$doneCount'),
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
        StoreConnector<AppState, Filter>(
          converter: (store) => store.state.filter,
          distinct: true,
          builder: (context, filter) => SegmentedButton<Filter>(
            segments: [
              for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
            ],
            selected: {filter},
            onSelectionChanged: (s) =>
                StoreProvider.of<AppState>(context).dispatch(SetFilter(s.first)),
          ),
        ),
        StoreConnector<AppState, Store<AppState>>(
          converter: (store) => store,
          builder: (_, store) => switch (store.state.sync) {
            SyncStatus.idle || SyncStatus.done => TextButton(
                key: const Key('sync'),
                onPressed: () => store.dispatch(StartSync()),
                child: Text(store.state.sync == SyncStatus.idle ? 'Sync' : 'Synced - sync again'),
              ),
            SyncStatus.running => const CircularProgressIndicator(),
            SyncStatus.failed => TextButton(
                key: const Key('retry'),
                onPressed: () => store.dispatch(StartSync()),
                child: Text('Failed: ${store.state.syncError} - Retry'),
              ),
          },
        ),
        Expanded(
          child: StoreConnector<AppState, Store<AppState>>(
            converter: (store) => store,
            builder: (_, store) => ListView(children: [
              for (final t in store.state.visible)
                ListTile(
                  key: Key('todo-${t.id}'),
                  leading: Checkbox(
                    value: t.done,
                    onChanged: (_) => store.dispatch(ToggleTodo(t.id)),
                  ),
                  title: Text(t.title),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () => store.dispatch(DeleteTodo(t.id)),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
