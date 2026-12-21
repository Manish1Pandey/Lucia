/// A `dart:io` WebSocket transport to the VM service, used when the panel
/// or a tool runs on the Dart VM instead of in a browser.
library;

import 'dart:async';
import 'dart:io';

import '../host/protocol.dart';
import 'rpc.dart';

/// Opens a WebSocket to a VM service [uri]. SSE URIs only exist for Dart
/// web apps, which DevTools reaches from the browser.
Future<RpcTransport> openTransport(Uri uri) async {
  if (isSseUri(uri)) {
    throw UnsupportedError('SSE VM service URIs need the browser: $uri');
  }
  final socket = await WebSocket.connect(webSocketUri(uri).toString());
  return _IoTransport(socket);
}

final class _IoTransport implements RpcTransport {
  _IoTransport(this._socket) {
    _socket.listen(
      (Object? data) {
        if (data is String) _messages.add(data);
      },
      onError: (Object _) => _finish(),
      onDone: _finish,
      cancelOnError: true,
    );
  }

  final WebSocket _socket;
  final _messages = StreamController<String>();
  final _done = Completer<void>();

  void _finish() {
    if (_done.isCompleted) return;
    _done.complete();
    unawaited(_messages.close());
  }

  @override
  Stream<String> get messages => _messages.stream;

  @override
  Future<void> get done => _done.future;

  @override
  void send(String message) {
    if (_done.isCompleted) throw StateError('The connection is closed.');
    _socket.add(message);
  }

  @override
  Future<void> close() async {
    await _socket.close();
    _finish();
  }
}
