import 'dart:async';

/// One WebSocket connection, as the platform gives it. Internal to
/// `lucia_net`: `NetSocket` adds reconnects, the state cell and JSON.
abstract interface class SocketChannel {
  /// Incoming messages: `String` for text, `Uint8List` for binary. Done
  /// when the connection closes ([closeCode] and [closeReason] are set
  /// then); an error means the connection failed.
  Stream<Object> get messages;

  /// Sends a `String` (text frame) or a `List<int>` (binary frame).
  void send(Object message);

  /// Closes the connection with [code] and [reason].
  Future<void> close(int code, String? reason);

  /// The close code the connection ended with, once done.
  int? get closeCode;

  /// The close reason the connection ended with, once done.
  String? get closeReason;
}
