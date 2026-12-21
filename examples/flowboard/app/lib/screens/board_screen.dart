import 'dart:async';

import 'package:flutter_lucia/flutter_lucia.dart';
import 'package:lucia_router/lucia_router.dart';
import 'package:material_ui/material_ui.dart';

import '../app.dart';
import '../data/api.dart';
import '../data/models.dart';
import '../ui/theme.dart';
import '../ui/widgets.dart';
import 'frame.dart';

/// The three columns.
class BoardScreen extends StatefulWidget {
  const BoardScreen(this.app, {super.key});

  final App app;

  @override
  State<BoardScreen> createState() => _BoardScreenState();
}

class _BoardScreenState extends State<BoardScreen> {
  final _scroll = ScrollController();
  Timer? _edge;

  @override
  void dispose() {
    _edge?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  /// Scrolls sideways while a dragged card is held near an edge.
  void _dragAt(Offset global) {
    final box = context.findRenderObject() as RenderBox?;
    if (box == null || !_scroll.hasClients) return;
    final x = box.globalToLocal(global).dx;
    final step = x < 48 ? -14.0 : (x > box.size.width - 48 ? 14.0 : 0.0);
    _edge?.cancel();
    if (step == 0) return;
    _edge = Timer.periodic(const Duration(milliseconds: 16), (_) {
      final next = (_scroll.offset + step).clamp(
        0.0,
        _scroll.position.maxScrollExtent,
      );
      _scroll.jumpTo(next);
    });
  }

  void _dragEnd() => _edge?.cancel();

  Future<void> _move(Task task, Status to, int index) async {
    final app = widget.app;
    try {
      await app.board.move(task, to, index);
      if (!mounted || app.board.lastMove == null) return;
      app.nav.snack(
        Snack(
          Text('Moved to ${to.label}'),
          duration: const Duration(seconds: 5),
          action: SnackAction(
            label: 'Undo',
            onPressed: () => app.board.undoMove().catchError(
              (Object e) => app.nav.snack(describe(e)),
            ),
          ),
        ),
      );
    } on Object catch (e) {
      app.nav.snack(describe(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = widget.app;
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('new-task'),
        onPressed: () => app.nav.sheet<void>(CreateTaskSheet(app)),
        icon: const Icon(Icons.add_rounded),
        label: const Text('New task'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TabHeader(app: app, title: 'Board'),
          Expanded(
            child: Watch((_) {
              final state = app.board.state;
              if (state case AsyncError(:final error, previousData: null)) {
                return Problem(describe(error), onRetry: app.board.refresh);
              }
              if (state case AsyncLoading(previousData: null)) {
                return const _Skeleton();
              }
              final columns = app.board.columns.state;
              return LayoutBuilder(
                builder: (context, box) {
                  final width = box.maxWidth >= 1000
                      ? (box.maxWidth - 48) / 3
                      : (box.maxWidth * 0.86).clamp(260.0, 340.0);
                  return ListView(
                    controller: _scroll,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 96),
                    children: [
                      for (final status in Status.values)
                        SizedBox(
                          width: width,
                          child: BoardColumn(
                            key: Key('column-${status.name}'),
                            app: app,
                            status: status,
                            tasks: columns[status]!,
                            onDrop: (task, index) => _move(task, status, index),
                            onDragAt: _dragAt,
                            onDragEnd: _dragEnd,
                          ),
                        ),
                    ],
                  );
                },
              );
            }),
          ),
        ],
      ),
    );
  }
}

/// One column: a drop target that opens a gap where the card will land.
class BoardColumn extends StatefulWidget {
  const BoardColumn({
    required this.app,
    required this.status,
    required this.tasks,
    required this.onDrop,
    required this.onDragAt,
    required this.onDragEnd,
    super.key,
  });

  final App app;
  final Status status;
  final List<Task> tasks;
  final void Function(Task task, int index) onDrop;
  final void Function(Offset global) onDragAt;
  final VoidCallback onDragEnd;

  @override
  State<BoardColumn> createState() => _BoardColumnState();
}

class _BoardColumnState extends State<BoardColumn> {
  final Map<int, GlobalKey> _keys = {};
  int? _gap;

  /// Where a card dropped at [global] goes, ignoring the dragged card.
  int _indexAt(Offset global, Task dragged) {
    var index = 0;
    for (final task in widget.tasks) {
      if (task.id == dragged.id) continue;
      final box =
          _keys[task.id]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final centre = box.localToGlobal(box.size.center(Offset.zero));
      if (global.dy > centre.dy) index++;
    }
    return index;
  }

  @override
  Widget build(BuildContext context) {
    final status = widget.status;
    final text = Theme.of(context).textTheme;
    return DragTarget<Task>(
      onWillAcceptWithDetails: (_) => true,
      onMove: (d) {
        final gap = _indexAt(d.offset, d.data);
        if (gap != _gap) setState(() => _gap = gap);
      },
      onLeave: (_) => setState(() => _gap = null),
      onAcceptWithDetails: (d) {
        final index = _indexAt(d.offset, d.data);
        setState(() => _gap = null);
        widget.onDrop(d.data, index);
      },
      builder: (context, candidates, _) {
        final hovering = candidates.isNotEmpty;
        // The dragged card stays mounted (faded) so its drag can finish;
        // the gap index already skips it.
        final dragged = hovering ? candidates.first?.id : null;
        final others = [
          for (final t in widget.tasks)
            if (t.id != dragged) t,
        ];
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6),
          child: Panel(
            glow: hovering,
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    StatusDot(status.index),
                    const SizedBox(width: 8),
                    Text(status.label, style: text.titleMedium),
                    const Spacer(),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 250),
                      transitionBuilder: (c, a) =>
                          ScaleTransition(scale: a, child: c),
                      child: Text(
                        '${widget.tasks.length}',
                        key: ValueKey(widget.tasks.length),
                        style: const TextStyle(
                          fontFamily: mono,
                          color: Palette.muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: widget.app.board.refresh,
                    child: ListView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      children: [
                        if (widget.tasks.isEmpty && !hovering)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 28),
                            child: Text(
                              status == Status.todo
                                  ? 'Nothing planned. Add a task.'
                                  : 'Drop a card here.',
                              textAlign: TextAlign.center,
                              style: text.bodySmall,
                            ),
                          ),
                        for (final (i, task) in widget.tasks.indexed) ...[
                          _Gap(
                            open:
                                hovering &&
                                task.id != dragged &&
                                _gap == others.indexOf(task),
                          ),
                          Entrance(
                            key: ValueKey('card-${task.id}'),
                            index: i,
                            child: TaskCard(
                              key: _keys.putIfAbsent(task.id, GlobalKey.new),
                              app: widget.app,
                              task: task,
                              onDragAt: widget.onDragAt,
                              onDragEnd: widget.onDragEnd,
                            ),
                          ),
                        ],
                        _Gap(open: hovering && (_gap ?? -1) >= others.length),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap({required this.open});

  final bool open;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: const Duration(milliseconds: 180),
    curve: Curves.easeOut,
    height: open ? 64 : 0,
    margin: EdgeInsets.only(bottom: open ? 10 : 0),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(14),
      border: open
          ? Border.all(
              color: Theme.of(
                context,
              ).colorScheme.primary.withValues(alpha: 0.6),
            )
          : null,
      color: Theme.of(
        context,
      ).colorScheme.primary.withValues(alpha: open ? 0.06 : 0),
    ),
  );
}

/// A task on the board: tap to open, long-press to drag.
class TaskCard extends StatelessWidget {
  const TaskCard({
    required this.app,
    required this.task,
    required this.onDragAt,
    required this.onDragEnd,
    super.key,
  });

  final App app;
  final Task task;
  final void Function(Offset global) onDragAt;
  final VoidCallback onDragEnd;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final card = _CardFace(task: task);
      return LongPressDraggable<Task>(
        data: task,
        delay: const Duration(milliseconds: 220),
        dragAnchorStrategy: pointerDragAnchorStrategy,
        onDragUpdate: (d) => onDragAt(d.globalPosition),
        onDragEnd: (_) => onDragEnd(),
        onDraggableCanceled: (_, _) => onDragEnd(),
        feedback: Transform.translate(
          offset: Offset(-box.maxWidth / 2, -32),
          child: Transform.rotate(
            angle: -0.04,
            child: Material(
              color: Colors.transparent,
              child: SizedBox(
                width: box.maxWidth,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(14),
                    boxShadow: [
                      BoxShadow(
                        color: Theme.of(
                          context,
                        ).colorScheme.primary.withValues(alpha: 0.35),
                        blurRadius: 30,
                      ),
                    ],
                  ),
                  child: card,
                ),
              ),
            ),
          ),
        ),
        childWhenDragging: Opacity(opacity: 0.3, child: card),
        child: Pressable(
          onTap: () => app.nav.go(app.task(task.id)),
          child: card,
        ),
      );
    },
  );
}

class _CardFace extends StatelessWidget {
  const _CardFace({required this.task});

  final Task task;

  @override
  Widget build(BuildContext context) {
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Palette.raised,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Palette.line),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Hero(
            tag: 'task-${task.id}',
            child: Material(
              color: Colors.transparent,
              child: Text(
                task.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          if (task.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              task.notes,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          if (task.itemCount > 0) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: TweenAnimationBuilder<double>(
                      tween: Tween(end: task.progress),
                      duration: const Duration(milliseconds: 500),
                      curve: Curves.easeOutCubic,
                      builder: (context, v, _) => LinearProgressIndicator(
                        value: v,
                        minHeight: 5,
                        backgroundColor: Palette.line,
                        color: primary,
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Text(
                  '${task.doneCount}/${task.itemCount}',
                  style: const TextStyle(
                    fontFamily: mono,
                    fontSize: 12,
                    color: Palette.muted,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _Skeleton extends StatefulWidget {
  const _Skeleton();

  @override
  State<_Skeleton> createState() => _SkeletonState();
}

class _SkeletonState extends State<_Skeleton>
    with SingleTickerProviderStateMixin {
  late final _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1100),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: 0.35, end: 0.8).animate(_c),
    child: ListView(
      key: const Key('board-loading'),
      padding: const EdgeInsets.all(18),
      children: [
        for (var i = 0; i < 4; i++)
          Container(
            height: 72,
            margin: const EdgeInsets.only(bottom: 12),
            decoration: BoxDecoration(
              color: Palette.raised,
              borderRadius: BorderRadius.circular(14),
            ),
          ),
      ],
    ),
  );
}

/// The new-task sheet.
class CreateTaskSheet extends StatefulWidget {
  const CreateTaskSheet(this.app, {super.key});

  final App app;

  @override
  State<CreateTaskSheet> createState() => _CreateTaskSheetState();
}

class _CreateTaskSheetState extends State<CreateTaskSheet> {
  final _title = TextEditingController();
  final _notes = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_title.text.trim().isEmpty) {
      setState(() => _error = 'Give the task a title.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.app.board.create(_title.text.trim(), _notes.text.trim());
      if (mounted) Navigator.of(context).pop();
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
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.fromLTRB(
      20,
      0,
      20,
      20 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('New task', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        TextField(
          key: const Key('new-title'),
          controller: _title,
          autofocus: true,
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Title'),
        ),
        const SizedBox(height: 12),
        TextField(
          key: const Key('new-notes'),
          controller: _notes,
          minLines: 2,
          maxLines: 4,
          decoration: const InputDecoration(labelText: 'Notes (optional)'),
        ),
        AnimatedSize(
          duration: const Duration(milliseconds: 200),
          child: _error == null
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: Palette.danger),
                  ),
                ),
        ),
        const SizedBox(height: 18),
        GradientButton(
          key: const Key('create'),
          label: 'Add task',
          busy: _busy,
          onPressed: _create,
        ),
      ],
    ),
  );
}
