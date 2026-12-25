import 'dart:async';
import 'dart:collection';
import 'dart:convert' show jsonEncode;

import 'package:flutter/services.dart' show Clipboard, ClipboardData;
import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';

const bool _isRelease = bool.fromEnvironment('dart.vm.product');

/// One line in a [LuciaLogBuffer]: a log record, or a store change that the
/// log did not write (its level was above `trace`).
final class LogViewEntry {
  /// An entry for a written log line.
  LogViewEntry.record(LogRecord this.record) : transition = null;

  /// An entry for a store change.
  LogViewEntry.transition(Transition<Object?> this.transition) : record = null;

  /// The log line, or null for a store change.
  final LogRecord? record;

  /// The store change, or null for a log line.
  final Transition<Object?>? transition;

  /// The line's level; store changes are `trace`.
  LogLevel get level => record?.level ?? LogLevel.trace;

  /// The line's tag; for a store change, the store's type.
  String? get tag {
    final r = record;
    return r != null ? r.tag : transition!.store.runtimeType.toString();
  }

  /// When it happened.
  DateTime get time => record?.time ?? transition!.time;

  String? _text;

  /// The entry as one line of text (redacted by `Lucia.redact`), built once.
  String get text => _text ??= _format();

  /// The entry as a JSON-ready map: a log line's [LogRecord.toJson], or
  /// `time`, `level`, `tag` and the (redacted) `message` of a store change.
  Map<String, Object?> toJson() =>
      record?.toJson() ??
      {
        'time': time.toIso8601String(),
        'level': level.name,
        'tag': tag,
        'message': text.substring(text.indexOf('] ') + 2),
      };

  String _format() {
    final r = record;
    if (r != null) return '$r';
    final change = transition!;
    final iso = time.toIso8601String();
    final clock = iso.substring(iso.indexOf('T') + 1, iso.indexOf('T') + 13);
    final data = change.data == null ? '' : '(${change.data})';
    final body = '${change.method}$data: ${change.previous} -> ${change.next}';
    final redact = Lucia.redact;
    return '$clock TRACE [$tag] ${redact == null ? body : redact(body)}';
  }
}

/// Keeps the last [limit] log lines and store changes for [LuciaLogView]
/// (FR-46). It is a [LogSink] on `Lucia.logger` and an observer added with
/// `Lucia.addObserver`; it costs nothing until [attach] is called.
///
/// A store change appears once: as its `trace` line when the log writes
/// one, otherwise as the change itself (when [transitions] is on).
class LuciaLogBuffer extends LogSink with ChangeNotifier {
  /// Creates a buffer keeping the last [limit] entries.
  LuciaLogBuffer({this.limit = 1000, this.transitions = true}) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit', 'must be >= 1');
  }

  /// The most entries kept; older ones are dropped.
  final int limit;

  /// Whether store changes the log did not write are kept.
  final bool transitions;

  final ListQueue<LogViewEntry> _entries = ListQueue();

  /// Entries ever added, evicted ones included: a paused view counts the
  /// lines it missed from this, as the length stops growing at [limit].
  int _added = 0;
  late final _Observer _observer = _Observer(this);
  Logger? _logger;
  bool _notifyScheduled = false;
  bool _disposed = false;

  /// The kept entries, oldest first.
  List<LogViewEntry> get entries => List.unmodifiable(_entries);

  /// Whether the buffer is collecting.
  bool get isAttached => _logger != null;

  /// Starts collecting from the current `Lucia.logger` and store changes.
  /// Calling it again after `Lucia.logger` was replaced moves the buffer to
  /// the new logger.
  void attach() {
    final logger = Lucia.logger;
    if (identical(logger, _logger)) return;
    _logger?.sinks.remove(this);
    if (_logger == null && transitions) Lucia.addObserver(_observer);
    _logger = logger..sinks.add(this);
  }

  /// Stops collecting; the kept entries stay.
  void detach() {
    final logger = _logger;
    if (logger == null) return;
    logger.sinks.remove(this);
    if (transitions) Lucia.removeObserver(_observer);
    _logger = null;
  }

  /// Forgets every entry.
  void clear() {
    _entries.clear();
    _changed();
  }

  /// The [entries] that pass [level], [tag] and [search] (case-insensitive).
  List<LogViewEntry> filtered({
    LogLevel level = LogLevel.trace,
    String? tag,
    String search = '',
  }) {
    final needle = search.toLowerCase();
    return [
      for (final e in _entries)
        if (e.level.index >= level.index &&
            (tag == null || e.tag == tag) &&
            (needle.isEmpty || e.text.toLowerCase().contains(needle)))
          e,
    ];
  }

  /// Every tag seen, sorted.
  List<String> get tags => {
    for (final e in _entries)
      if (e.tag case final String tag) tag,
  }.toList()..sort();

  @override
  void write(LogRecord record) => _add(LogViewEntry.record(record));

  void _addTransition(Transition<Object?> transition) {
    // When the log writes the change as a trace line, that line is shown.
    if ((_logger ?? Lucia.logger).enabled(LogLevel.trace)) return;
    _add(LogViewEntry.transition(transition));
  }

  void _add(LogViewEntry entry) {
    _entries.addLast(entry);
    _added++;
    if (_entries.length > limit) _entries.removeFirst();
    _changed();
  }

  /// Listeners hear about a burst of lines once, after the burst: a line
  /// logged during a build never triggers a rebuild in that build.
  void _changed() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (!_disposed) notifyListeners();
    });
  }

  @override
  void dispose() {
    detach();
    _disposed = true;
    super.dispose();
  }
}

final class _Observer extends LuciaObserver {
  _Observer(this.buffer);
  final LuciaLogBuffer buffer;

  @override
  void onTransition(Transition<Object?> transition) =>
      buffer._addTransition(transition);
}

/// Colours of the log view.
@immutable
class LuciaLogViewTheme {
  /// Creates a theme; the defaults are a dark console.
  const LuciaLogViewTheme({
    this.background = const Color(0xF0101418),
    this.bar = const Color(0xFF1C232B),
    this.text = const Color(0xFFE6EDF3),
    this.muted = const Color(0xFF8B949E),
    this.accent = const Color(0xFF58A6FF),
    this.fontSize = 12,
    this.levels = const {
      LogLevel.trace: Color(0xFF8B949E),
      LogLevel.debug: Color(0xFF56D4DD),
      LogLevel.info: Color(0xFF7EE787),
      LogLevel.warn: Color(0xFFE3B341),
      LogLevel.error: Color(0xFFFF7B72),
      LogLevel.fatal: Color(0xFFD2A8FF),
    },
  });

  /// Panel background.
  final Color background;

  /// Tool bar background.
  final Color bar;

  /// Normal text.
  final Color text;

  /// Secondary text.
  final Color muted;

  /// Selected controls.
  final Color accent;

  /// Text size of the lines.
  final double fontSize;

  /// Line colour per level.
  final Map<LogLevel, Color> levels;
}

/// A live list of log lines and store changes, for QA and debugging on a
/// device (FR-46). Widgets only: works in any app, Material or not.
///
/// Filter by lowest level (each level shows how many lines it has), by tag
/// (a store's type, `net`, `analytics`, ...) and by text; pause to read
/// while the app keeps logging; show the newest line first; tap a line to
/// copy it; share or copy the lines shown (long-press Share for JSON).
/// Lines are already redacted by `Lucia.redact`.
///
/// ```dart
/// final buffer = LuciaLogBuffer()..attach();
/// LuciaLogView(buffer: buffer);
/// ```
class LuciaLogView extends StatefulWidget {
  /// Shows [buffer]. [onShare] receives the shown lines as text; without
  /// it, the share button copies them to the clipboard.
  const LuciaLogView({
    required this.buffer,
    super.key,
    this.onShare,
    this.onClose,
    this.initialLevel = LogLevel.trace,
    this.theme = const LuciaLogViewTheme(),
  });

  /// Where the lines come from.
  final LuciaLogBuffer buffer;

  /// Receives the shown lines, one per line (a JSON array of
  /// [LogViewEntry.toJson] maps when Share is long-pressed). Null: copy to
  /// the clipboard.
  final void Function(String text)? onShare;

  /// Shows a close button that calls it.
  final VoidCallback? onClose;

  /// The lowest level shown at first.
  final LogLevel initialLevel;

  /// Colours.
  final LuciaLogViewTheme theme;

  @override
  State<LuciaLogView> createState() => _LuciaLogViewState();
}

class _LuciaLogViewState extends State<LuciaLogView> {
  late LogLevel _level = widget.initialLevel;
  String? _tag;
  final _search = TextEditingController();
  final _searchFocus = FocusNode(debugLabel: 'LuciaLogView search');
  final _scroll = ScrollController();
  bool _paused = false;
  List<LogViewEntry> _shown = const [];
  int _total = 0;
  int _missed = 0;
  bool _stickToEnd = true;
  bool _newestFirst = false;
  List<int> _perLevel = List.filled(LogLevel.values.length, 0);
  int? _copied;

  @override
  void initState() {
    super.initState();
    widget.buffer.addListener(_onBuffer);
    _search.addListener(_refilter);
    _scroll.addListener(_onScroll);
    _refilter();
  }

  @override
  void didUpdateWidget(LuciaLogView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.buffer, widget.buffer)) {
      oldWidget.buffer.removeListener(_onBuffer);
      widget.buffer.addListener(_onBuffer);
      _refilter();
    }
  }

  @override
  void dispose() {
    widget.buffer.removeListener(_onBuffer);
    _search.dispose();
    _searchFocus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    _stickToEnd = position.pixels >= position.maxScrollExtent - 8;
  }

  void _onBuffer() {
    if (!mounted) return;
    if (_paused) {
      setState(() => _missed = widget.buffer._added - _total);
      return;
    }
    _refilter();
  }

  void _refilter() {
    if (!mounted) return;
    setState(() {
      _shown = widget.buffer.filtered(
        level: _level,
        tag: _tag,
        search: _search.text,
      );
      _total = widget.buffer._added;
      _missed = 0;
      _copied = null;
      _perLevel = List.filled(LogLevel.values.length, 0);
      for (final e in widget.buffer._entries) {
        _perLevel[e.level.index]++;
      }
    });
    if (_stickToEnd && !_newestFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.jumpTo(_scroll.position.maxScrollExtent);
        }
      });
    }
  }

  void _togglePause() {
    _paused = !_paused;
    if (_paused) {
      setState(() {});
    } else {
      _refilter();
    }
  }

  Future<void> _share({bool json = false}) async {
    final text = json
        ? jsonEncode([for (final e in _shown) e.toJson()])
        : _shown.map((e) => e.text).join('\n');
    final share = widget.onShare;
    if (share != null) {
      share(text);
    } else {
      await Clipboard.setData(ClipboardData(text: text));
    }
  }

  Future<void> _copyLine(int index) async {
    setState(() => _copied = index);
    await Clipboard.setData(ClipboardData(text: _shown[index].text));
  }

  @override
  Widget build(BuildContext context) {
    final theme = widget.theme;
    final small = TextStyle(color: theme.text, fontSize: theme.fontSize);
    Widget content = ColoredBox(
      color: theme.background,
      child: DefaultTextStyle(
        style: small,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _bar(theme, small),
              _levels(theme, small),
              _tags(theme, small),
              Expanded(child: _list(theme)),
            ],
          ),
        ),
      ),
    );
    if (Directionality.maybeOf(context) == null) {
      content = Directionality(
        textDirection: TextDirection.ltr,
        child: content,
      );
    }
    if (MediaQuery.maybeOf(context) == null) {
      content = MediaQuery.fromView(view: View.of(context), child: content);
    }
    return content;
  }

  Widget _button(
    String label,
    VoidCallback onTap,
    LuciaLogViewTheme theme, {
    bool selected = false,
    Color? color,
    String? semantics,
    String? text,
    VoidCallback? onLongPress,
  }) => Semantics(
    button: true,
    selected: selected,
    label: semantics ?? label,
    excludeSemantics: true,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        key: ValueKey('lucia-log-$label'),
        margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? theme.accent.withValues(alpha: 0.25) : null,
          border: Border.all(color: selected ? theme.accent : theme.muted),
          borderRadius: BorderRadius.circular(4),
        ),
        child: Text(
          text ?? label,
          style: TextStyle(
            color: color ?? (selected ? theme.accent : theme.text),
            fontSize: theme.fontSize,
          ),
        ),
      ),
    ),
  );

  Widget _bar(LuciaLogViewTheme theme, TextStyle small) => ColoredBox(
    color: theme.bar,
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Expanded(
            child: Container(
              margin: const EdgeInsets.symmetric(vertical: 4),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: BoxDecoration(
                border: Border.all(color: theme.muted),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Stack(
                children: [
                  if (_search.text.isEmpty)
                    IgnorePointer(
                      child: Text(
                        'Search',
                        style: small.copyWith(color: theme.muted),
                      ),
                    ),
                  EditableText(
                    key: const ValueKey('lucia-log-search'),
                    controller: _search,
                    focusNode: _searchFocus,
                    style: small,
                    cursorColor: theme.accent,
                    backgroundCursorColor: theme.muted,
                  ),
                ],
              ),
            ),
          ),
          _button(
            _paused ? (_missed > 0 ? 'Resume +$_missed' : 'Resume') : 'Pause',
            _togglePause,
            theme,
            selected: _paused,
            semantics: _paused ? 'Resume' : 'Pause',
          ),
          _button(
            'Newest',
            () {
              _newestFirst = !_newestFirst;
              _stickToEnd = !_newestFirst;
              _refilter();
            },
            theme,
            selected: _newestFirst,
            semantics: 'Newest first',
          ),
          _button('Clear', widget.buffer.clear, theme),
          _button(
            'Share',
            _share,
            theme,
            onLongPress: () => _share(json: true),
          ),
          if (widget.onClose != null) _button('Close', widget.onClose!, theme),
        ],
      ),
    ),
  );

  static const _levelNames = ['T', 'D', 'I', 'W', 'E', 'F'];

  Widget _levels(LuciaLogViewTheme theme, TextStyle small) =>
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 4),
        child: Row(
          children: [
            for (final level in LogLevel.values.take(_levelNames.length))
              _button(
                _levelNames[level.index],
                () {
                  _level = level;
                  _refilter();
                },
                theme,
                selected: _level == level,
                color: theme.levels[level],
                semantics: '${level.name} and up, ${_perLevel[level.index]}',
                text: _perLevel[level.index] == 0
                    ? _levelNames[level.index]
                    : '${_levelNames[level.index]} ${_perLevel[level.index]}',
              ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                _copied != null
                    ? 'Copied'
                    : '${_shown.length} of ${widget.buffer._entries.length}',
                style: small.copyWith(color: theme.muted),
              ),
            ),
          ],
        ),
      );

  Widget _tags(LuciaLogViewTheme theme, TextStyle small) {
    final tags = widget.buffer.tags;
    if (tags.isEmpty) return const SizedBox.shrink();
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        children: [
          _button(
            'All',
            () {
              _tag = null;
              _refilter();
            },
            theme,
            selected: _tag == null,
          ),
          for (final tag in tags)
            _button(
              tag,
              () {
                _tag = _tag == tag ? null : tag;
                _refilter();
              },
              theme,
              selected: _tag == tag,
            ),
        ],
      ),
    );
  }

  Widget _list(LuciaLogViewTheme theme) {
    if (_shown.isEmpty) {
      return Center(
        child: Text('No lines', style: TextStyle(color: theme.muted)),
      );
    }
    return ListView.builder(
      key: const ValueKey('lucia-log-list'),
      controller: _scroll,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      itemCount: _shown.length,
      itemBuilder: (context, i) {
        final index = _newestFirst ? _shown.length - 1 - i : i;
        final entry = _shown[index];
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => _copyLine(index),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Text(
              entry.text,
              semanticsLabel: '${entry.text}. Tap to copy.',
              style: TextStyle(
                color: theme.levels[entry.level] ?? theme.text,
                fontSize: theme.fontSize,
                backgroundColor: _copied == index
                    ? theme.accent.withValues(alpha: 0.25)
                    : null,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Puts a small `LOG` button over [child] that opens a [LuciaLogView]
/// (FR-46). Shown in debug and profile builds by default, never in release
/// builds unless [enabled] says so. When disabled it returns [child] and
/// creates nothing: no buffer, no sink, no observer.
///
/// ```dart
/// MaterialApp(builder: (context, child) => LuciaLogOverlay(child: child!));
/// ```
class LuciaLogOverlay extends StatefulWidget {
  /// Wraps [child].
  const LuciaLogOverlay({
    required this.child,
    super.key,
    this.enabled = !_isRelease,
    this.limit = 1000,
    this.onShare,
    this.alignment = AlignmentDirectional.bottomEnd,
    this.theme = const LuciaLogViewTheme(),
  });

  /// The app.
  final Widget child;

  /// Whether the button and the buffer exist. Default: not in release.
  final bool enabled;

  /// How many entries the buffer keeps.
  final int limit;

  /// Receives the shown lines; null copies them to the clipboard.
  final void Function(String text)? onShare;

  /// Where the button sits.
  final AlignmentGeometry alignment;

  /// Colours.
  final LuciaLogViewTheme theme;

  @override
  State<LuciaLogOverlay> createState() => _LuciaLogOverlayState();
}

class _LuciaLogOverlayState extends State<LuciaLogOverlay> {
  LuciaLogBuffer? _buffer;
  bool _open = false;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(LuciaLogOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.limit != widget.limit) {
      _buffer?.dispose();
      _buffer = null;
    }
    _sync();
  }

  void _sync() {
    if (widget.enabled) {
      _buffer ??= LuciaLogBuffer(limit: widget.limit);
      _buffer!.attach();
    } else {
      _buffer?.dispose();
      _buffer = null;
      _open = false;
    }
  }

  @override
  void dispose() {
    _buffer?.dispose();
    super.dispose();
  }

  void _toggle() {
    _buffer?.attach(); // follows a Lucia.logger replaced since
    setState(() => _open = !_open);
  }

  @override
  Widget build(BuildContext context) {
    final buffer = _buffer;
    if (!widget.enabled || buffer == null) return widget.child;
    Widget overlay = Stack(
      children: [
        widget.child,
        if (_open)
          Positioned.fill(
            child: LuciaLogView(
              buffer: buffer,
              onShare: widget.onShare,
              onClose: _toggle,
              theme: widget.theme,
            ),
          )
        else
          Positioned.fill(
            child: SafeArea(
              child: Align(
                alignment: widget.alignment,
                child: Semantics(
                  button: true,
                  label: 'Open Lucia log',
                  excludeSemantics: true,
                  child: GestureDetector(
                    key: const ValueKey('lucia-log-open'),
                    onTap: _toggle,
                    child: Container(
                      margin: const EdgeInsets.all(12),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: widget.theme.bar.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Text(
                        'LOG',
                        style: TextStyle(
                          color: widget.theme.accent,
                          fontSize: 11,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    if (Directionality.maybeOf(context) == null) {
      overlay = Directionality(
        textDirection: TextDirection.ltr,
        child: overlay,
      );
    }
    if (MediaQuery.maybeOf(context) == null) {
      overlay = MediaQuery.fromView(view: View.of(context), child: overlay);
    }
    return overlay;
  }
}
