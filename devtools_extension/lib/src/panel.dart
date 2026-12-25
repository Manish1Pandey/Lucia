import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'connection.dart';
import 'model.dart';
import 'queries_view.dart';
import 'sync_view.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

/// The panel's tabs.
enum PanelTab {
  stores('Stores & changes'),
  queries('Queries'),
  sync('Sync queue');

  const PanelTab(this.label);

  final String label;
}

/// The Lucia panel: live stores, the change timeline and time travel; the
/// app's `CachedQuery` keys; its `SyncQueue` jobs.
///
/// Keys: Ctrl/Cmd+F or `/` filters, Esc clears the filter, Alt+1..3 picks
/// a tab, the arrow keys move between rows, Enter opens a row.
class LuciaPanel extends StatefulWidget {
  const LuciaPanel({super.key, required this.connection, this.now = DateTime.now});

  final LuciaConnection connection;

  /// The clock data ages count with (tests pass their own).
  final DateTime Function() now;

  @override
  State<LuciaPanel> createState() => _LuciaPanelState();
}

class _LuciaPanelState extends State<LuciaPanel> {
  StoreList _storeList = StoreList.empty;
  LogInfo _log = LogInfo.off;
  QueryList _queries = QueryList.none;
  SyncList _sync = SyncList.none;
  String? _error;
  bool _loading = true;
  PanelTab _tab = PanelTab.stores;
  StreamSubscription<void>? _changes;
  Timer? _coalesce;

  /// Stores showing their whole state, by id.
  final _openStores = <int>{};
  final _filter = TextEditingController();
  final _filterFocus = FocusNode(debugLabel: 'filter');
  final _panelFocus = FocusNode(debugLabel: 'panel', skipTraversal: true);

  /// Bumped by each call to the app.
  int _request = 0;

  /// The newest call whose answer is shown: an older answer that arrives
  /// later is dropped, but a newer request still running does not stop an
  /// answer from showing (changes coming faster than a round trip must not
  /// starve the panel).
  int _applied = 0;

  /// Calls up to this one belong to another tab or connection: their late
  /// answers and errors are dropped.
  int _floor = 0;

  bool get _connected =>
      widget.connection.status.value.state == LinkState.connected;

  @override
  void initState() {
    super.initState();
    widget.connection.status.addListener(_onStatus);
    _filter.addListener(_onFilter);
    unawaited(_refresh());
    _changes = widget.connection.changes.listen((_) {
      // Many changes in a burst: refresh once.
      _coalesce?.cancel();
      _coalesce = Timer(const Duration(milliseconds: 100), _refresh);
    });
  }

  @override
  void dispose() {
    widget.connection.status.removeListener(_onStatus);
    _coalesce?.cancel();
    unawaited(_changes?.cancel());
    _filter.dispose();
    _filterFocus.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  void _onFilter() => setState(() {});

  void _onStatus() {
    if (!mounted) return;
    setState(() {
      // Connected (again): the first refresh is on its way.
      if (_connected) _loading = true;
      if (!_connected) {
        // What was shown belongs to an app that is gone. Calls still on
        // their way to it are dropped too: their late answers or errors
        // must not show on the disconnected panel.
        _floor = _request;
        _storeList = StoreList.empty;
        _log = LogInfo.off;
        _queries = QueryList.none;
        _sync = SyncList.none;
        _openStores.clear();
        _error = null;
        _loading = false;
      }
    });
  }

  /// Runs [load] (a call to the app) and shows its result with [apply];
  /// a failure shows in the error bar, and the panel keeps working.
  /// A failed user [action] always shows; a failed refresh older than the
  /// answer already shown is dropped.
  Future<void> _call<T>(
    Future<T> Function() load,
    void Function(T value) apply, {
    bool action = false,
  }) async {
    if (!_connected) {
      setState(() => _loading = false);
      return;
    }
    final request = ++_request;
    try {
      final value = await load();
      // An answer older than the one shown, or from another tab or
      // connection, is dropped.
      if (!mounted || request <= _floor || request <= _applied) return;
      _applied = request;
      setState(() {
        apply(value);
        _error = null;
        _loading = false;
      });
    } catch (error) {
      // A failure shows unless it belongs to another tab or connection,
      // or is a refresh older than the answer already shown.
      if (!mounted || request <= _floor || (!action && request <= _applied)) return;
      setState(() {
        _error = describeError(error);
        // A newer call still on its way keeps the progress line.
        if (request == _request) _loading = false;
      });
    }
  }

  Future<void> _run(Future<LogInfo?> Function() action, {bool userAction = true}) => _call(
        () async => (await action(), await widget.connection.stores()),
        (value) {
          final (log, stores) = value;
          if (log != null) _log = log;
          _storeList = stores;
        },
        action: userAction,
      );

  Future<void> _refresh() => switch (_tab) {
        PanelTab.stores => _run(widget.connection.log, userAction: false),
        PanelTab.queries => _call(widget.connection.queries, (q) => _queries = q),
        PanelTab.sync => _call(widget.connection.syncQueues, (s) => _sync = s),
      };

  void _queryAction(QueryAction action, {int? query, int? cell}) => unawaited(
        _call(() => widget.connection.queryAction(action, query: query, cell: cell), (q) => _queries = q,
            action: true),
      );

  void _syncAction(SyncAction action, int queue) =>
      unawaited(_call(() => widget.connection.syncAction(action, queue), (s) => _sync = s, action: true));

  void _select(PanelTab tab) {
    if (tab == _tab) return;
    // Answers still on their way for the old tab must not show here.
    _floor = _request;
    setState(() {
      _tab = tab;
      _loading = _connected;
      _error = null;
    });
    unawaited(_refresh());
  }

  void _focusFilter() {
    _filterFocus.requestFocus();
    _filter.selection = TextSelection(baseOffset: 0, extentOffset: _filter.text.length);
  }

  /// The panel's own keys; keys typed into the filter stay there.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final keyboard = HardwareKeyboard.instance;
    final key = event.logicalKey;
    final command = keyboard.isControlPressed || keyboard.isMetaPressed;
    if (command && key == LogicalKeyboardKey.keyF) {
      _focusFilter();
      return KeyEventResult.handled;
    }
    if (_filterFocus.hasFocus) {
      if (key == LogicalKeyboardKey.escape) {
        if (_filter.text.isEmpty) {
          _filterFocus.unfocus();
        } else {
          _filter.clear();
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowDown || key == LogicalKeyboardKey.enter) {
        _filterFocus.nextFocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.slash && !command) {
      _focusFilter();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.escape && _filter.text.isNotEmpty) {
      _filter.clear();
      return KeyEventResult.handled;
    }
    if (keyboard.isAltPressed) {
      // The physical key too: Option+1 types `¡` on a Mac.
      const digits = [LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3];
      const physical = [PhysicalKeyboardKey.digit1, PhysicalKeyboardKey.digit2, PhysicalKeyboardKey.digit3];
      var index = digits.indexOf(key);
      if (index < 0) index = physical.indexOf(event.physicalKey);
      if (index >= 0) {
        _select(PanelTab.values[index]);
        return KeyEventResult.handled;
      }
    }
    final focused = FocusManager.instance.primaryFocus;
    if (key == LogicalKeyboardKey.arrowDown) {
      focused?.nextFocus();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp) {
      focused?.previousFocus();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final colors = LuciaTheme.of(context);
    final status = widget.connection.status.value;
    final connected = status.state == LinkState.connected;
    final entries = _log.entries;
    return Focus(
      focusNode: _panelFocus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Toolbar(
            log: _log,
            connected: connected,
            onEnable: () => _run(widget.connection.enable),
            onResume: () => _run(widget.connection.resume),
            onRefresh: _refresh,
          ),
          const Rule.horizontal(),
          Padding(
            padding: const EdgeInsets.only(left: 4, right: 12),
            child: Row(
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: TabStrip(
                      labels: [for (final tab in PanelTab.values) _tabLabel(tab)],
                      selected: _tab.index,
                      onSelect: (i) => _select(PanelTab.values[i]),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilterField(
                  controller: _filter,
                  focusNode: _filterFocus,
                  hint: switch (_tab) {
                    PanelTab.stores => 'Filter stores and changes  (/)',
                    PanelTab.queries => 'Filter queries, keys, status  (/)',
                    PanelTab.sync => 'Filter jobs  (/)',
                  },
                ),
              ],
            ),
          ),
          const Rule.horizontal(),
          if (status.state != LinkState.connected)
            MessageBar(
              message: status.message,
              background: colors.surfaceHigh,
              foreground: colors.onSurface,
            ),
          if (_error != null)
            MessageBar(
              key: const Key('error'),
              title: 'Something went wrong',
              message: _error!,
              background: colors.errorContainer,
              foreground: colors.onErrorContainer,
              onCopy: () => unawaited(Clipboard.setData(ClipboardData(text: _error!))),
              onDismiss: () => setState(() => _error = null),
            ),
          if (_loading) const ProgressLine(),
          Expanded(
            child: switch (_tab) {
              PanelTab.stores => _storesTab(),
              PanelTab.queries => QueriesView(
                  list: _queries,
                  filter: _filter.text,
                  enabled: connected,
                  now: widget.now,
                  onAction: _queryAction,
                ),
              PanelTab.sync => SyncView(
                  list: _sync,
                  filter: _filter.text,
                  enabled: connected,
                  onAction: _syncAction,
                ),
            },
          ),
          if (_tab == PanelTab.stores && entries.length > 1) ...[
            const Rule.horizontal(),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: TimelineSlider(
                key: const Key('timeline'),
                max: entries.length - 1,
                value: _log.position ?? entries.length - 1,
                label: (i) => '#${entries[i].seq}',
                onChanged: (i) => _run(() => widget.connection.jumpTo(i)),
              ),
            ),
          ],
        ],
      ),
    );
  }

  String _tabLabel(PanelTab tab) => switch (tab) {
        PanelTab.queries when _queries.available => '${tab.label} (${_queries.cellCount})',
        PanelTab.sync when _sync.available => '${tab.label} (${_sync.queues.fold(0, (n, q) => n + q.pending.length + q.failed.length)})',
        _ => tab.label,
      };

  Widget _storesTab() {
    final entries = _log.entries;
    final stores = _storeList.stores;
    final names = _StoreNames(stores);
    final filter = _filter.text.trim().toLowerCase();
    bool has(String text) => text.toLowerCase().contains(filter);
    final shownStores = filter.isEmpty
        ? stores
        : [
            for (final store in stores)
              if (has(names.ofStore(store)) || has(store.type) || has(show(store.state))) store,
          ];
    // Indexes into [entries], so a tap still jumps to the right change.
    final shownEntries = [
      for (var i = 0; i < entries.length; i++)
        if (filter.isEmpty ||
            has('${names.ofEntry(entries[i])}.${entries[i].method}') ||
            has('${show(entries[i].previous)} -> ${show(entries[i].next)}'))
          i,
    ];
    String count(int shown, int all) => filter.isEmpty ? '$all' : '$shown of $all';
    final noMatch = 'Nothing matches "${_filter.text.trim()}".';
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          flex: 2,
          child: PanelSection(
            title: 'Stores (${count(shownStores.length, stores.length)})',
            // Web apps: the VM service cannot list instances, so
            // only stores made since the panel connected are known.
            note: _storeList.complete ? null : 'made since DevTools connected',
            child: stores.isEmpty
                ? EmptyState(
                    'No live stores.',
                    hint: _connected
                        ? 'Stores show up here as the app makes them (debug and profile builds).'
                        : null,
                  )
                : shownStores.isEmpty
                    ? EmptyState(noMatch, hint: 'Press Esc to clear the filter.')
                    : FocusTraversalGroup(
                        child: ListView(
                          children: [
                            for (final store in shownStores) _storeRow(store, names),
                          ],
                        ),
                      ),
          ),
        ),
        const Rule.vertical(),
        Expanded(
          flex: 3,
          child: PanelSection(
            title: 'Changes (${count(shownEntries.length, entries.length)})',
            note: _log.dropped > 0
                ? '${_log.dropped} older dropped'
                    '${_log.limit != null ? ' (keeps ${_log.limit})' : ''}'
                : null,
            child: !_log.enabled
                ? EmptyState(
                    'Press "Record changes" to start the timeline.',
                    hint: _connected
                        ? 'Every change is then listed with the method that made it; '
                            'click one to see the app as it was then.'
                        : null,
                  )
                : entries.isEmpty
                    ? const EmptyState('No changes yet.', hint: 'Use the app: its changes appear here.')
                    : shownEntries.isEmpty
                        ? EmptyState(noMatch, hint: 'Press Esc to clear the filter.')
                        : FocusTraversalGroup(
                            child: ListView.builder(
                              itemCount: shownEntries.length,
                              itemBuilder: (context, row) {
                                final i = shownEntries[row];
                                final entry = entries[i];
                                return ListRow(
                                  key: ValueKey(entry.seq),
                                  selected: _log.position == i,
                                  leading: '#${entry.seq}',
                                  title: '${names.ofEntry(entry)}.${entry.method}',
                                  subtitle: '${show(entry.previous)} -> ${show(entry.next)}',
                                  subtitleLines: 2,
                                  trailing: _time(entry.time),
                                  onTap: () => _run(() => widget.connection.jumpTo(i)),
                                );
                              },
                            ),
                          ),
          ),
        ),
      ],
    );
  }

  Widget _storeRow(StoreInfo store, _StoreNames names) {
    final open = _openStores.contains(store.id);
    final colors = LuciaTheme.of(context);
    final state = show(store.state);
    final name = names.ofStore(store);
    return ListRow(
      key: ValueKey(store.id),
      title: name,
      subtitle: open ? '' : state,
      subtitleLines: 3,
      selected: open,
      semanticLabel: name,
      onTap: () => setState(() => open ? _openStores.remove(store.id) : _openStores.add(store.id)),
      details: !open
          ? null
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  [
                    if (store.label != null) store.type,
                    'store #${store.id.toRadixString(16)}',
                  ].join(' · '),
                  style: TextStyle(color: colors.onSurfaceVariant, fontSize: LuciaText.small),
                ),
                const SizedBox(height: 2),
                Text(
                  _pretty(store.state),
                  maxLines: 40,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: colors.onSurface, fontSize: LuciaText.small, fontFamily: 'monospace'),
                ),
              ],
            ),
    );
  }
}

/// [value] printed in full: JSON indented, text as it is.
String _pretty(Object? value) {
  if (value is String) return value;
  try {
    return const JsonEncoder.withIndent('  ').convert(value);
  } catch (_) {
    return show(value);
  }
}

/// Store names as shown: the app's label if it gave one; the type, plus
/// the store's id when several live stores share that type (two
/// `Cell<int>`s).
class _StoreNames {
  _StoreNames(List<StoreInfo> stores)
      : _byId = {for (final s in stores) s.id: s},
        _shared = _sharedTypes(stores);

  final Map<int, StoreInfo> _byId;
  final Set<String> _shared;

  static Set<String> _sharedTypes(List<StoreInfo> stores) {
    final seen = <String>{};
    final shared = <String>{};
    for (final s in stores) {
      if (!seen.add(s.type)) shared.add(s.type);
    }
    return shared;
  }

  static String _id(int id) => '#${id.toRadixString(16)}';

  String ofStore(StoreInfo store) =>
      store.label ?? (_shared.contains(store.type) ? '${store.type} ${_id(store.id)}' : store.type);

  String ofEntry(Entry entry) {
    final store = _byId[entry.storeId];
    if (store?.label case final label?) return label;
    return _shared.contains(entry.store) ? '${entry.store} ${_id(entry.storeId)}' : entry.store;
  }
}

String _time(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:'
    '${t.second.toString().padLeft(2, '0')}.${t.millisecond.toString().padLeft(3, '0')}';

class _Toolbar extends StatelessWidget {
  const _Toolbar({
    required this.log,
    required this.connected,
    required this.onEnable,
    required this.onResume,
    required this.onRefresh,
  });

  final LogInfo log;
  final bool connected;
  final VoidCallback onEnable;
  final VoidCallback onResume;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final position = log.position;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
      child: Row(
        children: [
          const Text(
            'Lucia',
            style: TextStyle(fontSize: LuciaText.title, fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 16),
          if (connected && !log.enabled)
            FilledTextButton(label: 'Record changes', onPressed: onEnable),
          if (log.traveling && position != null && position < log.entries.length) ...[
            Flexible(
              child: Text(
                'Viewing change #${log.entries[position].seq}: the app is paused',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            FilledTextButton(label: 'Back to live', onPressed: onResume),
          ],
          const Spacer(),
          IconButton(
            key: const Key('refresh'),
            hint: 'Refresh',
            glyph: Glyph.refresh,
            onPressed: connected ? onRefresh : null,
          ),
        ],
      ),
    );
  }
}
