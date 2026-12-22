import 'package:flutter_test/flutter_test.dart';
import 'package:mobx_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  test('add, toggle, filter, delete and persisted counter', () async {
    final s = TodoStore(syncer: () async {});
    await Future<void>.delayed(Duration.zero); // the saved count loads async
    s
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(s.doneCount, 1);
    s.setFilter(Filter.active);
    expect(s.visible.map((t) => t.title), ['a']);
    s.setFilter(Filter.done);
    expect(s.visible.map((t) => t.title), ['b']);
    s.delete(1);
    expect(s.todos.length, 1);

    final restarted = TodoStore(syncer: () async {});
    await Future<void>.delayed(Duration.zero);
    expect(restarted.doneCount, 1);
  });

  test('sync goes running -> failed -> done on retry', () async {
    var calls = 0;
    final s = TodoStore(
      syncer: () async {
        if (++calls == 1) throw Exception('offline');
      },
    );
    await s.sync();
    expect(s.syncStatus, SyncStatus.failed);
    await s.sync();
    expect(s.syncStatus, SyncStatus.done);
  });
}
