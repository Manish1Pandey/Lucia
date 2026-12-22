import 'dart:math';

import 'package:flutter_redux/flutter_redux.dart';
import 'package:material_ui/material_ui.dart';
import 'package:redux/redux.dart';

import 'todo.dart';

void main() => runApp(const TodoApp());

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

/// The store is created inside a State object, as the flutter_redux README
/// advises, and given to StoreProvider above MaterialApp.
class TodoApp extends StatefulWidget {
  const TodoApp({super.key, this.syncer = fakeSync});

  final Future<void> Function() syncer;

  @override
  State<TodoApp> createState() => _TodoAppState();
}

class _TodoAppState extends State<TodoApp> {
  late final store = createStore(widget.syncer);

  @override
  Widget build(BuildContext context) => StoreProvider<AppState>(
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

  @override
  Widget build(BuildContext context) => StoreBuilder<AppState>(
    builder: (context, Store<AppState> store) {
      final state = store.state;
      void submit() {
        store.dispatch(AddTodoAction(_input.text));
        _input.clear();
      }

      return Scaffold(
        appBar: AppBar(
          title: const Text('Todos'),
          actions: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Badge(
                key: const Key('doneBadge'),
                label: Text('${state.doneCount}'),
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
                    onSubmitted: (_) => submit(),
                  ),
                ),
                IconButton(
                  key: const Key('add'),
                  icon: const Icon(Icons.add),
                  onPressed: submit,
                ),
              ],
            ),
            SegmentedButton<Filter>(
              segments: [
                for (final f in Filter.values)
                  ButtonSegment(value: f, label: Text(f.name)),
              ],
              selected: {state.filter},
              onSelectionChanged: (s) => store.dispatch(s.first),
            ),
            state.isSyncing
                ? const CircularProgressIndicator()
                : TextButton(
                    key: Key(state.syncError == null ? 'sync' : 'retry'),
                    onPressed: () => store.dispatch(SyncAction()),
                    child: Text(
                      state.syncError != null
                          ? 'Failed: ${state.syncError} - Retry'
                          : state.synced
                          ? 'Synced - sync again'
                          : 'Sync',
                    ),
                  ),
            Expanded(
              child: ListView(
                children: [
                  for (final t in state.visible)
                    ListTile(
                      key: Key('todo-${t.id}'),
                      leading: Checkbox(
                        value: t.done,
                        onChanged: (_) =>
                            store.dispatch(ToggleTodoAction(t.id)),
                      ),
                      title: Text(t.title),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete),
                        onPressed: () => store.dispatch(DeleteTodoAction(t.id)),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      );
    },
  );
}
