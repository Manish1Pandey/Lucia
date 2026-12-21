// A Lucia store written to pass every lucia_lint rule. Enable the plugin in
// analysis_options.yaml (see the README), open this file in your IDE and it
// shows no warnings. Run it with `dart run example/main.dart`.
// ignore_for_file: avoid_print
import 'package:lucia/lucia.dart';

/// A list of to-do titles.
class TodoStore extends Store<List<String>> {
  TodoStore() : super(const []);

  /// Changes go through set() with a new list, so listeners are told.
  void add(String title) => set([...state, title]);
}

void main() {
  final todos = TodoStore()
    ..add('write docs')
    ..add('ship');
  print(todos.state); // [write docs, ship]
  todos.dispose();
}
