import 'dart:typed_data';

import 'status.dart';

/// Splits a byte stream into gRPC length-prefixed messages (FR-GRPC-10):
/// 1 flag byte, 4 bytes big-endian length, payload. A message that lies
/// inside one chunk is handed on as a view (no copy).
final class GrpcDeframer {
  /// Creates a deframer calling [onMessage] with each payload and its flag
  /// byte (bit 0: compressed; gRPC-Web uses bit 7 for trailers).
  GrpcDeframer(this.onMessage, {this.maxMessageBytes = defaultMaxMessageBytes});

  /// gRPC's default receive limit: 4 MiB.
  static const defaultMaxMessageBytes = 4 * 1024 * 1024;

  /// Called for each message.
  final void Function(Uint8List payload, int flags) onMessage;

  /// The largest payload accepted; checked from the prefix, before any
  /// allocation.
  int maxMessageBytes;

  final Uint8List _prefix = Uint8List(5);
  int _prefixFill = 0;
  Uint8List? _message;
  int _messageFill = 0;
  int _flags = 0;

  /// Whether no message is cut in the middle.
  bool get isEmpty => _prefixFill == 0 && _message == null;

  /// Takes the next [chunk]. Throws [GrpcError] (`resourceExhausted`) for a
  /// message over [maxMessageBytes].
  void add(Uint8List chunk) {
    var at = 0;
    final end = chunk.length;
    while (at < end) {
      final message = _message;
      if (message != null) {
        final want = message.length - _messageFill;
        final take = want < end - at ? want : end - at;
        message.setRange(_messageFill, _messageFill + take, chunk, at);
        _messageFill += take;
        at += take;
        if (_messageFill == message.length) {
          _message = null;
          onMessage(message, _flags);
        }
        continue;
      }
      if (_prefixFill == 0 && end - at >= 5) {
        final flags = chunk[at];
        final length =
            (chunk[at + 1] << 24) |
            (chunk[at + 2] << 16) |
            (chunk[at + 3] << 8) |
            chunk[at + 4];
        at += 5;
        _check(length);
        if (end - at >= length) {
          final view = Uint8List.sublistView(chunk, at, at + length);
          at += length;
          onMessage(view, flags);
        } else {
          _start(flags, length);
        }
        continue;
      }
      _prefix[_prefixFill++] = chunk[at++];
      if (_prefixFill == 5) {
        _prefixFill = 0;
        final p = _prefix;
        final length = (p[1] << 24) | (p[2] << 16) | (p[3] << 8) | p[4];
        _check(length);
        if (length == 0) {
          onMessage(Uint8List(0), p[0]);
        } else {
          _start(p[0], length);
        }
      }
    }
  }

  void _check(int length) {
    if (length > maxMessageBytes) {
      throw GrpcError(
        StatusCode.resourceExhausted,
        'response message of $length bytes, limit $maxMessageBytes',
      );
    }
  }

  void _start(int flags, int length) {
    _flags = flags;
    _message = Uint8List(length);
    _messageFill = 0;
  }
}

/// The 5-byte prefix for a message of [length] bytes.
Uint8List grpcPrefix(int length, {bool compressed = false}) {
  return Uint8List(5)
    ..[0] = compressed ? 1 : 0
    ..[1] = length >> 24
    ..[2] = length >> 16
    ..[3] = length >> 8
    ..[4] = length;
}

/// [payload] with its 5-byte prefix, in one list.
Uint8List grpcFrame(List<int> payload, {bool compressed = false}) {
  final out = Uint8List(5 + payload.length)
    ..[0] = compressed ? 1 : 0
    ..[1] = payload.length >> 24
    ..[2] = payload.length >> 16
    ..[3] = payload.length >> 8
    ..[4] = payload.length;
  out.setRange(5, out.length, payload);
  return out;
}
