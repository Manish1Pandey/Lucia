import 'package:flutter_test/flutter_test.dart';
import 'package:redux_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('add, toggle, filter, delete and persisted counter', () async {
    final prefs = await SharedPreferences.getInstance();
    final store = createStore(() async {}, prefs)
      ..dispatch(AddTodo('a'))
      ..dispatch(AddTodo('b'))
      ..dispatch(ToggleTodo(1));
    expect(store.state.doneCount, 1);
    store.dispatch(SetFilter(Filter.active));
    expect(store.state.visible.map((t) => t.title), ['a']);
    store.dispatch(SetFilter(Filter.done));
    expect(store.state.visible.map((t) => t.title), ['b']);
    store.dispatch(DeleteTodo(1));
    expect(store.state.todos.length, 1);

    final restarted = createStore(() async {}, prefs);
    expect(restarted.state.doneCount, 1);
  });

  test('sync goes running -> failed -> done on retry', () async {
    var calls = 0;
    final store = createStore(() async {
      if (++calls == 1) throw Exception('offline');
    }, await SharedPreferences.getInstance());
    store.dispatch(StartSync());
    expect(store.state.sync, SyncStatus.running);
    await pumpEventQueue();
    expect(store.state.sync, SyncStatus.failed);
    store.dispatch(StartSync());
    await pumpEventQueue();
    expect(store.state.sync, SyncStatus.done);
  });
}
