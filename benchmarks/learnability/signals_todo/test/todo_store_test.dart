import 'package:flutter_test/flutter_test.dart';
import 'package:signals_flutter/signals_flutter.dart';
import 'package:signals_todo/todo.dart';

void main() {
  test('add, toggle, filter, delete and persisted counter', () async {
    final storage = SignalsInMemoryKeyValueStore();
    final s = TodoStore(syncer: () async {}, storage: storage)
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

    final restarted = TodoStore(syncer: () async {}, storage: storage);
    await Future<void>.delayed(Duration.zero); // the saved value loads async
    expect(restarted.doneCount.value, 1);
  });

  test('sync goes loading -> error -> data on retry', () async {
    var calls = 0;
    final s = TodoStore(
      syncer: () async {
        if (++calls == 1) throw Exception('offline');
      },
      storage: SignalsInMemoryKeyValueStore(),
    );
    await s.sync();
    expect(s.synced.value, isA<AsyncError<bool>>());
    await s.sync();
    expect(s.synced.value, AsyncState.data(true));
  });
}
