/// The part of the VM service the Lucia panel uses: connect, find the app's
/// main isolate (and find it again after a hot restart), call service
/// extensions and other isolate methods (the store list reads the heap),
/// listen to extension events.
library;

import 'dart:async';

import 'rpc.dart';

/// Opens a transport to a VM service URI.
typedef TransportFactory = Future<RpcTransport> Function(Uri uri);

/// A connected VM service.
final class VmClient {
  VmClient._(this._rpc);

  /// Connects through [open], checks the VM answers (`getVersion`), listens
  /// to the `Isolate` and `Extension` streams and finds the main isolate.
  static Future<VmClient> connect(Uri uri, TransportFactory open) async {
    final transport = await open(uri);
    final client = VmClient._(RpcClient(transport));
    try {
      await client._start();
    } catch (_) {
      await client.close();
      rethrow;
    }
    return client;
  }

  final RpcClient _rpc;
  final _isolates = <String, IsolateInfo>{};

  /// Isolates known to have `ext.lucia.*` / `ext.flutter.*` registered.
  final _lucia = <String>{};
  final _flutter = <String>{};

  IsolateInfo? _main;
  Completer<void> _mainReady = Completer<void>();
  final _changes = StreamController<VmChange>.broadcast(sync: true);
  StreamSubscription<VmEvent>? _eventSubscription;

  /// The isolate service extensions are called on, or null between a hot
  /// restart's exit and start.
  IsolateInfo? get mainIsolate => _main;

  /// What happened in the app: Lucia events, isolate restarts, Lucia's
  /// extensions appearing.
  Stream<VmChange> get changes => _changes.stream;

  /// Completes when the connection closed.
  Future<void> get done => _rpc.done;

  bool get isClosed => _rpc.isClosed;

  Future<void> _start() async {
    _eventSubscription = _rpc.events.listen(_onEvent);
    unawaited(_rpc.done.then((_) => _changes.close()));
    await _rpc.call('getVersion');
    for (final stream in const ['Isolate', 'Extension']) {
      try {
        await _rpc.call('streamListen', {'streamId': stream});
      } on RpcError catch (e) {
        if (e.code != RpcError.streamAlreadySubscribed) rethrow;
      }
    }
    final vm = await _rpc.call('getVM');
    for (final ref in vm['isolates'] as List<Object?>? ?? const []) {
      final isolate = IsolateInfo.fromJson(ref! as Map<Object?, Object?>);
      if (!isolate.isSystemIsolate) _isolates[isolate.id] = isolate;
    }
    for (final isolate in List.of(_isolates.values)) {
      await _loadExtensions(isolate);
    }
    _selectMain();
  }

  Future<void> _loadExtensions(IsolateInfo isolate) async {
    try {
      final json = await _rpc.call('getIsolate', {'isolateId': isolate.id});
      for (final name in json['extensionRPCs'] as List<Object?>? ?? const []) {
        _noteExtension(isolate.id, name! as String);
      }
    } on SentinelError {
      _isolates.remove(isolate.id);
    } on RpcError {
      // Not runnable yet: its extensions arrive as ServiceExtensionAdded.
    }
  }

  void _noteExtension(String isolateId, String name) {
    if (name.startsWith('ext.lucia.')) _lucia.add(isolateId);
    if (name.startsWith('ext.flutter.')) _flutter.add(isolateId);
  }

  /// The main isolate: the one running Lucia, else the Flutter UI isolate,
  /// else the one running `main()`, else the first.
  void _selectMain() {
    final candidates = _isolates.values.toList();
    if (candidates.isEmpty) {
      _setMain(null);
      return;
    }
    _setMain(
      candidates.where((i) => _lucia.contains(i.id)).firstOrNull ??
          candidates.where((i) => _flutter.contains(i.id)).firstOrNull ??
          candidates.where((i) => i.name.contains(':main(')).firstOrNull ??
          candidates.first,
    );
  }

  void _setMain(IsolateInfo? isolate) {
    if (_main == isolate) return;
    _main = isolate;
    if (isolate == null) {
      if (_mainReady.isCompleted) _mainReady = Completer<void>();
    } else {
      if (!_mainReady.isCompleted) _mainReady.complete();
      _emit(VmChange.isolate);
    }
  }

  void _onEvent(VmEvent event) {
    final isolate = event.isolate;
    switch (event.streamId) {
      case 'Isolate':
        if (isolate == null) return;
        switch (event.kind) {
          case 'IsolateStart':
            if (isolate.isSystemIsolate) return;
            _isolates[isolate.id] = isolate;
            if (_main == null) _setMain(isolate);
          case 'IsolateExit':
            _isolates.remove(isolate.id);
            _lucia.remove(isolate.id);
            _flutter.remove(isolate.id);
            // The main isolate exiting is most likely a hot restart: wait
            // for the next isolate to start rather than pick another one.
            if (_main == isolate) _setMain(null);
          case 'ServiceExtensionAdded':
            final name = event.extensionRPC;
            if (name == null) return;
            _noteExtension(isolate.id, name);
            _isolates.putIfAbsent(isolate.id, () => isolate);
            final mainId = _main?.id;
            if (name.startsWith('ext.lucia.')) {
              if (!_lucia.contains(mainId)) _setMain(_isolates[isolate.id]);
              if (_main == isolate) _emit(VmChange.extensionsAdded);
            } else if (name.startsWith('ext.flutter.') &&
                !_lucia.contains(mainId) &&
                !_flutter.contains(mainId)) {
              _setMain(_isolates[isolate.id]);
            }
        }
      case 'Extension':
        final kind = event.extensionKind;
        if (isolate != null && isolate != _main) return;
        if (kind == 'lucia:changed') _emit(VmChange.luciaChanged);
        // Queries (lucia:queries) and sync queues (lucia:sync) changed.
        if (kind == 'lucia:queries' || kind == 'lucia:sync') {
          _emit(VmChange.dataChanged);
        }
    }
  }

  void _emit(VmChange change) {
    if (!_changes.isClosed) _changes.add(change);
  }

  /// Calls the service extension [method] on the main isolate and returns
  /// its result. Waits up to [wait] for a main isolate (during a hot
  /// restart there is none for a moment).
  Future<Map<String, Object?>> callServiceExtension(
    String method, {
    Map<String, String> args = const {},
    Duration wait = const Duration(seconds: 5),
  }) => callOnMainIsolate(method, args, wait: wait);

  /// The main isolate; waits up to [wait] for one (during a hot restart
  /// there is none for a moment).
  Future<IsolateInfo> waitForMainIsolate({
    Duration wait = const Duration(seconds: 5),
  }) async {
    if (_main == null) {
      await _mainReady.future.timeout(wait, onTimeout: () {
        // No isolate started after the exit: use any that is still there.
        _selectMain();
        if (_main == null) throw StateError('The app has no running isolate.');
      });
    }
    return _main!;
  }

  /// Calls the VM service method [method] with [params] on the main
  /// isolate. Waits up to [wait] for a main isolate, as
  /// [callServiceExtension] does.
  Future<Map<String, Object?>> callOnMainIsolate(
    String method,
    Map<String, Object?> params, {
    Duration wait = const Duration(seconds: 5),
  }) async {
    final isolate = await waitForMainIsolate(wait: wait);
    try {
      return await _rpc.call(method, {...params, 'isolateId': isolate.id});
    } on SentinelError {
      // Collected between the check and the call: a restart is under way.
      if (_main == isolate) {
        _isolates.remove(isolate.id);
        _selectMain();
      }
      rethrow;
    }
  }

  /// Calls any VM service method.
  Future<Map<String, Object?>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) => _rpc.call(method, params);

  Future<void> close() async {
    await _eventSubscription?.cancel();
    await _rpc.close();
    if (!_changes.isClosed) await _changes.close();
  }
}

/// Something in the app the panel should refresh for.
enum VmChange {
  /// Lucia posted `lucia:changed`.
  luciaChanged,

  /// A (new) main isolate is running, such as after a hot restart.
  isolate,

  /// Lucia registered its service extensions (its first store, query or
  /// sync queue was made).
  extensionsAdded,

  /// A `CachedQuery` or `SyncQueue` changed (posted only once the panel
  /// asked for them).
  dataChanged,
}
