import 'package:flutter_riverpod/experimental/mutation.dart';
import 'package:flutter_riverpod/experimental/persist.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_todo/todo.dart';

ProviderContainer makeContainer(Storage<String, String> storage, Future<void> Function() syncer) =>
    ProviderContainer.test(overrides: [
      storageProvider.overrideWith((ref) => storage),
      syncerProvider.overrideWithValue(syncer),
    ]);

void main() {
  test('add, toggle, filter, delete; counter survives a restart', () async {
    final storage = Storage<String, String>.inMemory();
    final c = makeContainer(storage, () async {});
    c.listen(doneCounterProvider, (_, _) {});
    await c.read(storageProvider.future);
    c.read(todosProvider.notifier)
      ..add('a')
      ..add('b')
      ..toggle(1);
    expect(c.read(doneCounterProvider), 1);
    c.read(filterProvider.notifier).select(Filter.active);
    expect(c.read(visibleTodosProvider).map((t) => t.title), ['a']);
    c.read(filterProvider.notifier).select(Filter.done);
    expect(c.read(visibleTodosProvider).map((t) => t.title), ['b']);
    c.read(todosProvider.notifier).delete(1);
    expect(c.read(todosProvider).length, 1);
    await pumpEventQueue();

    final restarted = makeContainer(storage, () async {});
    restarted.listen(doneCounterProvider, (_, _) {});
    await restarted.read(storageProvider.future);
    await pumpEventQueue();
    expect(restarted.read(doneCounterProvider), 1);
  });

  test('sync fails, then retry succeeds', () async {
    var calls = 0;
    final c = makeContainer(Storage.inMemory(), () async {
      if (++calls == 1) throw Exception('offline');
    });
    c.listen(syncMutation, (_, _) {});
    await expectLater(runSync(c), throwsException);
    expect(c.read(syncMutation), isA<MutationError<void>>());
    await runSync(c);
    expect(c.read(syncMutation), isA<MutationSuccess<void>>());
  });
}
