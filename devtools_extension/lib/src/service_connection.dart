import 'dart:async';

import 'package:flutter/foundation.dart';

import 'connection.dart';
import 'host/host.dart';
import 'model.dart';
import 'vm/rpc.dart';
import 'vm/store_finder.dart';
import 'vm/vm_client.dart';

/// Lucia is not (yet) running in the app: its service extensions are
/// registered when the app makes its first store.
final class LuciaNotStarted implements Exception {
  const LuciaNotStarted();

  @override
  String toString() =>
      'Lucia is not running in this app yet: its DevTools support starts '
      'with the first store the app creates (debug and profile builds).';
}

/// Talks to the app's VM service at the URI DevTools passes in, and keeps
/// talking across hot restarts and reconnects.
final class ServiceConnection implements LuciaConnection {
  ServiceConnection(
    this._host,
    this._open, {
    this.retryDelays = const [
      Duration(seconds: 1),
      Duration(seconds: 2),
      Duration(seconds: 4),
      Duration(seconds: 8),
      Duration(seconds: 16),
    ],
  }) {
    _host.connection.addListener(_onRequest);
    _onRequest();
  }

  final DevToolsHost _host;
  final TransportFactory _open;

  /// How long to wait before each reconnect attempt after the connection
  /// drops; after the last one the panel waits for DevTools.
  final List<Duration> retryDelays;

  final _status = ValueNotifier<LinkStatus>(const LinkStatus(LinkState.waiting));
  final _changes = StreamController<void>.broadcast();
  VmClient? _client;
  StoreFinder? _finder;

  /// The connected VM service cannot list instances (web): stores come
  /// from `ext.lucia.track` instead.
  bool _heapNotListable = false;
  StreamSubscription<VmChange>? _clientChanges;
  Uri? _target;
  int _generation = 0;
  Timer? _retry;
  bool _disposed = false;

  @override
  ValueListenable<LinkStatus> get status => _status;

  @override
  Stream<void> get changes => _changes.stream;

  void _onRequest() {
    final request = _host.connection.value;
    if (request == null) return;
    unawaited(_switchTo(request.uri));
  }

  Future<void> _switchTo(Uri? uri) async {
    final generation = ++_generation;
    _retry?.cancel();
    _target = uri;
    await _drop();
    if (generation != _generation) return;
    if (uri == null) {
      _setStatus(const LinkStatus(LinkState.waiting));
      return;
    }
    await _attempt(uri, generation, 0, notifyFailure: true);
  }

  Future<void> _attempt(
    Uri uri,
    int generation,
    int attempt, {
    bool notifyFailure = false,
  }) async {
    _setStatus(const LinkStatus(LinkState.connecting));
    final VmClient client;
    try {
      client = await VmClient.connect(uri, _open);
    } catch (error) {
      if (generation != _generation || _disposed) return;
      if (notifyFailure) _host.connectionFailed(uri, error);
      _scheduleRetry(uri, generation, attempt, 'Cannot connect to the app at $uri: $error');
      return;
    }
    if (generation != _generation || _disposed) {
      await client.close();
      return;
    }
    _client = client;
    _finder = StoreFinder(client);
    _heapNotListable = false;
    _clientChanges = client.changes.listen((_) => _notify());
    unawaited(client.done.then((_) {
      if (generation != _generation || _disposed || !identical(_client, client)) return;
      _client = null;
      _finder = null;
      unawaited(_clientChanges?.cancel());
      _clientChanges = null;
      _scheduleRetry(uri, generation, -1, 'The connection to the app was lost.');
    }));
    _host.connected(uri);
    _setStatus(LinkStatus.connected);
    _notify();
  }

  /// Retries [uri] after the next delay; [attempt] is the attempt that just
  /// failed (-1: a working connection dropped).
  void _scheduleRetry(Uri uri, int generation, int attempt, String reason) {
    final next = attempt + 1;
    if (next >= retryDelays.length) {
      _setStatus(LinkStatus(LinkState.failed, reason));
      return;
    }
    final delay = retryDelays[next];
    _setStatus(LinkStatus(
      LinkState.failed,
      '$reason Retrying in ${delay.inSeconds} s.',
    ));
    _retry = Timer(delay, () {
      if (generation != _generation || _disposed || _target != uri) return;
      unawaited(_attempt(uri, generation, next));
    });
  }

  Future<void> _drop() async {
    final client = _client;
    _client = null;
    _finder = null;
    await _clientChanges?.cancel();
    _clientChanges = null;
    await client?.close();
  }

  void _setStatus(LinkStatus status) {
    if (!_disposed) _status.value = status;
  }

  void _notify() {
    if (!_changes.isClosed) _changes.add(null);
  }

  Future<Map<String, Object?>> _call(String name, [Map<String, String> args = const {}]) async {
    final client = _client;
    if (client == null) throw StateError(_status.value.message);
    try {
      return await client.callServiceExtension('ext.lucia.$name', args: args);
    } on RpcError catch (e) {
      if (e.code == RpcError.methodNotFound) throw const LuciaNotStarted();
      throw StateError('ext.lucia.$name: ${e.details}');
    } on SentinelError {
      throw StateError('The app is restarting; try again in a moment.');
    } on ConnectionClosed {
      throw StateError('The connection to the app was lost.');
    }
  }

  /// Every live store, found on the app's heap (the app keeps no store
  /// registry), including stores made before the panel connected. Where
  /// the VM service cannot list instances (web), the stores made since the
  /// panel first asked, from `ext.lucia.track`.
  @override
  Future<StoreList> stores() async {
    final finder = _finder;
    if (finder == null) throw StateError(_status.value.message);
    if (!_heapNotListable) {
      try {
        final json = await finder.find();
        return json == null ? StoreList.empty : StoreList.fromJson(json);
      } on HeapNotListable {
        _heapNotListable = true;
      } on RpcError catch (e) {
        throw StateError('Listing the stores failed: ${e.details}');
      } on SentinelError {
        throw StateError('The app is restarting; try again in a moment.');
      } on ConnectionClosed {
        throw StateError('The connection to the app was lost.');
      }
    }
    return StoreList.fromJson(await _call('track'), complete: false);
  }

  @override
  Future<LogInfo> log() async => LogInfo.fromJson(await _call('log'));

  @override
  Future<LogInfo> enable() async => LogInfo.fromJson(await _call('enable'));

  @override
  Future<LogInfo> jumpTo(int index) async =>
      LogInfo.fromJson(await _call('jumpTo', {'index': '$index'}));

  @override
  Future<LogInfo> resume() async => LogInfo.fromJson(await _call('resume'));

  /// Calls [name]; null when the app has not registered it (no query or
  /// queue made yet, or an older Lucia).
  Future<Map<String, Object?>?> _callIfThere(String name, [Map<String, String> args = const {}]) async {
    try {
      return await _call(name, args);
    } on LuciaNotStarted {
      return null;
    }
  }

  @override
  Future<QueryList> queries() async {
    final json = await _callIfThere('queries');
    return json == null ? QueryList.none : QueryList.fromJson(json);
  }

  @override
  Future<QueryList> queryAction(QueryAction action, {int? query, int? cell}) async {
    final json = await _call('queryAction', {
      'action': action.name,
      if (query != null) 'query': '$query',
      if (cell != null) 'cell': '$cell',
    });
    return QueryList.fromJson(json);
  }

  @override
  Future<SyncList> syncQueues() async {
    final json = await _callIfThere('syncQueues');
    return json == null ? SyncList.none : SyncList.fromJson(json);
  }

  @override
  Future<SyncList> syncAction(SyncAction action, int queue) async =>
      SyncList.fromJson(await _call('syncAction', {'action': action.name, 'queue': '$queue'}));

  Future<void> dispose() async {
    _disposed = true;
    _generation++;
    _retry?.cancel();
    _host.connection.removeListener(_onRequest);
    await _drop();
    await _changes.close();
    _status.dispose();
  }
}
