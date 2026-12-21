import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'ui.dart';
import 'bench_hook.dart';

class CounterCubit extends Cubit<int> {
  CounterCubit() : super(0);
  void increment() => emit(state + 1);
}

class TodoCubit extends Cubit<List<Todo>> {
  TodoCubit() : super(const []);
  void add(String t) => emit([...state, Todo(state.length, t, false)]);
  void toggle(int id) => emit([for (final t in state) t.id == id ? t.toggled() : t]);
}

void main() {
  Bench.markMain();
  _run();
}

void _run() => runApp(MultiBlocProvider(
      providers: [
        BlocProvider(create: (_) => CounterCubit()),
        BlocProvider(create: (_) => TodoCubit()),
      ],
      child: page(
        BlocBuilder<CounterCubit, int>(
            builder: (c, n) => CounterView(n, c.read<CounterCubit>().increment)),
        BlocBuilder<TodoCubit, List<Todo>>(builder: (c, items) {
          final t = c.read<TodoCubit>();
          return TodoView(todos: items, onAdd: t.add, onToggle: t.toggle);
        }),
      ),
    ));
