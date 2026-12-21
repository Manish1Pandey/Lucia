import 'package:flutter_riverpod/experimental/mutation.dart';
import 'package:flutter_riverpod/experimental/persist.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart';
import 'package:riverpod_sqflite/riverpod_sqflite.dart';
import 'package:sqflite/sqflite.dart';

enum Filter { all, active, done }

typedef Todo = ({int id, String title, bool done});

/// Shared storage for persisted providers; tests override it.
final storageProvider = FutureProvider<Storage<String, String>>((ref) async {
  return JsonSqFliteStorage.open(join(await getDatabasesPath(), 'riverpod.db'));
});

/// The fake network call; tests override it.
final syncerProvider = Provider<Future<void> Function()>((ref) => throw UnimplementedError());

/// Lifetime count of items marked done, saved across restarts.
class DoneCounter extends Notifier<int> {
  @override
  int build() {
    persist(
      ref.watch(storageProvider.future),
      key: 'doneCount',
      encode: (count) => '$count',
      decode: int.parse,
    );
    return 0;
  }

  void increment() => state++;
  void decrement() => state = state > 0 ? state - 1 : 0;
}

final doneCounterProvider = NotifierProvider<DoneCounter, int>(DoneCounter.new);

class Todos extends Notifier<List<Todo>> {
  var _nextId = 0;

  @override
  List<Todo> build() => const [];

  void add(String title) {
    if (title.trim().isEmpty) return;
    state = [...state, (id: _nextId++, title: title.trim(), done: false)];
  }

  void toggle(int id) {
    state = [
      for (final t in state)
        if (t.id == id) (id: t.id, title: t.title, done: !t.done) else t,
    ];
    final counter = ref.read(doneCounterProvider.notifier);
    state.firstWhere((t) => t.id == id).done ? counter.increment() : counter.decrement();
  }

  void delete(int id) => state = state.where((t) => t.id != id).toList();
}

final todosProvider = NotifierProvider<Todos, List<Todo>>(Todos.new);

class FilterNotifier extends Notifier<Filter> {
  @override
  Filter build() => Filter.all;

  void select(Filter filter) => state = filter;
}

final filterProvider = NotifierProvider<FilterNotifier, Filter>(FilterNotifier.new);

final visibleTodosProvider = Provider<List<Todo>>((ref) {
  final todos = ref.watch(todosProvider);
  return switch (ref.watch(filterProvider)) {
    Filter.all => todos,
    Filter.active => todos.where((t) => !t.done).toList(),
    Filter.done => todos.where((t) => t.done).toList(),
  };
});

final syncMutation = Mutation<void>();

Future<void> runSync(MutationTarget ref) =>
    syncMutation.run(ref, (tsx) => tsx.get(syncerProvider)());
