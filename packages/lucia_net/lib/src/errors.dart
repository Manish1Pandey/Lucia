import 'package:lucia/lucia.dart' show ReportableError;

/// Why a request failed (FR-51). Switch on the type:
///
/// ```dart
/// try {
///   await net.get('/me');
/// } on NetHttpError catch (e) {
///   if (e.status != 404) rethrow;
///   ...
/// } on NetOffline {
///   ...
/// }
/// ```
sealed class NetError implements Exception, ReportableError {
  const NetError(this.method, this.url, this.message);

  /// Server failures (5xx), answers in the wrong shape and unexpected
  /// errors are bugs; offline, timeout, cancel and 4xx are not. A store
  /// method failing with a non-bug logs a warning, no crash report.
  @override
  bool get isBug => switch (this) {
    NetHttpError(:final isServerError) => isServerError,
    NetDecodeError() || NetTooLarge() || NetUnexpected() => true,
    NetOffline() || NetTimeout() || NetCancelled() => false,
  };

  /// The request's method.
  final String method;

  /// The request's URL.
  final Uri url;

  /// What went wrong.
  final String message;

  @override
  String toString() => '$runtimeType: $method ${url.path}: $message';
}

/// No connection, or the server could not be reached (DNS, TLS, refused).
final class NetOffline extends NetError {
  /// Creates the error; [cause] is the transport's own error.
  const NetOffline(super.method, super.url, super.message, {this.cause});

  /// The transport's own error.
  final Object? cause;
}

/// The call took longer than its timeout.
final class NetTimeout extends NetError {
  /// Creates the error.
  const NetTimeout(String method, Uri url, this.timeout)
    : super(method, url, 'no answer within $timeout');

  /// The timeout that passed.
  final Duration timeout;
}

/// The call was cancelled: by a `CancelToken`, a restarted store task, or
/// the store's disposal.
final class NetCancelled extends NetError {
  /// Creates the error.
  const NetCancelled(String method, Uri url) : super(method, url, 'cancelled');
}

/// The server answered with a status outside 200-299.
final class NetHttpError extends NetError {
  /// Creates the error.
  NetHttpError(String method, Uri url, this.status, this.body, this.headers)
    : super(method, url, 'HTTP $status');

  /// The status code.
  final int status;

  /// The response body as text.
  final String body;

  /// The response headers (lower-case names).
  final Map<String, String> headers;

  /// 400-499: the request was wrong (or unauthorised, missing, ...).
  bool get isClientError => status >= 400 && status < 500;

  /// 500-599: the server failed.
  bool get isServerError => status >= 500;
}

/// The response could not be turned into the requested type.
final class NetDecodeError extends NetError {
  /// Creates the error.
  NetDecodeError(String method, Uri url, this.cause, this.stackTrace)
    : super(method, url, 'could not decode: $cause');

  /// The decoding error.
  final Object cause;

  /// Where decoding failed.
  final StackTrace stackTrace;
}

/// The response body is bigger than the client's limit
/// (`Net.maxResponseBytes`, or `NetRequest.maxResponseBytes` for one
/// call). Counted after decompression, so a small gzip body that inflates
/// past the limit fails too. The connection is closed; not retried.
final class NetTooLarge extends NetError {
  /// Creates the error.
  const NetTooLarge(String method, Uri url, this.limit)
    : super(method, url, 'response body larger than $limit bytes');

  /// The limit that was passed, in bytes.
  final int limit;
}

/// Anything else the transport threw.
final class NetUnexpected extends NetError {
  /// Creates the error.
  NetUnexpected(String method, Uri url, this.cause, this.stackTrace)
    : super(method, url, '$cause');

  /// The transport's error.
  final Object cause;

  /// Where it was thrown.
  final StackTrace stackTrace;
}
