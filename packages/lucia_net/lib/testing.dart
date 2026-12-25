/// A transport for tests (FR-53): routes answer with fixed responses and
/// every request is recorded.
library;

import 'dart:async';
import 'dart:convert';

import 'lucia_net.dart';

/// A request as [FakeTransport] received it.
final class FakeRequest {
  FakeRequest._(this.method, this.url, this.headers, this.bytes);

  /// GET, POST, ...
  final String method;

  /// The full URL.
  final Uri url;

  /// The headers sent, lower-case names.
  final Map<String, String> headers;

  /// The body bytes.
  final List<int> bytes;

  /// The body as text.
  String get text => utf8.decode(bytes);

  /// The body as JSON.
  Object? get json => bytes.isEmpty ? null : jsonDecode(text);

  @override
  String toString() => '$method ${url.path}';
}

/// What a fake route answers.
final class FakeResponse {
  FakeResponse._(this._kind, this.status, this.headers, this.body, this.delay);

  /// A JSON answer.
  factory FakeResponse.json(
    Object? body, {
    int status = 200,
    Map<String, String> headers = const {},
    Duration delay = Duration.zero,
  }) => FakeResponse._(
    _Kind.answer,
    status,
    {'content-type': 'application/json; charset=utf-8', ...headers},
    utf8.encode(jsonEncode(body)),
    delay,
  );

  /// A text answer.
  factory FakeResponse.text(
    String body, {
    int status = 200,
    Map<String, String> headers = const {},
    Duration delay = Duration.zero,
  }) => FakeResponse._(
    _Kind.answer,
    status,
    {'content-type': 'text/plain; charset=utf-8', ...headers},
    utf8.encode(body),
    delay,
  );

  /// A raw answer.
  factory FakeResponse.bytes(
    List<int> body, {
    int status = 200,
    Map<String, String> headers = const {},
    Duration delay = Duration.zero,
  }) => FakeResponse._(_Kind.answer, status, headers, body, delay);

  /// The server cannot be reached.
  factory FakeResponse.offline({Duration delay = Duration.zero}) =>
      FakeResponse._(_Kind.offline, 0, const {}, const [], delay);

  final _Kind _kind;

  /// The status code.
  final int status;

  /// The headers.
  final Map<String, String> headers;

  /// The body.
  final List<int> body;

  /// Time before the answer (cancellation and timeouts apply meanwhile).
  final Duration delay;
}

enum _Kind { answer, offline }

/// Answers a [FakeRequest].
typedef FakeHandler = FutureOr<FakeResponse> Function(FakeRequest request);

/// A [Transport] for tests (FR-53).
///
/// ```dart
/// final fake = FakeTransport()
///   ..on('GET', '/me', (_) => FakeResponse.json({'name': 'Ana'}));
/// final net = Net(baseUrl: 'https://api.test', transport: fake);
/// ```
final class FakeTransport implements Transport {
  /// Creates a transport with no routes; add them with [on].
  FakeTransport();

  final List<(String, RegExp, FakeHandler)> _routes = [];

  /// Every request received, in order.
  final List<FakeRequest> requests = [];

  /// Whether [close] was called.
  bool closed = false;

  /// Answers [method] (or `*`) on [path] with [handler]. In [path], `*`
  /// matches one segment and `**` the rest. Later routes win.
  void on(String method, String path, FakeHandler handler) {
    final pattern = RegExp(
      '^${RegExp.escape(path).replaceAll(r'\*\*', '.*').replaceAll(r'\*', '[^/]*')}\$',
    );
    _routes.insert(0, (method.toUpperCase(), pattern, handler));
  }

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    final bytes = <int>[];
    final body = request.body;
    if (body != null) {
      await for (final chunk in body) {
        bytes.addAll(chunk);
      }
    }
    final received = FakeRequest._(
      request.method,
      request.url,
      Map.unmodifiable(request.headers),
      bytes,
    );
    requests.add(received);
    final route = _routes.where(
      (r) =>
          (r.$1 == '*' || r.$1 == request.method) &&
          r.$2.hasMatch(request.url.path),
    );
    final answer = route.isEmpty
        ? FakeResponse.text('no fake route', status: 404)
        : await route.first.$3(received);
    if (answer.delay > Duration.zero) {
      var aborted = false;
      // A Timer (not Future.delayed) so an abort can cancel it and leave no
      // pending timer behind in widget tests.
      final done = Completer<void>();
      final timer = Timer(answer.delay, () {
        if (!done.isCompleted) done.complete();
      });
      unawaited(
        request.abort.then((_) {
          aborted = true;
          timer.cancel();
          if (!done.isCompleted) done.complete();
        }),
      );
      await done.future;
      if (aborted) throw NetCancelled(request.method, request.url);
    }
    if (answer._kind == _Kind.offline) {
      throw NetOffline(request.method, request.url, 'fake offline');
    }
    return TransportResponse(
      status: answer.status,
      headers: {
        for (final e in answer.headers.entries) e.key.toLowerCase(): e.value,
      },
      body: Stream.value(answer.body),
      contentLength: answer.body.length,
    );
  }

  @override
  void close() => closed = true;
}
