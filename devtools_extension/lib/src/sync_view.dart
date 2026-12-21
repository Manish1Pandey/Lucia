import 'package:flutter/widgets.dart';

import 'model.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

/// The Sync queue tab: each live `SyncQueue`, its waiting jobs (oldest
/// first, the next one to send on top) and the jobs that gave up, with
/// send now, retry failed and discard failed.
class SyncView extends StatefulWidget {
  const SyncView({
    super.key,
    required this.list,
    required this.onAction,
    this.filter = '',
    this.enabled = true,
  });

  final SyncList list;
  final void Function(SyncAction action, int queue) onAction;

  /// Shows only jobs whose name, data or error contains this (any case).
  final String filter;

  /// False while not connected: actions are off.
  final bool enabled;

  @override
  State<SyncView> createState() => _SyncViewState();
}

class _SyncViewState extends State<SyncView> {
  /// Jobs showing their details, by job id.
  final _expanded = <String>{};

  SyncList get list => widget.list;

  @override
  Widget build(BuildContext context) {
    final pending = list.queues.fold(0, (n, q) => n + q.pending.length);
    final failed = list.queues.fold(0, (n, q) => n + q.failed.length);
    return PanelSection(
      title: list.available ? 'Sync queue ($pending waiting, $failed failed)' : 'Sync queue',
      child: _content(context),
    );
  }

  bool _matches(SyncJobInfo job, String filter) =>
      job.name.toLowerCase().contains(filter) ||
      (job.data?.toLowerCase().contains(filter) ?? false) ||
      (job.lastError?.toLowerCase().contains(filter) ?? false);

  Widget _content(BuildContext context) {
    if (!list.available) {
      return const EmptyState(
        'No sync queue yet.',
        hint: 'Jobs of every SyncQueue show up here, waiting and failed, once the app '
            'makes its first one (debug and profile builds).',
      );
    }
    if (list.queues.isEmpty) {
      return const EmptyState(
        'No live sync queues.',
        hint: 'Every SyncQueue the app made has been disposed.',
      );
    }
    final filter = widget.filter.trim().toLowerCase();
    final children = <Widget>[];
    var shown = 0;
    for (final queue in list.queues) {
      final pending = [
        for (final (i, job) in queue.pending.indexed)
          if (filter.isEmpty || _matches(job, filter)) (i, job),
      ];
      final failed = [
        for (final (i, job) in queue.failed.indexed)
          if (filter.isEmpty || _matches(job, filter)) (i, job),
      ];
      if (filter.isNotEmpty && pending.isEmpty && failed.isEmpty) continue;
      shown++;
      children
        ..add(_QueueHeader(
          key: ValueKey('queue-${queue.id}'),
          queue: queue,
          enabled: widget.enabled,
          onAction: (action) => widget.onAction(action, queue.id),
        ))
        ..add(_SubHeading('Waiting (${queue.pending.length})'));
      if (queue.pending.isEmpty) {
        children.add(const _Note('Nothing waiting: every job was sent.'));
      }
      for (final (i, job) in pending) {
        children.add(_jobRow(context, job, i == 0 ? 'next' : '#${i + 1}', queue, failed: false));
      }
      children.add(_SubHeading('Failed (${queue.failed.length})'));
      if (queue.failed.isEmpty) children.add(const _Note('No failed jobs.'));
      for (final (i, job) in failed) {
        children.add(_jobRow(context, job, '#${i + 1}', queue, failed: true));
      }
    }
    if (shown == 0) {
      return EmptyState(
        'No job matches "${widget.filter.trim()}".',
        hint: 'Press Esc in the filter to clear it.',
      );
    }
    return FocusTraversalGroup(child: ListView(children: children));
  }

  Widget _jobRow(BuildContext context, SyncJobInfo job, String leading, SyncQueueInfo queue, {required bool failed}) {
    final colors = LuciaTheme.of(context);
    final max = queue.maxAttempts;
    final attempts = job.attempts == 0
        ? null
        : max == null || failed
            ? '${job.attempts} ${job.attempts == 1 ? 'attempt' : 'attempts'}'
            : '${job.attempts} of $max attempts';
    final id = '${failed ? 'f' : 'p'}${job.id}';
    final expanded = _expanded.contains(id);
    final small = TextStyle(color: colors.onSurfaceVariant, fontSize: LuciaText.small);
    return ListRow(
      key: ValueKey('job-$id'),
      leading: leading,
      title: job.name,
      subtitle: job.lastError ?? job.data ?? 'null',
      subtitleLines: 1,
      subtitleColor: job.lastError != null ? colors.error : null,
      trailing: attempts,
      selected: expanded,
      semanticLabel: '${job.name}${failed ? ', failed' : ''}',
      onTap: () => setState(() => expanded ? _expanded.remove(id) : _expanded.add(id)),
      details: !expanded
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('job ${job.id}', style: small),
                if (job.lastError != null)
                  Text('Last error: ${job.lastError}', style: small.copyWith(color: colors.error)),
                Text(
                  job.data ?? 'null',
                  maxLines: 20,
                  overflow: TextOverflow.ellipsis,
                  style: small.copyWith(color: colors.onSurface, fontFamily: 'monospace'),
                ),
              ],
            ),
    );
  }
}

class _QueueHeader extends StatelessWidget {
  const _QueueHeader({super.key, required this.queue, required this.enabled, required this.onAction});

  final SyncQueueInfo queue;
  final bool enabled;
  final ValueChanged<SyncAction> onAction;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final online = queue.online;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
      child: Row(
        children: [
          Flexible(
            child: Text(
              queue.label != null ? '${queue.label}  (${queue.key})' : queue.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
          ),
          const SizedBox(width: 8),
          if (queue.syncing) ...[
            StatusChip(label: 'sending', color: colors.primary),
            const SizedBox(width: 4),
          ],
          if (online != null) ...[
            StatusChip(label: online ? 'online' : 'offline', color: online ? colors.success : colors.warning),
            const SizedBox(width: 4),
          ],
          if (queue.retryWaiting) StatusChip(label: 'retry waiting', color: colors.warning),
          const Spacer(),
          ExcludeFocusTraversal(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SmallTextButton(
                  label: 'Send now',
                  hint: 'Send the waiting jobs now, skipping a retry wait (not while offline)',
                  onPressed: enabled && queue.pending.isNotEmpty ? () => onAction(SyncAction.flush) : null,
                ),
                SmallTextButton(
                  label: 'Retry failed',
                  hint: 'Move the failed jobs back to the queue and send them',
                  onPressed: enabled && queue.failed.isNotEmpty ? () => onAction(SyncAction.retryFailed) : null,
                ),
                SmallTextButton(
                  label: 'Discard failed',
                  hint: 'Forget the failed jobs',
                  color: colors.error,
                  onPressed: enabled && queue.failed.isNotEmpty ? () => onAction(SyncAction.discardFailed) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SubHeading extends StatelessWidget {
  const _SubHeading(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
        child: Text(
          text,
          style: TextStyle(
            fontSize: LuciaText.small,
            fontWeight: FontWeight.w600,
            color: LuciaTheme.of(context).onSurfaceVariant,
          ),
        ),
      );
}

class _Note extends StatelessWidget {
  const _Note(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: Text(text, style: TextStyle(color: LuciaTheme.of(context).outline, fontSize: LuciaText.small)),
      );
}
