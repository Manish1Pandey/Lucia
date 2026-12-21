import 'package:flutter_lucia/flutter_lucia.dart';

import '../data/api.dart';
import '../data/models.dart';

typedef Move = ({int taskId, Status from, double fromPosition});

/// All tasks, by column.
final class Board extends AsyncStore<List<Task>> {
  Board(this.api);

  final Api api;

  List<Task> get tasks => state.data ?? const [];

  /// Each column's tasks, in order.
  late final columns = Derived(() {
    final byStatus = {for (final s in Status.values) s: <Task>[]};
    for (final task in tasks) {
      byStatus[task.status]!.add(task);
    }
    for (final list in byStatus.values) {
      list.sort((a, b) => a.position.compareTo(b.position));
    }
    return byStatus;
  });

  /// The last move, while it can be undone.
  Move? lastMove;

  Future<void> refresh() => load(api.tasks);

  /// Forgets everything (sign-out).
  void clear() {
    lastMove = null;
    _put(const []);
  }

  Future<Task> create(String title, String notes) async {
    final task = await api.createTask(title, notes);
    _put([...tasks, task]);
    track('task_created', {'checklist': false});
    return task;
  }

  /// Moves [task] to [index] in column [to]; saved on the server. On
  /// failure the move is taken back and the error rethrown.
  Future<void> move(Task task, Status to, int index) async {
    final column = [
      for (final t in columns.state[to]!)
        if (t.id != task.id) t,
    ];
    final at = index.clamp(0, column.length);
    final before = at > 0 ? column[at - 1].position : null;
    final after = at < column.length ? column[at].position : null;
    final position = switch ((before, after)) {
      (null, null) => 1.0,
      (null, final a?) => a - 1,
      (final b?, null) => b + 1,
      (final b?, final a?) => (a + b) / 2,
    };
    if (task.status == to && task.position == position) return;
    final previous = tasks;
    lastMove = (
      taskId: task.id,
      from: task.status,
      fromPosition: task.position,
    );
    _put([
      for (final t in tasks)
        t.id == task.id ? t.copyWith(status: to, position: position) : t,
    ]);
    try {
      _replace(await api.updateTask(task.id, status: to, position: position));
      track('task_moved', {'from': task.status.name, 'to': to.name});
    } on Object {
      _put(previous);
      lastMove = null;
      rethrow;
    }
  }

  /// Puts the last moved task back where it was.
  Future<void> undoMove() async {
    final move = lastMove;
    if (move == null) return;
    lastMove = null;
    final previous = tasks;
    _put([
      for (final t in tasks)
        t.id == move.taskId
            ? t.copyWith(status: move.from, position: move.fromPosition)
            : t,
    ]);
    try {
      _replace(
        await api.updateTask(
          move.taskId,
          status: move.from,
          position: move.fromPosition,
        ),
      );
      track('task_move_undone');
    } on Object {
      _put(previous);
      rethrow;
    }
  }

  /// Takes a changed task from its detail screen.
  void replace(Task task) => _replace(task);

  void remove(int id) => _put([
    for (final t in tasks)
      if (t.id != id) t,
  ]);

  void _replace(Task task) =>
      _put([for (final t in tasks) t.id == task.id ? task : t]);

  void _put(List<Task> list) => set(AsyncData(list));
}
