part of '../core.dart';

/// True while a [TransitionLog] shows a past point: stores ignore changes.
bool _traveling = false;

/// Records transitions of every store, for inspection, JSON export and
/// time travel (FR-32). Opt in with `Lucia.log = TransitionLog();`.
///
/// ```dart
/// Lucia.log = TransitionLog(limit: 500);
/// // ... use the app ...
/// Lucia.log!.jumpTo(3); // every store shows its state after change 3
/// Lucia.log!.resume();  // back to the live states
/// ```
///
/// While traveling, the app is frozen at that point: stores ignore changes,
/// including results of tasks that finish meanwhile. Time travel is a debug
/// tool and throws in release builds.
final class TransitionLog {
  /// Creates a log keeping the latest [limit] transitions.
  TransitionLog({this.limit = 500}) {
    if (limit < 1) throw ArgumentError.value(limit, 'limit', 'must be >= 1');
  }

  /// Rebuilds a log from [toJson] output (a session exported elsewhere),
  /// so it can be inspected and replayed with [jumpTo]. Each entry is
  /// matched to one of [stores] by its `label`, else by its type name.
  /// Values go through `fromJson` for `Persist` stores and are used as they
  /// are otherwise; entries whose store is not given or whose values are
  /// not states of that store (exported as text) are skipped.
  ///
  /// ```dart
  /// final log = TransitionLog.fromJson(jsonDecode(saved), stores: [cart, count]);
  /// Lucia.log = log;
  /// log.jumpTo(3);
  /// ```
  factory TransitionLog.fromJson(
    List<Object?> json, {
    required Iterable<Readable<Object?>> stores,
    int limit = 500,
  }) => _importLog(json, stores, limit);

  /// How many transitions are kept; older ones are dropped.
  final int limit;

  final List<Transition<Object?>> _entries = [];
  final List<void Function()> _listeners = [];
  int _dropped = 0;
  int? _position;
  Map<_StoreCore<Object?>, Object?>? _live;

  /// The kept transitions, oldest first.
  List<Transition<Object?>> get entries => List.unmodifiable(_entries);

  /// How many transitions are kept.
  int get length => _entries.length;

  /// How many transitions were dropped because of [limit]. The sequence
  /// number of `entries[i]` is `dropped + i`.
  int get dropped => _dropped;

  /// The entry index shown while traveling, or null when live.
  int? get position => _position;

  /// Whether a past point is shown ([jumpTo] was called, [resume] not yet).
  bool get isTraveling => _position != null;

  /// Calls [listener] after every recorded transition, jump and resume.
  void addListener(void Function() listener) => _listeners.add(listener);

  /// Stops calling [listener].
  void removeListener(void Function() listener) => _listeners.remove(listener);

  /// Forgets all kept transitions. Not allowed while traveling.
  void clear() {
    if (isTraveling) throw StateError('Call resume() before clear().');
    _dropped += _entries.length;
    _entries.clear();
    _changed();
  }

  /// The kept transitions as JSON-ready maps: `seq`, `store`, `method`,
  /// `data` (only for actions, FR-71), `previous`, `next` (via the store's `toJson` for `Persist` stores, the
  /// value itself when JSON-encodable, otherwise its `toString()`) and `time`
  /// (ISO 8601). Entries of a `PersistedAsyncStore` also carry
  /// `previousAsync` and `nextAsync`: the kind of each state (`data`,
  /// `loading`, `error`, or `text` when it was exported as text), so
  /// [TransitionLog.fromJson] rebuilds those states.
  List<Map<String, Object?>> toJson() => [
    for (var i = 0; i < _entries.length; i++) _entryJson(i),
  ];

  Map<String, Object?> _entryJson(int i) {
    final entry = _entries[i];
    return {
      'seq': _dropped + i,
      'store': luciaShownType(entry.store).toString(),
      if (_labelOf(entry.store) case final label?) 'label': label,
      'method': entry.method,
      if (entry.data != null)
        'data': _jsonValue(entry.store, entry.data, plain: true),
      'previous': _jsonValue(entry.store, entry.previous),
      'next': _jsonValue(entry.store, entry.next),
      if (entry.store case final PersistedAsyncStore<Object?> store) ...{
        'previousAsync': _asyncKind(store, entry.previous),
        'nextAsync': _asyncKind(store, entry.next),
      },
      'time': entry.time.toIso8601String(),
    };
  }

  /// Shows every logged store as it was right after `entries[index]`.
  /// Stores whose first logged change comes later show the state before
  /// that change. Stores ignore changes until [resume].
  void jumpTo(int index) {
    if (const bool.fromEnvironment('dart.vm.product')) {
      throw StateError('Time travel is a debug tool: not in release builds.');
    }
    RangeError.checkValidIndex(index, _entries, 'index');
    _live ??= {
      for (final entry in _entries)
        if (entry.store case final _StoreCore<Object?> store)
          store: store._saved,
    };
    final target = <_StoreCore<Object?>, Object?>{};
    for (var i = _entries.length - 1; i > index; i--) {
      final entry = _entries[i];
      if (entry.store case final _StoreCore<Object?> store) {
        target[store] = entry.previous; // the earliest later change wins
      }
    }
    for (var i = 0; i <= index; i++) {
      final entry = _entries[i];
      if (entry.store case final _StoreCore<Object?> store) {
        target[store] = entry.next;
      }
    }
    _position = index;
    _apply(target);
  }

  /// Leaves time travel: every store shows its live state again and
  /// accepts changes.
  void resume() {
    final live = _live;
    if (live == null) return;
    _live = null;
    _position = null;
    _apply(live);
  }

  void _apply(Map<_StoreCore<Object?>, Object?> states) {
    _traveling = false;
    _refreshSlowSet();
    batch(() {
      states.forEach((store, value) => store._travelTo(value));
    });
    _traveling = _position != null;
    _refreshSlowSet();
    _changed();
  }

  void _record(Transition<Object?> transition) {
    _entries.add(transition);
    if (_entries.length > limit) {
      _entries.removeAt(0);
      _dropped++;
    }
    _changed();
  }

  void _changed() {
    for (final listener in List.of(_listeners)) {
      try {
        listener();
      } catch (error, stackTrace) {
        Zone.current.handleUncaughtError(error, stackTrace);
      }
    }
  }
}

/// The kind of a [PersistedAsyncStore] state for export (see
/// `PersistedAsyncStore._logState`), its data and error text redacted
/// like values with [Lucia.redact] set.
Map<String, Object?> _asyncKind(
  PersistedAsyncStore<Object?> store,
  Object? value,
) {
  final kind = store._logState(value);
  final redact = Lucia.redact;
  if (redact == null) return kind;
  return {
    for (final e in kind.entries)
      e.key: e.key == 'previousData' || e.key == 'error'
          ? _redactValue(e.value, redact)
          : e.value,
  };
}

/// [value] as JSON for export and DevTools; with [Lucia.redact] set,
/// every string in it is redacted (the store keeps its real state).
Object? _jsonValue(
  Readable<Object?> store,
  Object? value, {
  bool plain = false,
}) {
  Object? json;
  try {
    json = store is Persist && !plain ? store.toJson(value) : value;
    jsonEncode(json);
  } catch (_) {
    json = value.toString();
  }
  final redact = Lucia.redact;
  return redact == null ? json : _redactValue(json, redact);
}
