/// Data shown by the panel, parsed from what `package:lucia` reports: the
/// stores JSON (from `_StoreCore.devToolsStores` or `ext.lucia.track`) and
/// the `ext.lucia.*` log extensions.
library;

/// The live stores of the app.
class StoreList {
  const StoreList(this.stores, {this.complete = true});

  factory StoreList.fromJson(Map<String, Object?> json, {bool complete = true}) =>
      StoreList(
        [
          for (final s in json['stores'] as List<Object?>? ?? const [])
            StoreInfo.fromJson((s! as Map).cast<String, Object?>()),
        ],
        complete: complete,
      );

  static const empty = StoreList([]);

  final List<StoreInfo> stores;

  /// False when the app's VM service cannot list objects (web apps): then
  /// [stores] holds only the stores made since the panel connected.
  final bool complete;
}

class StoreInfo {
  const StoreInfo({
    required this.id,
    required this.type,
    required this.state,
    this.label,
  });

  factory StoreInfo.fromJson(Map<String, Object?> json) => StoreInfo(
        id: (json['id']! as num).toInt(),
        type: json['type']! as String,
        state: json['state'],
        label: json['label'] as String?,
      );

  final int id;
  final String type;
  final Object? state;

  /// The store's `label`, when the app gave it one.
  final String? label;
}

class Entry {
  const Entry({
    required this.seq,
    required this.storeId,
    required this.store,
    required this.method,
    required this.previous,
    required this.next,
    required this.time,
  });

  factory Entry.fromJson(Map<String, Object?> json) => Entry(
        seq: (json['seq']! as num).toInt(),
        storeId: (json['storeId']! as num).toInt(),
        store: json['store']! as String,
        method: json['method']! as String,
        previous: json['previous'],
        next: json['next'],
        time: DateTime.parse(json['time']! as String),
      );

  final int seq;
  final int storeId;
  final String store;
  final String method;
  final Object? previous;
  final Object? next;
  final DateTime time;
}

class LogInfo {
  const LogInfo({
    required this.enabled,
    this.traveling = false,
    this.position,
    this.entries = const [],
    this.dropped = 0,
    this.limit,
  });

  factory LogInfo.fromJson(Map<String, Object?> json) => LogInfo(
        enabled: json['enabled']! as bool,
        traveling: json['traveling'] as bool? ?? false,
        position: (json['position'] as num?)?.toInt(),
        dropped: (json['dropped'] as num?)?.toInt() ?? 0,
        limit: (json['limit'] as num?)?.toInt(),
        entries: [
          for (final e in json['entries'] as List<Object?>? ?? const [])
            Entry.fromJson((e! as Map).cast<String, Object?>()),
        ],
      );

  static const off = LogInfo(enabled: false);

  final bool enabled;
  final bool traveling;
  final int? position;
  final List<Entry> entries;

  /// Older changes the log no longer holds (it keeps the last [limit]).
  final int dropped;
  final int? limit;
}

int? _int(Object? value) => (value as num?)?.toInt();

/// The app's live `CachedQuery` objects, from `ext.lucia.queries`.
class QueryList {
  const QueryList(this.queries, {this.available = true, this.receivedAt});

  factory QueryList.fromJson(Map<String, Object?> json, {DateTime? receivedAt}) => QueryList(
        [
          for (final q in json['queries'] as List<Object?>? ?? const [])
            QueryInfo.fromJson((q! as Map).cast<String, Object?>()),
        ],
        receivedAt: receivedAt ?? DateTime.now(),
      );

  /// The app made no `CachedQuery` yet (its extensions are registered by
  /// the first one), or its Lucia predates queries.
  static const none = QueryList([], available: false);

  final List<QueryInfo> queries;
  final bool available;

  /// When the app answered: data ages count on from here.
  final DateTime? receivedAt;

  int get cellCount => queries.fold(0, (n, q) => n + q.cells.length);
}

/// One `CachedQuery`: its options and cached keys.
class QueryInfo {
  const QueryInfo({
    required this.id,
    required this.type,
    required this.cells,
    this.label,
    this.staleAfterMs,
    this.keepForMs,
    this.refetchEveryMs,
  });

  factory QueryInfo.fromJson(Map<String, Object?> json) => QueryInfo(
        id: _int(json['id'])!,
        type: json['type'] as String? ?? 'CachedQuery',
        label: json['label'] as String?,
        staleAfterMs: _int(json['staleAfterMs']),
        keepForMs: _int(json['keepForMs']),
        refetchEveryMs: _int(json['refetchEveryMs']),
        cells: [
          for (final c in json['cells'] as List<Object?>? ?? const [])
            QueryCellInfo.fromJson((c! as Map).cast<String, Object?>()),
        ],
      );

  final int id;
  final String type;
  final String? label;

  /// Null: never stale (only invalidate and refetch fetch again).
  final int? staleAfterMs;

  /// Null: cells nobody follows are kept until removed.
  final int? keepForMs;

  /// Null: no polling.
  final int? refetchEveryMs;
  final List<QueryCellInfo> cells;

  String get name => label ?? type;
}

/// Where a cached key stands.
enum QueryStatus {
  fresh,
  stale,
  fetching,
  error;

  static QueryStatus parse(Object? text) =>
      values.where((s) => s.name == text).firstOrNull ?? QueryStatus.stale;
}

/// One cached key of a query (a `QueryCell`).
class QueryCellInfo {
  const QueryCellInfo({
    required this.id,
    required this.key,
    required this.status,
    this.hasData = false,
    this.data,
    this.error,
    this.ageMs,
    this.listeners = 0,
    this.lastFetchMs,
    this.fetchingMs,
    this.fetches = 0,
    this.failures = 0,
  });

  factory QueryCellInfo.fromJson(Map<String, Object?> json) => QueryCellInfo(
        id: _int(json['id'])!,
        key: json['key'] as String? ?? '',
        status: QueryStatus.parse(json['status']),
        hasData: json['hasData'] as bool? ?? false,
        data: json['data'] as String?,
        error: json['error'] as String?,
        ageMs: _int(json['ageMs']),
        listeners: _int(json['listeners']) ?? 0,
        lastFetchMs: (json['lastFetchMs'] as num?)?.toDouble(),
        fetchingMs: _int(json['fetchingMs']),
        fetches: _int(json['fetches']) ?? 0,
        failures: _int(json['failures']) ?? 0,
      );

  /// The cell's store id (the one the store list and the log use).
  final int id;
  final String key;
  final QueryStatus status;
  final bool hasData;

  /// The data as text (JSON when it encodes).
  final String? data;
  final String? error;

  /// How old the data was when the app answered, or null (no data yet).
  final int? ageMs;

  /// Widgets, effects and listeners following the key.
  final int listeners;
  final double? lastFetchMs;

  /// How long the running fetch had run when the app answered.
  final int? fetchingMs;
  final int fetches;
  final int failures;
}

/// What a query action does.
enum QueryAction {
  refetch,
  invalidate,
  remove,

  /// Every query: fetch again each stale key that is followed.
  refetchStale,
}

/// The app's live `SyncQueue` objects, from `ext.lucia.syncQueues`.
class SyncList {
  const SyncList(this.queues, {this.available = true});

  factory SyncList.fromJson(Map<String, Object?> json) => SyncList([
        for (final q in json['queues'] as List<Object?>? ?? const [])
          SyncQueueInfo.fromJson((q! as Map).cast<String, Object?>()),
      ]);

  /// The app made no `SyncQueue` yet.
  static const none = SyncList([], available: false);

  final List<SyncQueueInfo> queues;
  final bool available;
}

class SyncQueueInfo {
  const SyncQueueInfo({
    required this.id,
    required this.key,
    this.label,
    this.syncing = false,
    this.online,
    this.retryWaiting = false,
    this.maxAttempts,
    this.pending = const [],
    this.failed = const [],
  });

  factory SyncQueueInfo.fromJson(Map<String, Object?> json) {
    List<SyncJobInfo> jobs(Object? list) => [
          for (final j in list as List<Object?>? ?? const [])
            SyncJobInfo.fromJson((j! as Map).cast<String, Object?>()),
        ];
    return SyncQueueInfo(
      id: _int(json['id'])!,
      key: json['key'] as String? ?? '',
      label: json['label'] as String?,
      syncing: json['syncing'] as bool? ?? false,
      online: json['online'] as bool?,
      retryWaiting: json['retryWaiting'] as bool? ?? false,
      maxAttempts: _int(json['maxAttempts']),
      pending: jobs(json['pending']),
      failed: jobs(json['failed']),
    );
  }

  final int id;
  final String key;
  final String? label;

  /// Sending a job now.
  final bool syncing;

  /// Null when the queue has no `online` signal (always sends).
  final bool? online;

  /// A job failed and its retry is waiting.
  final bool retryWaiting;
  final int? maxAttempts;
  final List<SyncJobInfo> pending;
  final List<SyncJobInfo> failed;

  String get name => label ?? 'SyncQueue ($key)';
}

class SyncJobInfo {
  const SyncJobInfo({
    required this.id,
    required this.name,
    this.data,
    this.attempts = 0,
    this.lastError,
  });

  factory SyncJobInfo.fromJson(Map<String, Object?> json) => SyncJobInfo(
        id: json['id'] as String? ?? '',
        name: json['name'] as String? ?? '',
        data: json['data'] as String?,
        attempts: _int(json['attempts']) ?? 0,
        lastError: json['lastError'] as String?,
      );

  final String id;
  final String name;
  final String? data;
  final int attempts;
  final String? lastError;
}

/// What a sync queue action does.
enum SyncAction { flush, retryFailed, discardFailed }
