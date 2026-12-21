import 'dart:typed_data';

import 'package:lucia/lucia.dart' show Readable;

/// Where a channel's connection is (FR-GRPC-17); `GrpcChannel.state` is a
/// Lucia store of it.
enum ChannelState {
  /// No connection and none being made; the next call connects.
  idle,

  /// Connecting.
  connecting,

  /// Connected; calls go out at once.
  ready,

  /// The last connect failed; waiting before the next attempt. Calls fail
  /// at once with `unavailable` unless `waitForReady` is set.
  transientFailure,

  /// Shut down; calls fail with `unavailable`.
  shutdown,
}

/// One gRPC message on the wire: payload bytes and whether they are
/// compressed (the flag of the 5-byte prefix).
final class GrpcMessage {
  /// Creates a message.
  GrpcMessage(this.data, {this.compressed = false});

  /// The payload, without the 5-byte prefix.
  final Uint8List data;

  /// Whether [data] is compressed with the call's `grpc-encoding`.
  final bool compressed;
}

/// What a `GrpcChannel` runs on (FR-GRPC-22): something that can start a
/// call and move its messages. `Http2Channel` uses Lucia's own HTTP/2
/// transport; gRPC-Web and test doubles implement the same interface.
///
/// The channel does everything else: metadata, deadlines (it calls
/// [GrpcStream.cancel] when one passes), status mapping, compression,
/// retries, interceptors and logging.
abstract interface class GrpcTransport {
  /// Starts a call to [path] with request [metadata], which already holds
  /// the app's metadata plus `grpc-timeout`, `grpc-encoding`,
  /// `grpc-accept-encoding` and `user-agent`. The transport adds
  /// pseudo-headers, `content-type` and `te`. With [waitForReady], a call
  /// made while the transport is in transient failure waits for the next
  /// connection instead of failing.
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  });

  /// The connection state, a Lucia store.
  Readable<ChannelState> get state;

  /// Takes no new calls, lets running ones finish, then closes.
  Future<void> shutdown();

  /// Cancels every call and closes at once.
  Future<void> terminate();
}

/// One call on a [GrpcTransport].
abstract interface class GrpcStream {
  /// Response messages as they arrive (raw: still compressed when flagged).
  /// Ends after the trailers. Fails with a `GrpcError` only for transport
  /// faults (`unavailable` for network errors, with `unprocessed` set when
  /// the server never saw the call). Pausing it applies backpressure.
  Stream<GrpcMessage> get incoming;

  /// The response headers, including `:status` and `content-type`; for a
  /// Trailers-Only response, the same map as [trailers].
  Future<Map<String, String>> get headers;

  /// The trailers, including `grpc-status` and `grpc-message`; completes
  /// when the response ends. Completes with an error when [incoming] fails.
  Future<Map<String, String>> get trailers;

  /// Sends one request message; completes when the transport accepted it
  /// (for HTTP/2: when flow control let it out). Throws [StateError] after
  /// [closeSend] or [cancel].
  Future<void> send(GrpcMessage message);

  /// No more request messages (END_STREAM).
  void closeSend();

  /// Abandons the call (HTTP/2: RST_STREAM CANCEL). [incoming] ends.
  void cancel();
}

/// Optional for a [GrpcStream]: the channel sets the call's receive limit
/// on streams that implement it, so a message over the limit is refused
/// from its 5-byte prefix, before its bytes are buffered. Streams without
/// it are still checked by the channel after each message.
abstract interface class GrpcMessageLimit {
  /// The largest response message accepted.
  set maxMessageBytes(int value);
}
