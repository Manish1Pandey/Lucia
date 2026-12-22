import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'todo.g.dart';

enum Filter { all, active, done }

class Todo = _Todo with _$Todo;

abstract class _Todo with Store {
  _Todo(this.id, this.title);
  final int id;
  final String title;

  @observable
  bool done = false;
}

class TodoStore = _TodoStore with _$TodoStore;

abstract class _TodoStore with Store {
  _TodoStore({required this.syncer, required this.prefs}) {
    doneCount = prefs.getInt('doneCount') ?? 0;
    reaction((_) => doneCount, (int v) => prefs.setInt('doneCount', v));
  }

  final Future<void> Function() syncer;
  final SharedPreferences prefs;
  var _nextId = 0;

  final todos = ObservableList<Todo>();

  @observable
  Filter filter = Filter.all;

  @observable
  int doneCount = 0;

  @observable
  ObservableFuture<void>? syncFuture;

  @computed
  List<Todo> get visible => switch (filter) {
        Filter.all => todos.toList(),
        Filter.active => todos.where((t) => !t.done).toList(),
        Filter.done => todos.where((t) => t.done).toList(),
      };

  @action
  void add(String title) {
    if (title.trim().isEmpty) return;
    todos.add(Todo(_nextId++, title.trim()));
  }

  @action
  void toggle(int id) {
    final todo = todos.firstWhere((t) => t.id == id);
    todo.done = !todo.done;
    if (todo.done) {
      doneCount++;
    } else if (doneCount > 0) {
      doneCount--;
    }
  }

  @action
  void delete(int id) => todos.removeWhere((t) => t.id == id);

  @action
  Future<void> sync() async {
    final future = syncFuture = ObservableFuture(syncer());
    await future.catchError((_) {});
  }
}
