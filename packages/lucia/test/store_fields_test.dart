import 'package:lucia/lucia.dart';
import 'package:flutter_test/flutter_test.dart';

enum Filter { all, done }

class TodoStore extends Store<List<String>> {
  TodoStore() : super(const []);

  late final filter = cell(Filter.all);
  late final saving = mutation<int>();
  late final visits = persistedCell('fields.visits', 0);
  late final tags = persistedCell(
    'fields.tags',
    const <String>[],
    fromJson: (json) => [for (final t in json! as List) t as String],
  );
  final plain = 3.cell; // CellOf still works inside a store
}

/// A store member with one of the helper names wins over the helper.
class Named extends Store<int> {
  Named() : super(0);
  final cell = 'mine';
}

void main() {
  test('cell, mutation and persistedCell are owned by the store', () async {
    final store = TodoStore();
    final filter = store.filter;
    final saving = store.saving;
    final visits = store.visits;
    expect(filter.value, Filter.all);
    filter.value = Filter.done;
    expect(store.filter.value, Filter.done);
    await saving.run(() async => 7);
    expect(saving.state, const AsyncData(7));
    visits.value = 2;
    expect(store.plain.value, 3);

    store.dispose();
    expect(filter.isDisposed, isTrue);
    expect(saving.isDisposed, isTrue);
    expect(visits.isDisposed, isTrue);
    expect(store.plain.isDisposed, isFalse); // not owned
  });

  test('persistedCell saves and restores like PersistedCell', () {
    TodoStore()
      ..visits.value = 4
      ..tags.value = ['a', 'b'];
    final again = TodoStore();
    expect(again.visits.value, 4);
    expect(again.tags.value, ['a', 'b']);
  });

  test('same value notifies nobody (FR-02)', () {
    final store = TodoStore();
    var calls = 0;
    store.filter.addListener(() => calls++);
    store.filter.value = Filter.all;
    expect(calls, 0);
    store.filter.value = Filter.done;
    expect(calls, 1);
  });

  test('a field made after dispose is disposed at once', () {
    final store = TodoStore()..dispose();
    expect(store.filter.isDisposed, isTrue);
  });

  test('a member with the same name wins', () {
    expect(Named().cell, 'mine');
  });
}
