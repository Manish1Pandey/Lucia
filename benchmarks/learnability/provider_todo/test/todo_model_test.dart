import 'package:flutter_test/flutter_test.dart';
import 'package:provider_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() => SharedPreferences.setMockInitialValues({}));

  test('add, toggle, filter, delete and persisted counter', () async {
    final m = TodoModel(syncer: () async {});
    await Future<void>.delayed(Duration.zero); // the saved count loads async
    m
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(m.doneCount, 1);
    m.setFilter(Filter.active);
    expect(m.visible.map((t) => t.title), ['a']);
    m.setFilter(Filter.done);
    expect(m.visible.map((t) => t.title), ['b']);
    m.delete(1);
    expect(m.todos.length, 1);

    final restarted = TodoModel(syncer: () async {});
    await Future<void>.delayed(Duration.zero);
    expect(restarted.doneCount, 1);
  });

  test('sync goes running -> failed -> done on retry', () async {
    var calls = 0;
    final m = TodoModel(
      syncer: () async {
        if (++calls == 1) throw Exception('offline');
      },
    );
    await m.sync();
    expect(m.syncStatus, SyncStatus.failed);
    await m.sync();
    expect(m.syncStatus, SyncStatus.done);
  });
}
