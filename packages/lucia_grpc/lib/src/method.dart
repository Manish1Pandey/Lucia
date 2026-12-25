import 'dart:typed_data';

import 'package:lucia/lucia.dart' show RetryPolicy;
import 'package:lucia_net/lucia_net.dart' show CancelToken;

/// One RPC (FR-GRPC-01): its path and how its messages turn into bytes and
/// back. Declare one per RPC, usually as a `static final` in a client
/// class:
///
/// ```dart
/// static final _sayHello = Method<HelloRequest, HelloReply>.proto(
///   '/helloworld.Greeter/SayHello',
///   HelloReply.fromBuffer,
/// );
/// ```
final class Method<Req, Res> {
  /// A method with your own [encode] and [decode]: any message format
  /// (protobuf, JSON, raw bytes).
  Method(this.path, this.encode, this.decode, {this.idempotent = false});

  /// A method on protoc-generated messages: requests are encoded with their
  /// own `writeToBuffer()` (every generated message has it), responses
  /// decoded with [decode] (pass the generated `fromBuffer`). lucia_grpc
  /// does not import `package:protobuf`; the request type must have
  /// `writeToBuffer()`, or the call fails with `internal`.
  Method.proto(this.path, this.decode, {this.idempotent = false})
    : encode = _writeToBuffer;

  /// The HTTP/2 path, `/package.Service/Method`.
  final String path;

  /// Turns a request into bytes.
  final List<int> Function(Req request) encode;

  /// Turns response bytes into a response.
  final Res Function(List<int> bytes) decode;

  /// Whether calling it twice is safe, so a failed call may be retried
  /// (FR-GRPC-09).
  final bool idempotent;

  /// Encodes [request] with [encode]. Prefer this to calling [encode]
  /// through a `Method` whose request type was widened (a
  /// `Method<Object?, ...>` view): reading [encode] there fails Dart's
  /// covariance check, this does not.
  List<int> encodeRequest(Req request) => encode(request);

  @override
  String toString() => 'Method($path)';
}

List<int> _writeToBuffer(Object? message) {
  // Any protoc-generated message; no package:protobuf import.
  // ignore: avoid_dynamic_calls
  final bytes = (message as dynamic).writeToBuffer();
  return bytes as List<int>;
}

/// Options for one call, or defaults for a channel (FR-GRPC-19).
/// A null field means "not set here": the channel's default applies.
final class CallOptions {
  /// Creates options.
  const CallOptions({
    this.metadata = const {},
    this.timeout,
    this.cancel,
    this.compression,
    this.idempotent,
    this.retry,
    this.waitForReady,
    this.maxReceiveMessageBytes,
    this.maxSendMessageBytes,
  });

  /// Request metadata (headers). Keys are lower-cased when sent; a key
  /// ending in `-bin` carries base64 text, as on the wire. Values must be
  /// printable ASCII (0x20 to 0x7E) and keys printable ASCII without a
  /// space (0x21 to 0x7E); a call with any other character fails with
  /// `internal` before it is sent. Reserved names
  /// (pseudo headers, `content-type`, `te`, `grpc-*` set by the client,
  /// `user-agent`) are ignored.
  final Map<String, String> metadata;

  /// The deadline, counted from the start of the call and covering every
  /// retry; sent as `grpc-timeout`.
  final Duration? timeout;

  /// Cancels the call; the same token type as lucia_net, so one token can
  /// cancel HTTP and gRPC calls together.
  final CancelToken? cancel;

  /// The codec name to compress requests with, such as `'gzip'`; it must be
  /// one of the channel's codecs.
  final String? compression;

  /// Marks this call safe to retry even if its [Method] is not.
  final bool? idempotent;

  /// How failed calls are retried; Lucia's own [RetryPolicy]. Without
  /// `when`, idempotent calls are retried after `unavailable`.
  final RetryPolicy? retry;

  /// Wait for a connection instead of failing at once while the channel is
  /// in transient failure (within the deadline).
  final bool? waitForReady;

  /// The largest response message accepted (default 4 MiB).
  final int? maxReceiveMessageBytes;

  /// The largest request message sent (default: no limit).
  final int? maxSendMessageBytes;

  /// These options with [other]'s set fields on top; metadata maps are
  /// joined ([other] wins on equal keys).
  CallOptions merge(CallOptions? other) {
    if (other == null) return this;
    return CallOptions(
      metadata: other.metadata.isEmpty
          ? metadata
          : metadata.isEmpty
          ? other.metadata
          : {...metadata, ...other.metadata},
      timeout: other.timeout ?? timeout,
      cancel: other.cancel ?? cancel,
      compression: other.compression ?? compression,
      idempotent: other.idempotent ?? idempotent,
      retry: other.retry ?? retry,
      waitForReady: other.waitForReady ?? waitForReady,
      maxReceiveMessageBytes:
          other.maxReceiveMessageBytes ?? maxReceiveMessageBytes,
      maxSendMessageBytes: other.maxSendMessageBytes ?? maxSendMessageBytes,
    );
  }

  /// A copy with [metadata] added (on top of the current metadata).
  CallOptions withMetadata(Map<String, String> metadata) =>
      merge(CallOptions(metadata: metadata));
}

/// Encodes a timeout for `grpc-timeout`: at most 8 digits and a unit
/// (n, u, m, S, M, H), rounded up so the server never sees less time.
String encodeTimeout(Duration timeout) {
  final micros = timeout.inMicroseconds;
  if (micros <= 0) return '1n';
  if (micros < 100000000) return '${micros}u';
  final ms = (micros + 999) ~/ 1000;
  if (ms < 100000000) return '${ms}m';
  final s = (micros + 999999) ~/ 1000000;
  if (s < 100000000) return '${s}S';
  final m = (s + 59) ~/ 60;
  if (m < 100000000) return '${m}M';
  final h = (m + 59) ~/ 60;
  return '${h < 100000000 ? h : 99999999}H';
}

/// Decodes a `grpc-timeout` value; null when malformed.
Duration? decodeTimeout(String value) {
  if (value.length < 2 || value.length > 9) return null;
  final n = int.tryParse(value.substring(0, value.length - 1));
  if (n == null || n < 0) return null;
  return switch (value[value.length - 1]) {
    'n' => Duration(microseconds: n ~/ 1000),
    'u' => Duration(microseconds: n),
    'm' => Duration(milliseconds: n),
    'S' => Duration(seconds: n),
    'M' => Duration(minutes: n),
    'H' => Duration(hours: n),
    _ => null,
  };
}

/// An empty byte list, shared.
final Uint8List emptyBytes = Uint8List(0);
