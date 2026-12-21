import 'dart:io';

import 'package:lucia/file_storage.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_test/lucia_test.dart';
import 'package:lucia_todo/todo.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  setUp(() async {
    Lucia.storage = await FileStorage.open(Directory.systemTemp.createTempSync());
  });

  storeTest<TodoStore>('add then toggle marks the item done',
      build: () => TodoStore(DoneCounterStore(), () async {}),
      act: (s) => s
        ..add('milk')
        ..toggle(0),
      expect: [
        [(id: 0, title: 'milk', done: false)],
        [(id: 0, title: 'milk', done: true)],
      ]);

  test('filter, counter and delete', () {
    final counter = DoneCounterStore();
    final store = TodoStore(counter, () async {})
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(counter.state, 1);
    store.filter.value = Filter.active;
    expect(store.visible.map((t) => t.title), ['a']);
    store.filter.value = Filter.done;
    expect(store.visible.map((t) => t.title), ['b']);
    store.delete(1);
    expect(store.state.length, 1);
  });

  test('done counter survives a restart', () async {
    final dir = Directory.systemTemp.createTempSync();
    Lucia.storage = await FileStorage.open(dir);
    DoneCounterStore()
      ..increment()
      ..increment();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    Lucia.storage = await FileStorage.open(dir); // a fresh app start
    expect(DoneCounterStore().state, 2);
  });
}
