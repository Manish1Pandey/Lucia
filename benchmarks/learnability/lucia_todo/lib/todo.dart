import 'package:flutter_lucia/flutter_lucia.dart';

enum Filter { all, active, done }

typedef Todo = ({int id, String title, bool done});

/// Lifetime count of items marked done, saved across restarts.
class DoneCounterStore extends Store<int> with Persist<int> {
  DoneCounterStore() : super(0);

  void increment() => set(state + 1);
  void decrement() => set(state > 0 ? state - 1 : 0);

  @override
  String get persistKey => 'todo.doneCount';

  @override
  Object? toJson(int state) => state;

  @override
  int fromJson(Object? json) => json! as int;
}

class TodoStore extends Store<List<Todo>> {
  TodoStore(this.counter, this.syncer) : super(const []);

  final DoneCounterStore counter;
  final Future<void> Function() syncer;
  final filter = Filter.all.cell;
  final sync = Mutation<void>();
  var _nextId = 0;

  List<Todo> get visible => switch (filter.value) {
        Filter.all => state,
        Filter.active => state.where((t) => !t.done).toList(),
        Filter.done => state.where((t) => t.done).toList(),
      };

  void add(String title) {
    if (title.trim().isEmpty) return;
    set([...state, (id: _nextId++, title: title.trim(), done: false)]);
  }

  void toggle(int id) {
    set([
      for (final t in state)
        if (t.id == id) (id: t.id, title: t.title, done: !t.done) else t,
    ]);
    final nowDone = state.firstWhere((t) => t.id == id).done;
    nowDone ? counter.increment() : counter.decrement();
  }

  void delete(int id) => set(state.where((t) => t.id != id).toList());

  Future<void> runSync() => sync.run(syncer);
}
