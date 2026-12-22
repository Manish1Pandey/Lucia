import 'package:flutter_test/flutter_test.dart';
import 'package:mobx/mobx.dart';
import 'package:mobx_todo/todo.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('add, toggle, filter, delete and persisted counter', () async {
    final prefs = await SharedPreferences.getInstance();
    final s = TodoStore(syncer: () async {}, prefs: prefs)
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(s.doneCount, 1);
    s.filter = Filter.active;
    expect(s.visible.map((t) => t.title), ['a']);
    s.filter = Filter.done;
    expect(s.visible.map((t) => t.title), ['b']);
    s.delete(1);
    expect(s.todos.length, 1);

    final restarted = TodoStore(syncer: () async {}, prefs: prefs);
    expect(restarted.doneCount, 1);
  });

  test('sync goes pending -> rejected -> fulfilled on retry', () async {
    var calls = 0;
    final s = TodoStore(
      syncer: () async {
        if (++calls == 1) throw Exception('offline');
      },
      prefs: await SharedPreferences.getInstance(),
    );
    await s.sync();
    expect(s.syncFuture!.status, FutureStatus.rejected);
    await s.sync();
    expect(s.syncFuture!.status, FutureStatus.fulfilled);
  });
}
