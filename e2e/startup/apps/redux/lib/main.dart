import 'package:material_ui/material_ui.dart';
import 'package:flutter_redux/flutter_redux.dart';
import 'package:redux/redux.dart';
import 'ui.dart';

class AppState {
  const AppState(this.count, this.todos);
  final int count;
  final List<Todo> todos;
}

class Increment {}

class AddTodo {
  AddTodo(this.title);
  final String title;
}

class ToggleTodo {
  ToggleTodo(this.id);
  final int id;
}

AppState reducer(AppState s, dynamic a) => switch (a) {
      Increment() => AppState(s.count + 1, s.todos),
      AddTodo() => AppState(s.count, [...s.todos, Todo(s.todos.length, a.title, false)]),
      ToggleTodo() => AppState(s.count, [for (final t in s.todos) t.id == a.id ? t.toggled() : t]),
      _ => s,
    };

void main() {
  final store = Store<AppState>(reducer, initialState: const AppState(0, []));
  runApp(StoreProvider<AppState>(
    store: store,
    child: page(
      StoreConnector<AppState, int>(
        converter: (s) => s.state.count,
        builder: (_, n) => CounterView(n, () => store.dispatch(Increment())),
      ),
      StoreConnector<AppState, List<Todo>>(
        converter: (s) => s.state.todos,
        builder: (_, items) => TodoView(
          todos: items,
          onAdd: (t) => store.dispatch(AddTodo(t)),
          onToggle: (id) => store.dispatch(ToggleTodo(id)),
        ),
      ),
    ),
  ));
}
