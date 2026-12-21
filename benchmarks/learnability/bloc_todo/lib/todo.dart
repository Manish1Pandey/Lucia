import 'package:hydrated_bloc/hydrated_bloc.dart';

enum Filter { all, active, done }

final class Todo {
  const Todo(this.id, this.title, {this.done = false});
  final int id;
  final String title;
  final bool done;

  Todo toggled() => Todo(id, title, done: !done);

  @override
  bool operator ==(Object other) =>
      other is Todo && other.id == id && other.title == title && other.done == done;

  @override
  int get hashCode => Object.hash(id, title, done);
}

final class TodoState {
  const TodoState({this.todos = const [], this.filter = Filter.all});
  final List<Todo> todos;
  final Filter filter;

  List<Todo> get visible => switch (filter) {
        Filter.all => todos,
        Filter.active => todos.where((t) => !t.done).toList(),
        Filter.done => todos.where((t) => t.done).toList(),
      };

  TodoState copyWith({List<Todo>? todos, Filter? filter}) =>
      TodoState(todos: todos ?? this.todos, filter: filter ?? this.filter);
}

sealed class TodoEvent {}

final class TodoAdded extends TodoEvent {
  TodoAdded(this.title);
  final String title;
}

final class TodoToggled extends TodoEvent {
  TodoToggled(this.id);
  final int id;
}

final class TodoDeleted extends TodoEvent {
  TodoDeleted(this.id);
  final int id;
}

final class FilterChanged extends TodoEvent {
  FilterChanged(this.filter);
  final Filter filter;
}

class TodoBloc extends Bloc<TodoEvent, TodoState> {
  TodoBloc(this.counter) : super(const TodoState()) {
    on<TodoAdded>((event, emit) {
      if (event.title.trim().isEmpty) return;
      emit(state.copyWith(todos: [...state.todos, Todo(_nextId++, event.title.trim())]));
    });
    on<TodoToggled>((event, emit) {
      final todos = [for (final t in state.todos) t.id == event.id ? t.toggled() : t];
      emit(state.copyWith(todos: todos));
      todos.firstWhere((t) => t.id == event.id).done ? counter.increment() : counter.decrement();
    });
    on<TodoDeleted>((event, emit) =>
        emit(state.copyWith(todos: state.todos.where((t) => t.id != event.id).toList())));
    on<FilterChanged>((event, emit) => emit(state.copyWith(filter: event.filter)));
  }

  final DoneCounterCubit counter;
  var _nextId = 0;
}

/// Lifetime count of items marked done, saved across restarts.
class DoneCounterCubit extends HydratedCubit<int> {
  DoneCounterCubit() : super(0);

  void increment() => emit(state + 1);
  void decrement() => emit(state > 0 ? state - 1 : 0);

  @override
  int fromJson(Map<String, dynamic> json) => json['value'] as int;

  @override
  Map<String, int> toJson(int state) => {'value': state};
}

sealed class SyncState {}

final class SyncIdle extends SyncState {}

final class SyncLoading extends SyncState {}

final class SyncSuccess extends SyncState {}

final class SyncFailure extends SyncState {
  SyncFailure(this.error);
  final Object error;
}

class SyncCubit extends Cubit<SyncState> {
  SyncCubit(this.syncer) : super(SyncIdle());

  final Future<void> Function() syncer;

  Future<void> sync() async {
    if (state is SyncLoading) return;
    emit(SyncLoading());
    try {
      await syncer();
      emit(SyncSuccess());
    } catch (e) {
      emit(SyncFailure(e));
    }
  }
}
