import 'dart:math';

import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import 'todo.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  HydratedBloc.storage = await HydratedStorage.build(
    storageDirectory: HydratedStorageDirectory((await getApplicationDocumentsDirectory()).path),
  );
  runApp(const TodoApp());
}

final _random = Random();

Future<void> fakeSync() async {
  await Future<void>.delayed(const Duration(seconds: 1));
  if (_random.nextBool()) throw Exception('network down');
}

class TodoApp extends StatelessWidget {
  const TodoApp({super.key, this.syncer = fakeSync});

  final Future<void> Function() syncer;

  @override
  Widget build(BuildContext context) => MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => DoneCounterCubit()),
          BlocProvider(create: (context) => TodoBloc(context.read<DoneCounterCubit>())),
          BlocProvider(create: (_) => SyncCubit(syncer)),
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
    context.read<TodoBloc>().add(TodoAdded(_input.text));
    _input.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Todos'),
        actions: [
          BlocBuilder<DoneCounterCubit, int>(
            builder: (context, count) => Padding(
              padding: const EdgeInsets.all(16),
              child: Badge(
                key: const Key('doneBadge'),
                label: Text('$count'),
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
        BlocSelector<TodoBloc, TodoState, Filter>(
          selector: (state) => state.filter,
          builder: (context, filter) => SegmentedButton<Filter>(
            segments: [
              for (final f in Filter.values) ButtonSegment(value: f, label: Text(f.name)),
            ],
            selected: {filter},
            onSelectionChanged: (s) => context.read<TodoBloc>().add(FilterChanged(s.first)),
          ),
        ),
        BlocBuilder<SyncCubit, SyncState>(
          builder: (context, state) {
            final sync = context.read<SyncCubit>().sync;
            return switch (state) {
              SyncIdle() || SyncSuccess() => TextButton(
                  key: const Key('sync'),
                  onPressed: sync,
                  child: Text(state is SyncIdle ? 'Sync' : 'Synced - sync again'),
                ),
              SyncLoading() => const CircularProgressIndicator(),
              SyncFailure(:final error) => TextButton(
                  key: const Key('retry'),
                  onPressed: sync,
                  child: Text('Failed: $error - Retry'),
                ),
            };
          },
        ),
        Expanded(
          child: BlocBuilder<TodoBloc, TodoState>(
            builder: (context, state) => ListView(children: [
              for (final t in state.visible)
                ListTile(
                  key: Key('todo-${t.id}'),
                  leading: Checkbox(
                    value: t.done,
                    onChanged: (_) => context.read<TodoBloc>().add(TodoToggled(t.id)),
                  ),
                  title: Text(t.title),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete),
                    onPressed: () => context.read<TodoBloc>().add(TodoDeleted(t.id)),
                  ),
                ),
            ]),
          ),
        ),
      ]),
    );
  }
}
