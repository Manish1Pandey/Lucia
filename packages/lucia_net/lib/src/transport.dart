import 'dart:async';

/// What a [Transport] sends (FR-52). Header names are lower case.
final class TransportRequest {
  /// Creates a request.
  TransportRequest({
    required this.method,
    required this.url,
    required this.headers,
    this.body,
    this.contentLength,
    required this.abort,
  });

  /// GET, POST, ...
  final String method;

  /// The full URL, query included.
  final Uri url;

  /// The headers to send.
  final Map<String, String> headers;

  /// The body bytes, or null for none.
  final Stream<List<int>>? body;

  /// The body length when known.
  final int? contentLength;

  /// Completes when the request must stop (cancel or timeout). A transport
  /// should abort the connection then; `Net` stops waiting either way.
  final Future<void> abort;
}

/// What a [Transport] returns: the status and headers, then the body as a
/// stream (FR-52).
final class TransportResponse {
  /// Creates a response. Header names must be lower case.
  TransportResponse({
    required this.status,
    required this.headers,
    required this.body,
    this.contentLength,
  });

  /// The status code.
  final int status;

  /// The headers, lower-case names.
  final Map<String, String> headers;

  /// The body bytes.
  final Stream<List<int>> body;

  /// The body length when known.
  final int? contentLength;
}

/// Sends HTTP requests (FR-52): `HttpTransport` (default), a
/// `FakeTransport` in tests, or your own (wrapping any HTTP client). Throw
/// `NetOffline` when the server cannot be reached; any other error becomes
/// `NetUnexpected`.
abstract interface class Transport {
  /// Sends [request] and returns as soon as the status and headers arrive.
  Future<TransportResponse> send(TransportRequest request);

  /// Releases connections.
  void close();
}
