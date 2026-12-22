import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Filter { all, active, done }

enum SyncStatus { idle, running, failed, done }

class Todo {
  Todo(this.id, this.title, {this.done = false});
  final int id;
  final String title;
  bool done;
}

class TodoModel extends ChangeNotifier {
  TodoModel({required this.syncer, required this.prefs})
      : doneCount = prefs.getInt('doneCount') ?? 0;

  final Future<void> Function() syncer;
  final SharedPreferences prefs;

  final List<Todo> todos = [];
  Filter _filter = Filter.all;
  int doneCount;
  SyncStatus syncStatus = SyncStatus.idle;
  Object? syncError;
  var _nextId = 0;

  Filter get filter => _filter;
  set filter(Filter value) {
    _filter = value;
    notifyListeners();
  }

  List<Todo> get visible => switch (_filter) {
        Filter.all => todos,
        Filter.active => todos.where((t) => !t.done).toList(),
        Filter.done => todos.where((t) => t.done).toList(),
      };

  void add(String title) {
    if (title.trim().isEmpty) return;
    todos.add(Todo(_nextId++, title.trim()));
    notifyListeners();
  }

  void toggle(int id) {
    final todo = todos.firstWhere((t) => t.id == id);
    todo.done = !todo.done;
    if (todo.done) {
      doneCount++;
    } else if (doneCount > 0) {
      doneCount--;
    }
    prefs.setInt('doneCount', doneCount);
    notifyListeners();
  }

  void delete(int id) {
    todos.removeWhere((t) => t.id == id);
    notifyListeners();
  }

  Future<void> sync() async {
    syncStatus = SyncStatus.running;
    notifyListeners();
    try {
      await syncer();
      syncStatus = SyncStatus.done;
    } catch (e) {
      syncError = e;
      syncStatus = SyncStatus.failed;
    }
    notifyListeners();
  }
}
