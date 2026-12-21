/// A message compression codec (FR-GRPC-11), named as in
/// `grpc-encoding`. `GzipCodec` (in `package:lucia_grpc/io.dart`) is the
/// built-in one; implement this for others.
abstract interface class GrpcCodec {
  /// The `grpc-encoding` name, such as `gzip`.
  String get name;

  /// Compresses [data].
  List<int> encode(List<int> data);

  /// Decompresses [data].
  List<int> decode(List<int> data);
}

/// A [GrpcCodec] that stops inflating once the output passes a limit
/// (FR-GRPC-10). The channel prefers it, so a small compressed message
/// cannot inflate to gigabytes before the size check. `GzipCodec`
/// implements it.
abstract interface class GrpcBoundedCodec implements GrpcCodec {
  /// Decompresses [data]; returns null as soon as the output would pass
  /// [maxBytes].
  List<int>? decodeAtMost(List<int> data, int maxBytes);
}
