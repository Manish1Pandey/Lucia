import 'package:redux/redux.dart';
class Todo { Todo(this.t); final String t; }
enum VisibilityFilter { showAll, showActive, showCompleted }
class TodosApi { Future<List<Todo>> fetchTodos() async => [Todo('a')]; }
class FetchTodosAction {}
class FetchTodosSucceededAction {
  final List<Todo> fetchedTodos;
  FetchTodosSucceededAction(this.fetchedTodos);
}
class FetchTodosFailedAction {
  final Exception error;
  FetchTodosFailedAction(this.error);
}
class AppState {
  List<Todo> todos;
  VisibilityFilter visibilityFilter;
  bool isFetching;
  Exception error;
  AppState({ 
    this.todos = const [], 
    this.visibilityFilter = VisibilityFilter.showAll,
    this.isFetching = false,
    this.error,
  });
}
void fetchTodosMiddleware(Store<AppState> store, action, NextDispatcher next) {
  if (action is FetchTodosAction) {
    final api = new TodosApi();
    api.fetchTodos().then((List<Todo> todos) {
      store.dispatch(new FetchTodosSucceededAction(todos));
    }).catchError((Exception error) {
      store.dispatch(new FetchTodosFailedAction(error));
    });  
  }
  next(action);
}
