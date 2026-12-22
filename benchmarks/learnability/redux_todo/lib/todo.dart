import 'package:redux/redux.dart';
import 'package:shared_preferences/shared_preferences.dart';

enum Filter { all, active, done }

enum SyncStatus { idle, running, failed, done }

typedef Todo = ({int id, String title, bool done});

class AppState {
  const AppState({
    this.todos = const [],
    this.filter = Filter.all,
    this.doneCount = 0,
    this.sync = SyncStatus.idle,
    this.syncError,
    this.nextId = 0,
  });

  final List<Todo> todos;
  final Filter filter;
  final int doneCount;
  final SyncStatus sync;
  final Object? syncError;
  final int nextId;

  List<Todo> get visible => switch (filter) {
        Filter.all => todos,
        Filter.active => todos.where((t) => !t.done).toList(),
        Filter.done => todos.where((t) => t.done).toList(),
      };

  AppState copyWith({
    List<Todo>? todos,
    Filter? filter,
    int? doneCount,
    SyncStatus? sync,
    Object? syncError,
    int? nextId,
  }) =>
      AppState(
        todos: todos ?? this.todos,
        filter: filter ?? this.filter,
        doneCount: doneCount ?? this.doneCount,
        sync: sync ?? this.sync,
        syncError: syncError ?? this.syncError,
        nextId: nextId ?? this.nextId,
      );
}

class AddTodo {
  AddTodo(this.title);
  final String title;
}

class ToggleTodo {
  ToggleTodo(this.id);
  final int id;
}

class DeleteTodo {
  DeleteTodo(this.id);
  final int id;
}

class SetFilter {
  SetFilter(this.filter);
  final Filter filter;
}

class StartSync {}

class SyncFinished {
  SyncFinished([this.error]);
  final Object? error;
}

AppState reducer(AppState s, dynamic action) {
  switch (action) {
    case AddTodo(:final title) when title.trim().isNotEmpty:
      final todo = (id: s.nextId, title: title.trim(), done: false);
      return s.copyWith(todos: [...s.todos, todo], nextId: s.nextId + 1);
    case ToggleTodo(:final id):
      final done = !s.todos.firstWhere((t) => t.id == id).done;
      return s.copyWith(
        todos: [
          for (final t in s.todos)
            if (t.id == id) (id: id, title: t.title, done: done) else t,
        ],
        doneCount: done ? s.doneCount + 1 : (s.doneCount > 0 ? s.doneCount - 1 : 0),
      );
    case DeleteTodo(:final id):
      return s.copyWith(todos: s.todos.where((t) => t.id != id).toList());
    case SetFilter(:final filter):
      return s.copyWith(filter: filter);
    case StartSync():
      return s.copyWith(sync: SyncStatus.running);
    case SyncFinished(:final error):
      return s.copyWith(
        sync: error == null ? SyncStatus.done : SyncStatus.failed,
        syncError: error,
      );
  }
  return s;
}

/// Runs the sync for StartSync and saves the done counter after each change.
List<Middleware<AppState>> middleware(
  Future<void> Function() syncer,
  SharedPreferences prefs,
) =>
    [
      (store, action, next) {
        next(action);
        if (action is StartSync) {
          syncer().then(
            (_) => store.dispatch(SyncFinished()),
            onError: (Object e) => store.dispatch(SyncFinished(e)),
          );
        }
        prefs.setInt('doneCount', store.state.doneCount);
      },
    ];

Store<AppState> createStore(Future<void> Function() syncer, SharedPreferences prefs) =>
    Store<AppState>(
      reducer,
      initialState: AppState(doneCount: prefs.getInt('doneCount') ?? 0),
      middleware: middleware(syncer, prefs),
    );
