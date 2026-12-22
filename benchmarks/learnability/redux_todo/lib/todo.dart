import 'package:redux/redux.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Filter { all, active, done }

class Todo {
  final int id;
  final String title;
  final bool done;
  Todo(this.id, this.title, {this.done = false});
}

/// State shape as in redux.dart doc/basics.md and doc/async.md.
class AppState {
  List<Todo> todos;
  Filter filter;
  int doneCount;
  bool isSyncing;
  bool synced;
  Object? syncError;
  AppState({
    this.todos = const [],
    this.filter = Filter.all,
    this.doneCount = 0,
    this.isSyncing = false,
    this.synced = false,
    this.syncError,
  });

  List<Todo> get visible => switch (filter) {
    Filter.all => todos,
    Filter.active => todos.where((t) => !t.done).toList(),
    Filter.done => todos.where((t) => t.done).toList(),
  };
}

class AddTodoAction {
  final String title;
  AddTodoAction(this.title);
}

class ToggleTodoAction {
  final int id;
  ToggleTodoAction(this.id);
}

class DeleteTodoAction {
  final int id;
  DeleteTodoAction(this.id);
}

class LoadDoneCountAction {}

class DoneCountLoadedAction {
  final int doneCount;
  DoneCountLoadedAction(this.doneCount);
}

class SyncAction {}

class SyncSucceededAction {}

class SyncFailedAction {
  final Object error;
  SyncFailedAction(this.error);
}

AppState todosReducer(AppState state, action) {
  if (action is AddTodoAction) {
    if (action.title.trim().isEmpty) return state;
    final id = state.todos.isEmpty ? 0 : state.todos.last.id + 1;
    return AppState(
      todos: List.from(state.todos)..add(Todo(id, action.title.trim())),
      filter: state.filter,
      doneCount: state.doneCount,
      isSyncing: state.isSyncing,
      synced: state.synced,
      syncError: state.syncError,
    );
  } else if (action is ToggleTodoAction) {
    final done = !state.todos.firstWhere((t) => t.id == action.id).done;
    return AppState(
      todos: [
        for (final t in state.todos)
          t.id == action.id ? Todo(t.id, t.title, done: done) : t,
      ],
      filter: state.filter,
      doneCount: done
          ? state.doneCount + 1
          : (state.doneCount > 0 ? state.doneCount - 1 : 0),
      isSyncing: state.isSyncing,
      synced: state.synced,
      syncError: state.syncError,
    );
  } else if (action is DeleteTodoAction) {
    return AppState(
      todos: state.todos.where((t) => t.id != action.id).toList(),
      filter: state.filter,
      doneCount: state.doneCount,
      isSyncing: state.isSyncing,
      synced: state.synced,
      syncError: state.syncError,
    );
  } else if (action is Filter) {
    return AppState(
      todos: state.todos,
      filter: action,
      doneCount: state.doneCount,
      isSyncing: state.isSyncing,
      synced: state.synced,
      syncError: state.syncError,
    );
  } else if (action is DoneCountLoadedAction) {
    return AppState(
      todos: state.todos,
      filter: state.filter,
      doneCount: action.doneCount,
      isSyncing: state.isSyncing,
      synced: state.synced,
      syncError: state.syncError,
    );
  } else if (action is SyncAction) {
    return AppState(
      todos: state.todos,
      filter: state.filter,
      doneCount: state.doneCount,
      isSyncing: true,
      synced: state.synced,
      syncError: null,
    );
  } else if (action is SyncSucceededAction) {
    return AppState(
      todos: state.todos,
      filter: state.filter,
      doneCount: state.doneCount,
      isSyncing: false,
      synced: true,
      syncError: null,
    );
  } else if (action is SyncFailedAction) {
    return AppState(
      todos: state.todos,
      filter: state.filter,
      doneCount: state.doneCount,
      isSyncing: false,
      synced: state.synced,
      syncError: action.error,
    );
  }
  return state;
}

/// Async work (the sync, loading and saving the counter) runs in
/// middleware, as doc/async.md shows.
Middleware<AppState> todosMiddleware(Future<void> Function() syncer) =>
    (Store<AppState> store, action, NextDispatcher next) {
      if (action is SyncAction) {
        syncer().then(
          (_) => store.dispatch(SyncSucceededAction()),
          onError: (Object error) => store.dispatch(SyncFailedAction(error)),
        );
      } else if (action is LoadDoneCountAction) {
        SharedPreferences.getInstance().then(
          (prefs) => store.dispatch(
            DoneCountLoadedAction(prefs.getInt('doneCount') ?? 0),
          ),
        );
      }
      next(action);
      if (action is ToggleTodoAction) {
        SharedPreferences.getInstance().then(
          (prefs) => prefs.setInt('doneCount', store.state.doneCount),
        );
      }
    };

Store<AppState> createStore(Future<void> Function() syncer) => Store<AppState>(
  todosReducer,
  initialState: AppState(),
  middleware: [todosMiddleware(syncer)],
)..dispatch(LoadDoneCountAction());
