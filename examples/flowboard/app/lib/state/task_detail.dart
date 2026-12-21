import 'package:flutter_lucia/flutter_lucia.dart';

import '../data/api.dart';
import '../data/models.dart';
import 'board.dart';

/// One task with its checklist, while its screen is open.
final class TaskDetail extends AsyncStore<Task> {
  TaskDetail(this.id, this.api, this.board) {
    reload();
  }

  final int id;
  final Api api;
  final Board board;

  /// "Saving…", "Saved" or an error, for the header.
  final saving = Cell<String?>(null);

  Task? get task => state.data;

  Future<void> reload() => load(() => api.task(id));

  void editTitle(String title) {
    if (title.trim().isEmpty) return;
    _local((t) => t.copyWith(title: title.trim()));
    debounced(
      editTitle,
      const Duration(milliseconds: 500),
      () => _save(title: title.trim()),
    );
  }

  void editNotes(String notes) {
    _local((t) => t.copyWith(notes: notes));
    debounced(
      editNotes,
      const Duration(milliseconds: 600),
      () => _save(notes: notes),
    );
  }

  Future<void> _save({String? title, String? notes}) async {
    saving.value = 'Saving…';
    try {
      final saved = await api.updateTask(id, title: title, notes: notes);
      board.replace(saved);
      saving.value = 'Saved';
    } on Object catch (e) {
      saving.value = describe(e);
    }
  }

  /// Moves the task to the end of [status]'s column.
  Future<void> setStatus(Status status) async {
    final current = task;
    if (current == null || current.status == status) return;
    final onBoard = board.tasks.where((t) => t.id == id).firstOrNull ?? current;
    final column = board.columns.state[status]!;
    await board.move(onBoard, status, column.length);
    final moved = board.tasks.where((t) => t.id == id).firstOrNull;
    _local((t) => t.copyWith(status: status, position: moved?.position));
  }

  Future<void> addItem(String text) async {
    if (text.trim().isEmpty) return;
    final item = await api.addItem(id, text.trim());
    _local((t) => t.copyWith(items: [...?t.items, item]));
    _syncBoard();
    track('checklist_item_added');
  }

  Future<void> toggle(Item item) async {
    final previous = task;
    _local(
      (t) => t.copyWith(
        items: [
          for (final i in t.items!)
            i.id == item.id ? i.copyWith(done: !i.done) : i,
        ],
      ),
    );
    try {
      await api.setItemDone(item.id, !item.done);
      _syncBoard();
    } on Object {
      if (previous != null) set(AsyncData(previous));
      rethrow;
    }
  }

  Future<void> removeItem(Item item) async {
    final previous = task;
    _local(
      (t) => t.copyWith(
        items: [
          for (final i in t.items!)
            if (i.id != item.id) i,
        ],
      ),
    );
    try {
      await api.deleteItem(item.id);
      _syncBoard();
    } on Object {
      if (previous != null) set(AsyncData(previous));
      rethrow;
    }
  }

  Future<void> delete() async {
    await api.deleteTask(id);
    board.remove(id);
    track('task_deleted');
  }

  void _local(Task Function(Task) change) {
    final current = task;
    if (current != null) set(AsyncData(change(current)));
  }

  void _syncBoard() {
    final current = task;
    if (current != null) board.replace(current);
  }
}
