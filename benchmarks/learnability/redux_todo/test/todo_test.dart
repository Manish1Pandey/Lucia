import 'package:flutter_test/flutter_test.dart';
import 'package:redux_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  test('add, toggle, filter, delete and persisted counter', () async {
    final store = createStore(() async {});
    await pumpEventQueue(); // the saved count loads async
    store
      ..dispatch(AddTodoAction('a'))
      ..dispatch(AddTodoAction('b'))
      ..dispatch(ToggleTodoAction(1));
    expect(store.state.doneCount, 1);
    store.dispatch(Filter.active);
    expect(store.state.visible.map((t) => t.title), ['a']);
    store.dispatch(Filter.done);
    expect(store.state.visible.map((t) => t.title), ['b']);
    store.dispatch(DeleteTodoAction(1));
    expect(store.state.todos.length, 1);

    final restarted = createStore(() async {});
    await pumpEventQueue();
    expect(restarted.state.doneCount, 1);
  });

  test('sync goes running -> failed -> done on retry', () async {
    var calls = 0;
    final store = createStore(() async {
      if (++calls == 1) throw Exception('offline');
    });
    store.dispatch(SyncAction());
    expect(store.state.isSyncing, true);
    await pumpEventQueue();
    expect(store.state.syncError, isNotNull);
    store.dispatch(SyncAction());
    await pumpEventQueue();
    expect(store.state.synced, true);
  });
}
