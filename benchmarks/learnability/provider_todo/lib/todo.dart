import 'dart:collection';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Filter { all, active, done }

enum SyncStatus { idle, running, failed, done }

class Todo {
  Todo(this.id, this.title);
  final int id;
  final String title;
  bool done = false;
}

/// Follows docs.flutter.dev "Simple app state management" (CartModel) and
/// the provider README FAQ: async start-up work goes in the constructor.
class TodoModel extends ChangeNotifier {
  TodoModel({required this.syncer}) {
    _loadDoneCount();
  }

  final Future<void> Function() syncer;

  /// Internal, private state of the list.
  final List<Todo> _todos = [];
  Filter _filter = Filter.all;
  int _doneCount = 0;
  SyncStatus _syncStatus = SyncStatus.idle;
  Object? _syncError;
  var _nextId = 0;

  /// An unmodifiable view of the todos.
  UnmodifiableListView<Todo> get todos => UnmodifiableListView(_todos);
  Filter get filter => _filter;
  int get doneCount => _doneCount;
  SyncStatus get syncStatus => _syncStatus;
  Object? get syncError => _syncError;

  List<Todo> get visible => switch (_filter) {
    Filter.all => todos,
    Filter.active => _todos.where((t) => !t.done).toList(),
    Filter.done => _todos.where((t) => t.done).toList(),
  };

  /// Cookbook "Store key-value data on disk": read, default to 0.
  Future<void> _loadDoneCount() async {
    final prefs = await SharedPreferences.getInstance();
    _doneCount = prefs.getInt('doneCount') ?? 0;
    notifyListeners();
  }

  Future<void> _saveDoneCount() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('doneCount', _doneCount);
  }

  void setFilter(Filter value) {
    _filter = value;
    notifyListeners();
  }

  void add(String title) {
    if (title.trim().isEmpty) return;
    _todos.add(Todo(_nextId++, title.trim()));
    notifyListeners();
  }

  void toggle(int id) {
    final todo = _todos.firstWhere((t) => t.id == id);
    todo.done = !todo.done;
    if (todo.done) {
      _doneCount++;
    } else if (_doneCount > 0) {
      _doneCount--;
    }
    _saveDoneCount();
    notifyListeners();
  }

  void delete(int id) {
    _todos.removeWhere((t) => t.id == id);
    notifyListeners();
  }

  Future<void> sync() async {
    _syncStatus = SyncStatus.running;
    notifyListeners();
    try {
      await syncer();
      _syncStatus = SyncStatus.done;
    } catch (e) {
      _syncError = e;
      _syncStatus = SyncStatus.failed;
    }
    notifyListeners();
  }
}
