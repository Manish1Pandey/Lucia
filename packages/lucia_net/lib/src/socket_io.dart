import 'dart:async';
import 'dart:io';

import 'socket_channel.dart';

/// Opens a WebSocket with `dart:io` (Android, iOS, desktop, server).
/// Fails with a `SocketException`, `WebSocketException` or
/// `TimeoutException` when the connection or the upgrade fails.
///
/// A connect that completes after [connectTimeout] (the server answered
/// late) is closed with 1001 at once: the caller has moved on, and an
/// authenticated connection nobody reads must not stay open.
///
/// `dart:io` puts no limit on the size of one incoming message: a server
/// can send a frame as large as it likes and it is held in memory whole.
/// Connect only to servers you trust with that.
Future<SocketChannel> connectSocket(
  Uri url, {
  required Iterable<String>? protocols,
  required Map<String, String> headers,
  required Duration? pingInterval,
  required Duration connectTimeout,
}) async {
  final connecting = WebSocket.connect(
    url.toString(),
    protocols: protocols,
    headers: headers.isEmpty ? null : headers,
  );
  final WebSocket socket;
  try {
    socket = await connecting.timeout(connectTimeout);
  } on TimeoutException {
    unawaited(
      connecting.then(
        (opened) => opened.close(1001, 'connect timed out'),
        onError: (Object _) {},
      ),
    );
    rethrow;
  }
  socket.pingInterval = pingInterval;
  return _IoChannel(socket);
}

final class _IoChannel implements SocketChannel {
  _IoChannel(this._socket);

  final WebSocket _socket;

  @override
  late final Stream<Object> messages = _socket.cast<Object>();

  @override
  void send(Object message) => _socket.add(message);

  @override
  Future<void> close(int code, String? reason) => _socket.close(code, reason);

  @override
  int? get closeCode => _socket.closeCode;

  @override
  String? get closeReason => _socket.closeReason;
}
