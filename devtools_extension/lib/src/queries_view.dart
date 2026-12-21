import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'model.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

/// Runs a query action: on one key ([cell]), a whole query ([query]), or
/// every query ([QueryAction.refetchStale]).
typedef QueryActionCallback = void Function(QueryAction action, {int? query, int? cell});

/// The Queries tab: every live `CachedQuery`, its options, and each cached
/// key with its status, data age, listeners and last fetch time, with
/// refetch, invalidate and remove.
///
/// Keys: arrows move between keys, Enter shows a key's details, R refetches,
/// I invalidates, Delete removes.
class QueriesView extends StatefulWidget {
  const QueriesView({
    super.key,
    required this.list,
    required this.onAction,
    this.filter = '',
    this.enabled = true,
    this.now = DateTime.now,
  });

  final QueryList list;
  final QueryActionCallback onAction;

  /// Shows only queries and keys whose text contains this (any case).
  final String filter;

  /// False while not connected: actions are off.
  final bool enabled;

  /// The clock data ages count with (tests pass their own).
  final DateTime Function() now;

  @override
  State<QueriesView> createState() => _QueriesViewState();
}

class _QueriesViewState extends State<QueriesView> {
  final _expanded = <int>{};
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _updateTicker();
  }

  @override
  void didUpdateWidget(QueriesView oldWidget) {
    super.didUpdateWidget(oldWidget);
    _updateTicker();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// Ages and fetch times count up once a second while any is shown.
  void _updateTicker() {
    final ticking = widget.list.queries.any(
      (q) => q.cells.any((c) => c.ageMs != null || c.status == QueryStatus.fetching),
    );
    if (ticking && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!ticking) {
      _tick?.cancel();
      _tick = null;
    }
  }

  int get _elapsedMs {
    final at = widget.list.receivedAt;
    if (at == null) return 0;
    final ms = widget.now().difference(at).inMilliseconds;
    return ms < 0 ? 0 : ms;
  }

  @override
  Widget build(BuildContext context) {
    final list = widget.list;
    final keyCount = list.cellCount;
    return PanelSection(
      title: list.available
          ? 'Queries ($keyCount ${keyCount == 1 ? 'key' : 'keys'} in ${list.queries.length})'
          : 'Queries',
      actions: [
        if (list.available && list.queries.isNotEmpty)
          SmallTextButton(
            key: const Key('refetch-stale'),
            label: 'Refetch stale',
            hint: 'Fetch again every stale key a widget or effect follows, as on app resume',
            onPressed: widget.enabled ? () => widget.onAction(QueryAction.refetchStale) : null,
          ),
      ],
      child: _content(context),
    );
  }

  Widget _content(BuildContext context) {
    final list = widget.list;
    if (!list.available) {
      return const EmptyState(
        'No queries yet.',
        hint: 'Every CachedQuery shows up here, with its cached keys, once the app makes '
            'its first one (debug and profile builds).',
      );
    }
    if (list.queries.isEmpty) {
      return const EmptyState(
        'No live queries.',
        hint: 'Every CachedQuery the app made has been disposed.',
      );
    }
    final filter = widget.filter.trim().toLowerCase();
    final elapsed = _elapsedMs;
    final groups = <(QueryInfo, List<QueryCellInfo>)>[];
    for (final query in list.queries) {
      if (filter.isEmpty || _matchesQuery(query, filter)) {
        groups.add((query, query.cells));
        continue;
      }
      final cells = [
        for (final cell in query.cells)
          if (_matchesCell(query, cell, elapsed, filter)) cell,
      ];
      if (cells.isNotEmpty) groups.add((query, cells));
    }
    if (groups.isEmpty) {
      return EmptyState(
        'No query or key matches "${widget.filter.trim()}".',
        hint: 'Press Esc in the filter to clear it.',
      );
    }
    return FocusTraversalGroup(
      child: ListView(
        children: [
          for (final (query, cells) in groups) ...[
            _QueryHeader(
              key: ValueKey('query-${query.id}'),
              query: query,
              enabled: widget.enabled,
              onAction: (action) => widget.onAction(action, query: query.id),
            ),
            if (cells.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 2, 16, 8),
                child: Text(
                  'No cached keys.',
                  style: TextStyle(color: LuciaTheme.of(context).outline, fontSize: LuciaText.small),
                ),
              ),
            for (final cell in cells) _row(context, query, cell, elapsed),
          ],
        ],
      ),
    );
  }

  bool _matchesQuery(QueryInfo query, String filter) =>
      query.name.toLowerCase().contains(filter) || query.type.toLowerCase().contains(filter);

  bool _matchesCell(QueryInfo query, QueryCellInfo cell, int elapsed, String filter) =>
      cell.key.toLowerCase().contains(filter) ||
      _status(query, cell, elapsed).name == filter ||
      (cell.data?.toLowerCase().contains(filter) ?? false) ||
      (cell.error?.toLowerCase().contains(filter) ?? false);

  static int? _age(QueryCellInfo cell, int elapsed) =>
      cell.ageMs == null ? null : cell.ageMs! + elapsed;

  /// Fresh data turns stale on screen once its stale time has passed (the
  /// app posts nothing for that).
  static QueryStatus _status(QueryInfo query, QueryCellInfo cell, int elapsed) {
    final age = _age(cell, elapsed);
    final staleAfter = query.staleAfterMs;
    if (cell.status == QueryStatus.fresh && staleAfter != null && age != null && age >= staleAfter) {
      return QueryStatus.stale;
    }
    return cell.status;
  }

  static Color statusColor(LuciaColors colors, QueryStatus status) => switch (status) {
        QueryStatus.fresh => colors.success,
        QueryStatus.stale => colors.warning,
        QueryStatus.fetching => colors.primary,
        QueryStatus.error => colors.error,
      };

  Widget _row(BuildContext context, QueryInfo query, QueryCellInfo cell, int elapsed) {
    final colors = LuciaTheme.of(context);
    final status = _status(query, cell, elapsed);
    final age = _age(cell, elapsed);
    final expanded = _expanded.contains(cell.id);
    void act(QueryAction action) => widget.onAction(action, query: query.id, cell: cell.id);
    final facts = <String>[
      if (status == QueryStatus.fetching && cell.fetchingMs != null)
        'fetching ${shortDuration(cell.fetchingMs! + elapsed)}'
      else if (age != null)
        '${shortDuration(age)} old',
      '${cell.listeners} ${cell.listeners == 1 ? 'listener' : 'listeners'}',
      if (cell.lastFetchMs != null) 'fetch ${shortDuration(cell.lastFetchMs!)}',
    ];
    final subtitle = cell.error ??
        cell.data ??
        (status == QueryStatus.fetching ? 'Fetching the first data...' : 'No data yet.');
    return ListRow(
      key: ValueKey('cell-${cell.id}'),
      title: cell.key.isEmpty ? '(empty key)' : cell.key,
      subtitle: subtitle,
      subtitleLines: 1,
      subtitleColor: cell.error != null ? colors.error : null,
      leadingWidget: StatusChip(label: status.name, color: statusColor(colors, status), width: 62),
      trailing: facts.join(' · '),
      trailingWidgets: [
        SmallTextButton(
          label: 'Refetch',
          hint: 'Fetch now, even if fresh (R)',
          onPressed: widget.enabled ? () => act(QueryAction.refetch) : null,
        ),
        SmallTextButton(
          label: 'Invalidate',
          hint: 'Mark stale: fetched again now if followed, else when next read (I)',
          onPressed: widget.enabled ? () => act(QueryAction.invalidate) : null,
        ),
        SmallTextButton(
          label: 'Remove',
          hint: 'Forget this key: its cell is disposed (Delete)',
          color: colors.error,
          onPressed: widget.enabled ? () => act(QueryAction.remove) : null,
        ),
      ],
      selected: expanded,
      semanticLabel: '${cell.key}: ${status.name}',
      onTap: () => setState(() => expanded ? _expanded.remove(cell.id) : _expanded.add(cell.id)),
      onKey: (event) {
        if (event is! KeyDownEvent || !widget.enabled) return KeyEventResult.ignored;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.keyR) {
          act(QueryAction.refetch);
        } else if (key == LogicalKeyboardKey.keyI) {
          act(QueryAction.invalidate);
        } else if (key == LogicalKeyboardKey.delete || key == LogicalKeyboardKey.backspace) {
          act(QueryAction.remove);
        } else {
          return KeyEventResult.ignored;
        }
        return KeyEventResult.handled;
      },
      details: expanded ? _CellDetails(query: query, cell: cell, age: age) : null,
    );
  }
}

class _QueryHeader extends StatelessWidget {
  const _QueryHeader({super.key, required this.query, required this.enabled, required this.onAction});

  final QueryInfo query;
  final bool enabled;
  final ValueChanged<QueryAction> onAction;

  String get _options {
    final staleAfter = query.staleAfterMs;
    final keepFor = query.keepForMs;
    final every = query.refetchEveryMs;
    return [
      if (query.label != null) query.type,
      if (staleAfter == null)
        'never stale'
      else if (staleAfter == 0)
        'stale at once'
      else
        'fresh for ${shortDuration(staleAfter)}',
      if (keepFor == null) 'kept until removed' else 'unused kept ${shortDuration(keepFor)}',
      if (every != null) 'polls every ${shortDuration(every)}',
    ].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final empty = query.cells.isEmpty;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 2),
      child: Row(
        children: [
          Flexible(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(text: query.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(
                    text: '   $_options',
                    style: TextStyle(color: colors.outline, fontSize: LuciaText.small),
                  ),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 8),
          ExcludeFocusTraversal(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SmallTextButton(
                  label: 'Refetch all',
                  hint: 'Fetch every key of ${query.name} now',
                  onPressed: enabled && !empty ? () => onAction(QueryAction.refetch) : null,
                ),
                SmallTextButton(
                  label: 'Invalidate all',
                  hint: 'Mark every key of ${query.name} stale',
                  onPressed: enabled && !empty ? () => onAction(QueryAction.invalidate) : null,
                ),
                SmallTextButton(
                  label: 'Remove all',
                  hint: 'Forget every key of ${query.name}',
                  color: colors.error,
                  onPressed: enabled && !empty ? () => onAction(QueryAction.remove) : null,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CellDetails extends StatelessWidget {
  const _CellDetails({required this.query, required this.cell, required this.age});

  final QueryInfo query;
  final QueryCellInfo cell;
  final int? age;

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final small = TextStyle(color: colors.onSurfaceVariant, fontSize: LuciaText.small);
    final facts = [
      '${query.name}[${cell.key}]',
      'store #${cell.id.toRadixString(16)}',
      '${cell.fetches} ${cell.fetches == 1 ? 'fetch' : 'fetches'}',
      if (cell.failures > 0) '${cell.failures} failed',
      if (age != null) 'data ${shortDuration(age!)} old' else 'no data yet',
      if (cell.lastFetchMs != null) 'last fetch took ${shortDuration(cell.lastFetchMs!)}',
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(facts.join(' · '), style: small),
        if (cell.error != null) ...[
          const SizedBox(height: 4),
          Text('Error: ${cell.error}', style: small.copyWith(color: colors.error)),
        ],
        if (cell.data != null) ...[
          const SizedBox(height: 4),
          Text(
            cell.data!,
            maxLines: 20,
            overflow: TextOverflow.ellipsis,
            style: small.copyWith(color: colors.onSurface, fontFamily: 'monospace'),
          ),
        ],
      ],
    );
  }
}
