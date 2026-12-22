import 'package:flutter_test/flutter_test.dart';
import 'package:signals/signals_flutter.dart';
import 'package:signals_todo/todo.dart';

void main() {
  test('add, toggle, filter, delete and persisted counter', () async {
    final s = TodoStore(syncer: () async {});
    await s.doneCount.init(); // the saved count loads async
    s
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(s.doneCount.value, 1);
    s.filter.value = Filter.active;
    expect(s.visible.value.map((t) => t.title), ['a']);
    s.filter.value = Filter.done;
    expect(s.visible.value.map((t) => t.title), ['b']);
    s.delete(1);
    expect(s.todos.length, 1);

    final restarted = TodoStore(syncer: () async {});
    await restarted.doneCount.init();
    expect(restarted.doneCount.value, 1);
  });

  test('sync goes loading -> error -> data on retry', () async {
    var calls = 0;
    final s = TodoStore(
      syncer: () async {
        if (++calls == 1) throw Exception('offline');
      },
    );
    await s.sync();
    expect(s.synced.value, isA<AsyncError<bool>>());
    await s.sync();
    expect(s.synced.value, AsyncState.data(true));
  });
}
