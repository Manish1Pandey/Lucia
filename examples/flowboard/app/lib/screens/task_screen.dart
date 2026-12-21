import 'dart:math' as math;

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../state/task_detail.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';

/// One task: title, status, notes and checklist; saves as you type.
class TaskScreen extends StatelessWidget {
  const TaskScreen(this.app, this.id, {super.key});

  final App app;
  final int id;

  @override
  Widget build(BuildContext context) {
    final detail = context.of<TaskDetail>(id);
    return Backdrop(
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Watch((_) {
            final state = detail.state;
            final task = state.data;
            if (task == null) {
              if (state case AsyncError(:final error)) {
                return ContentWidth(
                  child: Column(
                    children: [
                      _Bar(app: app, detail: detail),
                      Expanded(
                        child: Problem(describe(error), onRetry: detail.reload),
                      ),
                    ],
                  ),
                );
              }
              // Loading: fly the title in from the board while the rest loads.
              final fromBoard = app.board.tasks
                  .where((t) => t.id == id)
                  .firstOrNull;
              return ContentWidth(
                child: Column(
                  children: [
                    _Bar(app: app, detail: detail),
                    if (fromBoard != null) _HeroTitle(task: fromBoard),
                    const Expanded(
                      child: Center(child: CircularProgressIndicator()),
                    ),
                  ],
                ),
              );
            }
            return ContentWidth(
              child: _Body(app: app, detail: detail, task: task),
            );
          }),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.app, required this.detail});

  final App app;
  final TaskDetail detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
    child: Row(
      children: [
        IconButton(
          key: const Key('back'),
          onPressed: app.nav.back,
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        const Spacer(),
        Watch(
          (_) => AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: Text(
              detail.saving.value ?? '',
              key: ValueKey(detail.saving.value),
              style: const TextStyle(
                fontFamily: mono,
                fontSize: 12,
                color: Palette.muted,
              ),
            ),
          ),
        ),
        IconButton(
          key: const Key('delete-task'),
          tooltip: 'Delete',
          onPressed: detail.task == null
              ? null
              : () => app.nav.push<void>(app.deleteTask(detail.id)),
          icon: const Icon(Icons.delete_outline_rounded),
        ),
      ],
    ),
  );
}

class _HeroTitle extends StatelessWidget {
  const _HeroTitle({required this.task});

  final Task task;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
    child: Align(
      alignment: Alignment.centerLeft,
      child: Hero(
        tag: 'task-${task.id}',
        child: Material(
          color: Colors.transparent,
          child: Text(
            task.title,
            style: Theme.of(context).textTheme.headlineSmall,
          ),
        ),
      ),
    ),
  );
}

class _Body extends StatefulWidget {
  const _Body({required this.app, required this.detail, required this.task});

  final App app;
  final TaskDetail detail;
  final Task task;

  @override
  State<_Body> createState() => _BodyState();
}

class _BodyState extends State<_Body> {
  late final _title = TextEditingController(text: widget.task.title);
  late final _notes = TextEditingController(text: widget.task.notes);
  final _item = TextEditingController();

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    _item.dispose();
    super.dispose();
  }

  Future<void> _guard(Future<void> Function() action) async {
    try {
      await action();
    } on Object catch (e) {
      widget.app.nav.snack(describe(e));
    }
  }

  Future<void> _addItem() async {
    final text = _item.text;
    if (text.trim().isEmpty) return;
    _item.clear();
    await _guard(() => widget.detail.addItem(text));
  }

  @override
  Widget build(BuildContext context) {
    final task = widget.task;
    final detail = widget.detail;
    final items = task.items ?? const <Item>[];
    final text = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Bar(app: widget.app, detail: detail),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Hero(
                      tag: 'task-${task.id}',
                      child: Material(
                        color: Colors.transparent,
                        child: TextField(
                          key: const Key('title-field'),
                          controller: _title,
                          maxLines: null,
                          style: text.headlineSmall,
                          decoration: const InputDecoration(
                            filled: false,
                            border: InputBorder.none,
                            enabledBorder: InputBorder.none,
                            focusedBorder: InputBorder.none,
                            contentPadding: EdgeInsets.zero,
                            isDense: true,
                          ),
                          onChanged: detail.editTitle,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  _ProgressRing(done: task.doneCount, total: task.itemCount),
                ],
              ),
              const SizedBox(height: 18),
              _StatusPicker(
                status: task.status,
                onPick: (s) => _guard(() => detail.setStatus(s)),
              ),
              const SizedBox(height: 22),
              Text('Notes', style: text.titleMedium),
              const SizedBox(height: 8),
              TextField(
                key: const Key('notes-field'),
                controller: _notes,
                minLines: 3,
                maxLines: 8,
                decoration: const InputDecoration(hintText: 'Add details'),
                onChanged: detail.editNotes,
              ),
              const SizedBox(height: 24),
              Row(
                children: [
                  Text('Checklist', style: text.titleMedium),
                  const Spacer(),
                  Text(
                    '${task.doneCount}/${task.itemCount}',
                    style: const TextStyle(
                      fontFamily: mono,
                      color: Palette.muted,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              for (final (i, item) in items.indexed)
                Entrance(
                  key: ValueKey('item-${item.id}'),
                  index: i,
                  child: Dismissible(
                    key: ValueKey('dismiss-${item.id}'),
                    direction: DismissDirection.endToStart,
                    onDismissed: (_) => _guard(() => detail.removeItem(item)),
                    background: Container(
                      alignment: Alignment.centerRight,
                      padding: const EdgeInsets.only(right: 18),
                      decoration: BoxDecoration(
                        color: Palette.danger.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(
                        Icons.delete_rounded,
                        color: Palette.danger,
                      ),
                    ),
                    child: _ItemRow(
                      item: item,
                      onToggle: () => _guard(() => detail.toggle(item)),
                    ),
                  ),
                ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('item-field'),
                      controller: _item,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _addItem(),
                      decoration: const InputDecoration(hintText: 'Add a step'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    key: const Key('add-item'),
                    onPressed: _addItem,
                    icon: const Icon(Icons.add_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatusPicker extends StatelessWidget {
  const _StatusPicker({required this.status, required this.onPick});

  final Status status;
  final void Function(Status) onPick;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(4),
    decoration: BoxDecoration(
      color: Palette.raised,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: Palette.line),
    ),
    child: LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth / Status.values.length;
        return Stack(
          children: [
            AnimatedPositioned(
              duration: const Duration(milliseconds: 300),
              curve: Curves.easeOutCubic,
              left: width * status.index,
              width: width,
              top: 0,
              bottom: 0,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: Palette.status(status.index).withValues(alpha: 0.18),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: Palette.status(status.index).withValues(alpha: 0.6),
                  ),
                ),
              ),
            ),
            Row(
              children: [
                for (final s in Status.values)
                  Expanded(
                    child: InkWell(
                      key: Key('status-${s.name}'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => onPick(s),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            StatusDot(s.index),
                            const SizedBox(width: 6),
                            Text(
                              s.label,
                              style: TextStyle(
                                fontWeight: s == status
                                    ? FontWeight.w700
                                    : FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        );
      },
    ),
  );
}

class _ItemRow extends StatelessWidget {
  const _ItemRow({required this.item, required this.onToggle});

  final Item item;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return InkWell(
      key: Key('item-${item.text}'),
      borderRadius: BorderRadius.circular(12),
      onTap: onToggle,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
        child: Row(
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 220),
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                gradient: item.done ? Palette.gradient : null,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(
                  color: item.done ? Colors.transparent : Palette.muted,
                  width: 1.5,
                ),
              ),
              child: AnimatedScale(
                scale: item.done ? 1 : 0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOutBack,
                child: const Icon(
                  Icons.check_rounded,
                  size: 16,
                  color: Palette.background,
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AnimatedDefaultTextStyle(
                duration: const Duration(milliseconds: 220),
                style: TextStyle(
                  fontFamily: body,
                  fontSize: 15,
                  color: item.done ? Palette.muted : Palette.text,
                  decoration: item.done
                      ? TextDecoration.lineThrough
                      : TextDecoration.none,
                  decorationColor: primary,
                ),
                child: Text(item.text),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProgressRing extends StatelessWidget {
  const _ProgressRing({required this.done, required this.total});

  final int done;
  final int total;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: total == 0 ? 0 : done / total),
    duration: const Duration(milliseconds: 600),
    curve: Curves.easeOutCubic,
    builder: (context, v, _) => SizedBox.square(
      dimension: 46,
      child: CustomPaint(
        painter: RingPainter(v, stroke: 5),
        child: Center(
          child: Text(
            '${(v * 100).round()}%',
            style: const TextStyle(fontFamily: mono, fontSize: 11),
          ),
        ),
      ),
    ),
  );
}

/// A gradient ring filled to [value] (0–1).
class RingPainter extends CustomPainter {
  RingPainter(this.value, {this.stroke = 10});

  final double value;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(stroke / 2);
    canvas.drawArc(
      rect,
      0,
      2 * math.pi,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = Palette.line,
    );
    if (value <= 0) return;
    canvas.drawArc(
      rect,
      -math.pi / 2,
      2 * math.pi * value.clamp(0, 1),
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..shader = const SweepGradient(
          colors: [Palette.teal, Palette.violet, Palette.teal],
          transform: GradientRotation(-math.pi / 2),
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(RingPainter old) =>
      old.value != value || old.stroke != stroke;
}

/// Asks before deleting; reads the task screen's store.
class DeleteTaskDialog extends StatefulWidget {
  const DeleteTaskDialog(this.app, this.id, {super.key});

  final App app;
  final int id;

  @override
  State<DeleteTaskDialog> createState() => _DeleteTaskDialogState();
}

class _DeleteTaskDialogState extends State<DeleteTaskDialog> {
  bool _busy = false;
  String? _error;

  Future<void> _delete() async {
    final app = widget.app;
    final detail = context.of<TaskDetail>(widget.id);
    setState(() => _busy = true);
    try {
      await detail.delete();
      app.nav.go(app.boardTab);
      app.nav.snack('Task deleted');
    } on Object catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = describe(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = context.of<TaskDetail>(widget.id);
    return AlertDialog(
      title: const Text('Delete task?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Watch(
            (context) => Text(
              '"${detail.task?.title ?? 'this task'}" and its checklist will be removed.',
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Palette.danger)),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : widget.app.nav.back,
          child: const Text('Cancel'),
        ),
        FilledButton(
          key: const Key('confirm-delete'),
          style: FilledButton.styleFrom(backgroundColor: Palette.danger),
          onPressed: _busy ? null : _delete,
          child: const Text('Delete'),
        ),
      ],
    );
  }
}
