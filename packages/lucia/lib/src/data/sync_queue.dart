// Offline-first writes: jobs saved to storage and sent in order when the
// network is there, retried with backoff, kept across restarts (TanStack
// Query's paused mutations, background sync). Its own library: unused, it
// costs nothing.
import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;

import '../core.dart';

/// Release builds drop the DevTools support below (a constant).
const bool _isProduct = bool.fromEnvironment('dart.vm.product');

/// The key of the job task (for `sequential`).
void _jobTask() {}

/// One saved job of a [SyncQueue].
final class SyncJob {
  /// A job named [name] (the handler that runs it) with JSON [data].
  const SyncJob({
    required this.id,
    required this.name,
    this.data,
    this.attempts = 0,
    this.lastError,
  });

  /// Reads a job saved by [toJson].
  factory SyncJob.fromJson(Map<String, Object?> json) => SyncJob(
    id: json['id']! as String,
    name: json['name']! as String,
    data: json['data'],
    attempts: (json['attempts'] as int?) ?? 0,
    lastError: json['lastError'] as String?,
  );

  /// A unique id, made when the job was added.
  final String id;

  /// Which handler runs the job.
  final String name;

  /// The job's JSON data (maps, lists, strings, numbers, booleans, null).
  final Object? data;

  /// How many times the job failed so far.
  final int attempts;

  /// The text of the last error, or null.
  final String? lastError;

  /// The job as JSON, for storage.
  Map<String, Object?> toJson() => {
    'id': id,
    'name': name,
    'data': data,
    'attempts': attempts,
    if (lastError != null) 'lastError': lastError,
  };

  SyncJob _failed(Object error) => SyncJob(
    id: id,
    name: name,
    data: data,
    attempts: attempts + 1,
    lastError: '$error',
  );

  @override
  String toString() => 'SyncJob($name, $data, attempts: $attempts)';
}

/// Writes that must reach the server even when the app is offline or is
/// closed before they could be sent: liking a post, saving a draft,
/// sending a form on a train.
///
/// [add] saves a job to [storage] at once and sends it when possible.
/// Jobs run one at a time, oldest first, through the handler registered
/// for their name. A failed job stays first in line and is tried again
/// after a delay that doubles from [retryDelay] up to [maxDelay]; after
/// [maxAttempts] failures (or when no handler has its name) it moves to
/// [failed], where [retryFailed] or [discardFailed] deal with it. With
/// [online], nothing is sent while it is false, and the queue is sent as
/// soon as it turns true. Jobs saved by an earlier run of the app are
/// sent when the queue is made.
///
/// ```dart
/// final outbox = SyncQueue(
///   storage: storage,
///   handlers: {
///     'like': (data) => api.like(data! as String),
///   },
///   online: network.online, // a Readable<bool>, optional
/// );
///
/// outbox.add('like', postId); // saved now, sent when possible
/// Watch((_) => Text('${outbox.state.length} waiting'));
/// ```
///
/// The state is the list of waiting jobs. Handler errors go to the
/// observer like any store error. A job is removed only after its handler
/// completes, so a job may run again if the app stops right after it
/// succeeded: make handlers safe to repeat (send the job id along, say).
final class SyncQueue extends Store<List<SyncJob>> {
  /// Creates a queue saved under [key] in [storage]; [handlers] run the
  /// jobs by name. See the class documentation for the other options.
  SyncQueue({
    required this.storage,
    required Map<String, FutureOr<void> Function(Object? data)> handlers,
    this.key = 'lucia.syncQueue',
    Readable<bool>? online,
    this.retryDelay = const Duration(seconds: 1),
    this.maxDelay = const Duration(minutes: 5),
    this.maxAttempts = 8,
    super.label,
  }) : _handlers = Map.unmodifiable(handlers),
       _online = online,
       super(_read(storage, key)) {
    _failed = own(
      Cell<List<SyncJob>>(
        _read(storage, '$key.failed'),
        label: '${label ?? 'SyncQueue'}.failed',
      ),
    );
    _syncing = own(Cell(false, label: '${label ?? 'SyncQueue'}.syncing'));
    if (online != null) {
      listen(() => online.state, (_, now) {
        if (now) unawaited(flush());
      });
    }
    if (state.isNotEmpty) scheduleMicrotask(() => unawaited(flush()));
    if (!_isProduct) _SyncDevTools.created(this);
  }

  static List<SyncJob> _read(LuciaStorage storage, String key) {
    final saved = storage.read(key);
    if (saved is! List) return const [];
    return List.unmodifiable([
      for (final item in saved)
        if (item is Map) SyncJob.fromJson(item.cast<String, Object?>()),
    ]);
  }

  /// Where the jobs are saved.
  final LuciaStorage storage;

  /// The storage key of the waiting jobs; failed jobs use `key.failed`.
  final String key;

  /// The first retry delay; it doubles after each failure.
  final Duration retryDelay;

  /// The longest retry delay.
  final Duration maxDelay;

  /// Failures after which a job moves to [failed].
  final int maxAttempts;

  final Map<String, FutureOr<void> Function(Object? data)> _handlers;
  final Readable<bool>? _online;
  late final Cell<List<SyncJob>> _failed;
  late final Cell<bool> _syncing;
  Future<void>? _flushing;
  Future<void> _saving = Future<void>.value();
  Timer? _retryTimer;
  static int _ids = 0;

  /// Bumped by [clear], so a job sent before it can never come back.
  int _epoch = 0;

  /// Jobs that gave up (too many failures, or no handler).
  Readable<List<SyncJob>> get failed => _failed;

  /// Whether a job is being sent now.
  Readable<bool> get isSyncing => _syncing;

  bool get _canSend => !isDisposed && (_online?.peek ?? true);

  /// Saves a job for the handler [name] with JSON [data] and starts
  /// sending. Completes once the job is saved (not when it is sent).
  ///
  /// Also from a store run that is later cancelled (its screen closed):
  /// the queue's own changes are made outside the caller's run, so the
  /// job is still saved and sent.
  Future<void> add(String name, [Object? data]) =>
      luciaOutsideRun(() => _add(name, data));

  Future<void> _add(String name, Object? data) {
    if (isDisposed) {
      return Future<void>.error(StateError('SyncQueue used after dispose.'));
    }
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_ids++}';
    set(List.unmodifiable([...state, SyncJob(id: id, name: name, data: data)]));
    final saved = _save();
    // A job waiting for its retry keeps waiting: only an explicit [flush]
    // skips the backoff.
    if (_retryTimer == null) unawaited(flush());
    return saved;
  }

  /// Sends the waiting jobs now (skipping any retry wait), unless
  /// [online] is false. Completes when the queue is empty or a job failed.
  Future<void> flush() {
    _retryTimer?.cancel();
    _retryTimer = null;
    // Outside the caller's store run: a run cancelled later (its screen
    // closed) would otherwise make the queue's own changes refused, and
    // the loop would send the same job again and again.
    return _flushing ??= luciaOutsideRun(
      _drain,
    ).whenComplete(() => _flushing = null);
  }

  /// Moves the [failed] jobs back to the queue (with their failure count
  /// reset) and sends them.
  Future<void> retryFailed() => luciaOutsideRun(_retryFailed);

  Future<void> _retryFailed() {
    final again = [
      for (final job in _failed.peek)
        SyncJob(id: job.id, name: job.name, data: job.data),
    ];
    if (again.isEmpty) return Future<void>.value();
    batch(() {
      _failed.set(const []);
      set(List.unmodifiable([...state, ...again]));
    });
    final saved = _save();
    unawaited(flush());
    return saved;
  }

  /// Forgets the [failed] jobs.
  Future<void> discardFailed() => luciaOutsideRun(() {
    _failed.set(const []);
    return _save();
  });

  /// Forgets every waiting and failed job.
  Future<void> clear() => luciaOutsideRun(_clear);

  Future<void> _clear() {
    _epoch++;
    // The job that caused the backoff is gone: a later add() sends at once.
    _retryTimer?.cancel();
    _retryTimer = null;
    batch(() {
      set(const []);
      _failed.set(const []);
    });
    return _save();
  }

  @override
  void dispose() {
    _retryTimer?.cancel();
    _retryTimer = null;
    super.dispose();
    if (!_isProduct) _SyncDevTools.changed();
  }

  Future<void> _drain() async {
    while (_canSend && state.isNotEmpty) {
      final job = state.first;
      final handler = _handlers[job.name];
      _syncing.set(true);
      final epoch = _epoch;
      Object? failure;
      try {
        if (handler == null) {
          throw StateError('SyncQueue has no handler for "${job.name}".');
        }
        await sequential(_jobTask, () => handler(job.data));
      } catch (error) {
        failure = error;
      }
      if (isDisposed) return;
      _syncing.set(false);
      // clear() ran while the handler worked: the job is gone for good.
      if (epoch != _epoch) continue;
      final rest = [
        for (final j in state)
          if (j.id != job.id) j,
      ];
      if (failure == null) {
        set(List.unmodifiable(rest));
        _saveInBackground();
        continue;
      }
      final failedJob = job._failed(failure);
      if (handler == null || failedJob.attempts >= maxAttempts) {
        batch(() {
          set(List.unmodifiable(rest));
          _failed.set(List.unmodifiable([..._failed.peek, failedJob]));
        });
        _saveInBackground();
        continue;
      }
      set(List.unmodifiable([failedJob, ...rest]));
      _saveInBackground();
      final factor = 1 << (failedJob.attempts - 1).clamp(0, 20);
      final wait = retryDelay * factor;
      _retryTimer = Timer(wait > maxDelay ? maxDelay : wait, () {
        _retryTimer = null;
        unawaited(flush());
      });
      return;
    }
    if (!isDisposed) _syncing.set(false);
  }

  /// [_save] that nobody awaits: a failed write is reported to the
  /// observer and logger, not left as an uncaught error.
  void _saveInBackground() {
    unawaited(
      _save().catchError(
        (Object error, StackTrace stackTrace) =>
            luciaReportStoreError(this, '<persist>', error, stackTrace),
      ),
    );
  }

  /// Saves both lists, one write after another, so the last state wins.
  Future<void> _save() {
    final jobs = [for (final j in state) j.toJson()];
    final failed = [for (final j in _failed.peek) j.toJson()];
    // A failed write must not stop the later ones.
    final previous = _saving.then<void>((_) {}, onError: (Object _) {});
    return _saving = previous.then((_) async {
      await storage.write(key, jobs);
      await storage.write('$key.failed', failed);
    });
  }
}

/// DevTools support for sync queues (debug and profile builds only: every
/// call site is guarded by [_isProduct], so release builds drop all of it).
///
/// The first [SyncQueue] registers two service extensions:
///
/// - `ext.lucia.syncQueues`: every live queue with its waiting (`pending`)
///   and given-up (`failed`) jobs, whether it is sending now, online, or
///   waiting to retry.
/// - `ext.lucia.syncAction`: `action` = `flush`, `retryFailed` or
///   `discardFailed` for the queue with id `queue`.
///
/// Queues are known through weak references, kept only in these builds.
/// Once the panel has asked for the queues, their changes are posted as
/// `lucia:sync` events (at most one per 50 ms). An app that makes no queue
/// registers nothing and keeps nothing.
abstract final class _SyncDevTools {
  static bool _registered = false;
  static bool _watching = false;
  static Timer? _post;
  static final List<WeakReference<SyncQueue>> _queues = [];

  /// Queues that post `lucia:sync` on change.
  static final Expando<bool> _hooked = Expando('lucia.syncHooked');

  static void created(SyncQueue queue) {
    _queues.add(WeakReference(queue));
    if (!_registered) {
      _registered = true;
      devToolsRegister('syncQueues', (_) {
        _watching = true;
        return _json();
      });
      devToolsRegister('syncAction', _action);
    }
    if (_watching) _hook(queue);
  }

  static void _hook(SyncQueue queue) {
    if (queue.isDisposed || _hooked[queue] == true) return;
    _hooked[queue] = true;
    queue.addListener(changed);
    queue._failed.addListener(changed);
    queue._syncing.addListener(changed);
  }

  /// Tells the panel (once it watches) that something changed.
  static void changed() {
    if (!_watching || _post != null) return;
    _post = Timer(const Duration(milliseconds: 50), () {
      _post = null;
      developer.postEvent('lucia:sync', const <String, Object?>{});
    });
  }

  static List<SyncQueue> _live() {
    _queues.removeWhere((ref) {
      final queue = ref.target;
      return queue == null || queue.isDisposed;
    });
    return [for (final ref in _queues) ?ref.target];
  }

  static String _redact(String text) => Lucia.redact?.call(text) ?? text;

  static Map<String, Object?> _json() {
    final queues = _live();
    for (final queue in queues) {
      _hook(queue);
    }
    return {
      'queues': [
        for (final queue in queues)
          {
            'id': identityHashCode(queue),
            'label': ?queue.label,
            'key': queue.key,
            'syncing': queue._syncing.peek,
            'online': ?queue._online?.peek,
            'retryWaiting': queue._retryTimer != null,
            'maxAttempts': queue.maxAttempts,
            'pending': [for (final job in queue.peek) _jobJson(queue, job)],
            'failed': [
              for (final job in queue._failed.peek) _jobJson(queue, job),
            ],
          },
      ],
    };
  }

  static Map<String, Object?> _jobJson(SyncQueue queue, SyncJob job) {
    final data = devToolsJsonValue(queue, job.data);
    String text;
    try {
      text = data is String ? data : jsonEncode(data);
    } catch (_) {
      text = '$data';
    }
    return {
      'id': job.id,
      'name': job.name,
      'data': text,
      'attempts': job.attempts,
      'lastError': ?(job.lastError == null ? null : _redact(job.lastError!)),
    };
  }

  static void _quiet(Future<void> future) =>
      unawaited(future.then((_) {}, onError: (Object _) {}));

  static Map<String, Object?> _action(Map<String, String> params) {
    final id = int.tryParse(params['queue'] ?? '');
    final queue =
        _live().where((q) => identityHashCode(q) == id).firstOrNull ??
        (throw ArgumentError(
          'No live SyncQueue with id ${params['queue']}: it was disposed. '
          'Refresh the panel.',
        ));
    switch (params['action']) {
      case 'flush':
        _quiet(queue.flush());
      case 'retryFailed':
        _quiet(queue.retryFailed());
      case 'discardFailed':
        _quiet(queue.discardFailed());
      default:
        throw ArgumentError(
          'Unknown sync action "${params['action']}": use flush, '
          'retryFailed or discardFailed.',
        );
    }
    return _json();
  }
}
