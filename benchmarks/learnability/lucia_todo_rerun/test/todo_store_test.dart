import 'package:flutter_lucia/testing.dart';
import 'package:lucia_todo_rerun/todo.dart';

void main() {
  storeTest<TodoStore>('add then toggle marks the item done',
      build: () => TodoStore(() async {}),
      act: (s) => s
        ..add('milk')
        ..toggle(0),
      expect: [
        [(id: 0, title: 'milk', done: false)],
        [(id: 0, title: 'milk', done: true)],
      ]);

  test('filter, counter and delete', () {
    final store = TodoStore(() async {})
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(store.doneCount.value, 1);
    store.filter.value = Filter.active;
    expect(store.visible.map((t) => t.title), ['a']);
    store.filter.value = Filter.done;
    expect(store.visible.map((t) => t.title), ['b']);
    store.delete(1);
    expect(store.state.length, 1);
  });

  test('done counter survives a restart', () {
    TodoStore(() async {}).doneCount.value = 2;
    expect(TodoStore(() async {}).doneCount.value, 2); // restored
  });
}
