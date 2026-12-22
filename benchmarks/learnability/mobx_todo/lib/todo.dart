import 'package:mobx/mobx.dart';
import 'package:shared_preferences/shared_preferences.dart';

part 'todo.g.dart';

enum Filter { all, active, done }

enum SyncStatus { idle, running, failed, done }

/// As the MobX docs' Todos example: each todo is a small store.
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
  _TodoStore({required this.syncer}) {
    loadDoneCount();
  }

  final Future<void> Function() syncer;
  var _nextId = 0;

  @observable
  ObservableList<Todo> todos = ObservableList<Todo>();

  @observable
  Filter filter = Filter.all;

  /// Lifetime count of items marked done, saved across restarts.
  @observable
  int doneCount = 0;

  @observable
  SyncStatus syncStatus = SyncStatus.idle;

  @observable
  Object? syncError;

  @computed
  List<Todo> get visible => switch (filter) {
    Filter.all => todos,
    Filter.active => todos.where((t) => !t.done).toList(),
    Filter.done => todos.where((t) => t.done).toList(),
  };

  /// Cookbook "Store key-value data on disk": read, default to 0.
  @action
  Future<void> loadDoneCount() async {
    final prefs = await SharedPreferences.getInstance();
    doneCount = prefs.getInt('doneCount') ?? 0;
  }

  @action
  void setFilter(Filter value) => filter = value;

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
    SharedPreferences.getInstance().then(
      (p) => p.setInt('doneCount', doneCount),
    );
  }

  @action
  void delete(int id) => todos.removeWhere((t) => t.id == id);

  @action
  Future<void> sync() async {
    syncStatus = SyncStatus.running;
    try {
      await syncer();
      syncStatus = SyncStatus.done;
    } catch (e) {
      syncError = e;
      syncStatus = SyncStatus.failed;
    }
  }
}
