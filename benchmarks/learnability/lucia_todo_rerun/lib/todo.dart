import 'package:flutter_lucia/flutter_lucia.dart';

enum Filter { all, active, done }

typedef Todo = ({int id, String title, bool done});

class TodoStore extends Store<List<Todo>> {
  TodoStore(this.syncer) : super(const []);

  final Future<void> Function() syncer;
  late final filter = own(Filter.all.cell);
  late final input = own(TextCell());
  late final sync = own(Mutation<void>());

  /// Lifetime count of items marked done, saved across restarts.
  late final doneCount = own(PersistedCell('todo.doneCount', 0));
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

  /// Adds what was typed and empties the field.
  void submit() {
    add(input.value);
    input.clear();
  }

  void toggle(int id) {
    set([
      for (final t in state)
        if (t.id == id) (id: t.id, title: t.title, done: !t.done) else t,
    ]);
    final nowDone = state.firstWhere((t) => t.id == id).done;
    if (nowDone) {
      doneCount.value++;
    } else if (doneCount.value > 0) {
      doneCount.value--;
    }
  }

  void delete(int id) => set(state.where((t) => t.id != id).toList());

  Future<void> runSync() => sync.run(syncer);
}
