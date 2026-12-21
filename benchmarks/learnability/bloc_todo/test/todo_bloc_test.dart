import 'dart:io';

import 'package:bloc_test/bloc_test.dart';
import 'package:bloc_todo/todo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hydrated_bloc/hydrated_bloc.dart';

Future<void> useTempStorage([Directory? dir]) async {
  HydratedBloc.storage = await HydratedStorage.build(
    storageDirectory: HydratedStorageDirectory((dir ?? Directory.systemTemp.createTempSync()).path),
  );
}

void main() {
  setUp(useTempStorage);

  blocTest<TodoBloc, TodoState>('add then toggle marks the item done',
      build: () => TodoBloc(DoneCounterCubit()),
      act: (b) => b
        ..add(TodoAdded('milk'))
        ..add(TodoToggled(0)),
      expect: () => [
            isA<TodoState>().having((s) => s.todos, 'todos', [const Todo(0, 'milk')]),
            isA<TodoState>().having((s) => s.todos, 'todos', [const Todo(0, 'milk', done: true)]),
          ]);

  test('filter, counter, delete and counter survives a restart', () async {
    final dir = Directory.systemTemp.createTempSync();
    await useTempStorage(dir);
    final counter = DoneCounterCubit();
    final bloc = TodoBloc(counter)
      ..add(TodoAdded('a'))
      ..add(TodoAdded('b'))
      ..add(TodoToggled(1))
      ..add(FilterChanged(Filter.active));
    await pumpEventQueue();
    expect(counter.state, 1);
    expect(bloc.state.visible.map((t) => t.title), ['a']);
    bloc
      ..add(FilterChanged(Filter.done))
      ..add(TodoDeleted(1));
    await pumpEventQueue();
    expect(bloc.state.visible, isEmpty);

    await HydratedBloc.storage.close();
    await useTempStorage(dir); // a fresh app start
    expect(DoneCounterCubit().state, 1);
  });

  blocTest<SyncCubit, SyncState>('sync fails, then retry succeeds',
      build: () {
        var calls = 0;
        return SyncCubit(() async {
          if (++calls == 1) throw Exception('offline');
        });
      },
      act: (c) async {
        await c.sync();
        await c.sync();
      },
      expect: () => [isA<SyncLoading>(), isA<SyncFailure>(), isA<SyncLoading>(), isA<SyncSuccess>()]);
}
