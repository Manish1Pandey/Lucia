import 'package:redux/redux.dart';
class AddTodoAction {
  final Todo todo;
  AddTodoAction(this.todo);
}
enum VisibilityFilter {
  showAll,
  showActive,
  showCompleted
}
class Todo {
  String task;
  bool completed;
  Todo(this.task, {this.completed = false});
}
class AppState {
  List<Todo> todos;
  VisibilityFilter visibilityFilter;
  AppState({ 
    this.todos = const [], 
    this.visibilityFilter = VisibilityFilter.showAll,
  });
}
AppState todosReducer(AppState state, action) {
  if (action is AddTodoAction) {
    return new AppState(
      todos: new List.from(state.todos)..add(action.todo),
      visibilityFilter: state.visibilityFilter
    );
  } else if (action is VisibilityFilter) {
    return new AppState(
      todos: state.todos,
      visibilityFilter: action
    );
  } else {
    return state;
  }
}
main() {
  final store = new Store<AppState>(todosReducer, initialState: new AppState());
  print(store.state.todos); // Prints an empty list
  print(store.state.visibilityFilter); // Prints "VisibilityFilter.showAll"
  store.dispatch(new AddTodoAction(new Todo("Hello")));
  store.dispatch(VisibilityFilter.showActive);
  print(store.state.todos);
  print(store.state.visibilityFilter);
}
