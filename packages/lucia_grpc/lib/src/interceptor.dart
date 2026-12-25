import 'dart:async';

import 'method.dart';
import 'status.dart';

/// Hooks around every call of a channel (FR-GRPC-20). Override what you
/// need; all three are optional. Interceptors run in list order, once per
/// attempt for [onCall] and [onError].
///
/// ```dart
/// final channel = Http2Channel(
///   'api.shop.dev',
///   interceptors: [
///     GrpcInterceptor.metadata((path) async => {
///       'authorization': 'Bearer ${await auth.token()}',
///     }),
///   ],
/// );
/// ```
abstract base class GrpcInterceptor {
  /// Const constructor for subclasses.
  const GrpcInterceptor();

  /// An interceptor that adds the metadata [metadata] returns to each call
  /// (for example an auth token, fetched fresh for every attempt).
  factory GrpcInterceptor.metadata(
    FutureOr<Map<String, String>> Function(String path) metadata,
  ) = _MetadataInterceptor;

  /// Called before each attempt of a call to [path]; returns the options to
  /// use (the default returns [options] unchanged). May be async.
  ///
  /// Every field of the returned options is used: a `timeout` is counted
  /// from the start of the call, a `cancel` token cancels the call from
  /// then on, and `retry` and `idempotent` decide whether that attempt is
  /// retried.
  FutureOr<CallOptions> onCall(String path, CallOptions options) => options;

  /// Called when attempt [attempt] (1 for the first) of a call to [path]
  /// failed with [error] and the retry policy will not retry it. Return
  /// true to try once more at once, for example after refreshing a token on
  /// `unauthenticated`. Only unary and server-streaming calls (before their
  /// first response) can be tried again; at most one such extra attempt
  /// per call.
  FutureOr<bool> onError(String path, GrpcError error, int attempt) => false;

  /// Called once when a call to [path] ends: [error] is null on success.
  /// For metrics; must not throw.
  void onDone(String path, GrpcError? error, Duration elapsed) {}
}

final class _MetadataInterceptor extends GrpcInterceptor {
  _MetadataInterceptor(this._metadata);

  final FutureOr<Map<String, String>> Function(String path) _metadata;

  @override
  FutureOr<CallOptions> onCall(String path, CallOptions options) {
    final extra = _metadata(path);
    if (extra is Map<String, String>) return options.withMetadata(extra);
    return extra.then(options.withMetadata);
  }
}
