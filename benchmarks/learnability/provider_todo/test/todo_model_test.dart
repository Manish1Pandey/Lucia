import 'package:flutter_test/flutter_test.dart';
import 'package:provider_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('add, toggle, filter, delete and persisted counter', () async {
    final prefs = await SharedPreferences.getInstance();
    final m = TodoModel(syncer: () async {}, prefs: prefs)
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(m.doneCount, 1);
    m.filter = Filter.active;
    expect(m.visible.map((t) => t.title), ['a']);
    m.filter = Filter.done;
    expect(m.visible.map((t) => t.title), ['b']);
    m.delete(1);
    expect(m.todos.length, 1);

    final restarted = TodoModel(syncer: () async {}, prefs: prefs);
    expect(restarted.doneCount, 1);
  });

  test('sync goes running -> failed -> done on retry', () async {
    var calls = 0;
    final m = TodoModel(
      syncer: () async {
        if (++calls == 1) throw Exception('offline');
      },
      prefs: await SharedPreferences.getInstance(),
    );
    await m.sync();
    expect(m.syncStatus, SyncStatus.failed);
    await m.sync();
    expect(m.syncStatus, SyncStatus.done);
  });
}
