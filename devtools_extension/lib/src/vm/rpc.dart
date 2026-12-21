/// A JSON-RPC 2.0 client for the Dart VM service protocol, over any
/// [RpcTransport]. Pure Dart: the browser transports live in
/// `transport_web.dart`, tests use an in-memory one.
library;

import 'dart:async';
import 'dart:convert';

/// A text channel to the VM service: a WebSocket or an SSE pair.
abstract interface class RpcTransport {
  /// Messages from the VM service, in order. Listened to once.
  Stream<String> get messages;

  /// Sends one message.
  void send(String message);

  /// Completes when the channel closed, for any reason.
  Future<void> get done;

  /// Closes the channel.
  Future<void> close();
}

/// An error the VM service returned for a request.
final class RpcError implements Exception {
  const RpcError(this.method, this.code, this.message, [this.data]);

  /// The request's method.
  final String method;

  /// The JSON-RPC error code.
  final int code;

  final String message;
  final Object? data;

  /// The method does not exist; for a service extension: not registered
  /// (yet) in that isolate.
  static const methodNotFound = -32601;
  static const invalidParams = -32602;
  static const internalError = -32603;

  /// The code `ServiceExtensionResponse.extensionError` maps to.
  static const extensionError = -32000;
  static const streamAlreadySubscribed = 103;
  static const isolateMustBeRunnable = 105;
  static const isolateIsReloading = 108;

  /// The details a service extension's error carries, else [message].
  String get details {
    final d = data;
    if (d is Map && d['details'] is String) return d['details'] as String;
    return message;
  }

  @override
  String toString() => '$method failed ($code): $details';
}

/// The isolate a request named no longer exists (hot restart, exit).
final class SentinelError implements Exception {
  const SentinelError(this.method, this.kind, this.valueAsString);

  final String method;

  /// `Collected`, `Expired`, `NotInitialized`, ...
  final String kind;
  final String? valueAsString;

  @override
  String toString() => '$method: the isolate is gone ($kind)';
}

/// The connection closed before the request was answered.
final class ConnectionClosed implements Exception {
  const ConnectionClosed(this.method);

  final String method;

  @override
  String toString() => '$method: the connection to the app closed';
}

/// One `streamNotify` event.
final class VmEvent {
  const VmEvent(this.streamId, this.json);

  final String streamId;

  /// The event object (`type: Event`).
  final Map<String, Object?> json;

  /// `IsolateStart`, `Extension`, `ServiceExtensionAdded`, ...
  String? get kind => json['kind'] as String?;

  /// The isolate the event is about, if any.
  IsolateInfo? get isolate => switch (json['isolate']) {
    final Map<Object?, Object?> m => IsolateInfo.fromJson(m),
    _ => null,
  };

  /// For `Extension` events: the event's kind, such as `lucia:changed`.
  String? get extensionKind => json['extensionKind'] as String?;

  /// For `Extension` events: the posted data.
  Map<String, Object?>? get extensionData => switch (json['extensionData']) {
    final Map<Object?, Object?> m => m.cast<String, Object?>(),
    _ => null,
  };

  /// For `ServiceExtensionAdded`: the extension's name.
  String? get extensionRPC => json['extensionRPC'] as String?;
}

/// An `@Isolate` reference.
final class IsolateInfo {
  const IsolateInfo({
    required this.id,
    required this.name,
    this.isSystemIsolate = false,
  });

  factory IsolateInfo.fromJson(Map<Object?, Object?> json) => IsolateInfo(
    id: json['id']! as String,
    name: json['name'] as String? ?? '',
    isSystemIsolate: json['isSystemIsolate'] as bool? ?? false,
  );

  final String id;
  final String name;
  final bool isSystemIsolate;

  @override
  bool operator ==(Object other) => other is IsolateInfo && other.id == id;

  @override
  int get hashCode => id.hashCode;

  @override
  String toString() => '$name ($id)';
}

/// Sends requests, matches responses by id, routes stream events.
final class RpcClient {
  RpcClient(this._transport) {
    _subscription = _transport.messages.listen(
      _onMessage,
      onError: (Object _) {},
      onDone: _onClosed,
    );
    unawaited(_transport.done.then((_) => _onClosed(), onError: (_) => _onClosed()));
  }

  final RpcTransport _transport;
  late final StreamSubscription<String> _subscription;
  final _pending = <String, ({String method, Completer<Map<String, Object?>> completer})>{};
  final _events = StreamController<VmEvent>.broadcast(sync: true);
  final _closed = Completer<void>();
  int _nextId = 0;

  /// Every `streamNotify` event, from all streams listened to.
  Stream<VmEvent> get events => _events.stream;

  /// Completes when the connection closed.
  Future<void> get done => _closed.future;

  bool get isClosed => _closed.isCompleted;

  /// Calls [method] and returns its result object.
  ///
  /// Throws [RpcError] for an error response, [SentinelError] when the
  /// result is a `Sentinel`, [ConnectionClosed] when the connection goes.
  Future<Map<String, Object?>> call(
    String method, [
    Map<String, Object?> params = const {},
  ]) {
    if (isClosed) return Future.error(ConnectionClosed(method));
    final id = '${_nextId++}';
    final completer = Completer<Map<String, Object?>>();
    _pending[id] = (method: method, completer: completer);
    try {
      _transport.send(
        jsonEncode({'jsonrpc': '2.0', 'id': id, 'method': method, 'params': params}),
      );
    } catch (error) {
      _pending.remove(id);
      return Future.error(error);
    }
    return completer.future;
  }

  void _onMessage(String text) {
    final Object? message;
    try {
      message = jsonDecode(text);
    } on FormatException {
      return; // Not ours to handle; the VM service only sends JSON.
    }
    if (message is! Map) return;
    final id = message['id'];
    if (id == null) {
      if (message['method'] == 'streamNotify') {
        final params = message['params'];
        if (params is Map && params['streamId'] is String && params['event'] is Map) {
          _events.add(VmEvent(
            params['streamId'] as String,
            (params['event'] as Map).cast<String, Object?>(),
          ));
        }
      }
      return;
    }
    final pending = _pending.remove('$id');
    if (pending == null) return;
    final error = message['error'];
    if (error is Map) {
      pending.completer.completeError(RpcError(
        pending.method,
        (error['code'] as num?)?.toInt() ?? RpcError.internalError,
        error['message'] as String? ?? 'Unknown error',
        error['data'],
      ));
      return;
    }
    final result = message['result'];
    if (result is! Map) {
      pending.completer.completeError(RpcError(
        pending.method,
        RpcError.internalError,
        'The response had no result object',
      ));
      return;
    }
    final json = result.cast<String, Object?>();
    if (json['type'] == 'Sentinel') {
      pending.completer.completeError(SentinelError(
        pending.method,
        json['kind'] as String? ?? 'Unknown',
        json['valueAsString'] as String?,
      ));
      return;
    }
    pending.completer.complete(json);
  }

  void _onClosed() {
    if (_closed.isCompleted) return;
    _closed.complete();
    for (final p in _pending.values) {
      p.completer.completeError(ConnectionClosed(p.method));
    }
    _pending.clear();
    unawaited(_subscription.cancel());
    unawaited(_events.close());
  }

  /// Closes the connection; pending requests fail with [ConnectionClosed].
  Future<void> close() async {
    _onClosed();
    await _transport.close();
  }
}
