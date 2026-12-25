import 'dart:async';
import 'dart:io';

import 'engine_io.dart';
import 'native_connect.dart'
    if (dart.library.js_interop) 'native_connect_stub.dart';
import 'errors.dart';
import 'transport.dart';

/// Turns the native engine for plain `http` on or off (see
/// `HttpTransport.useNativeSockets`).
void setNativeSockets(bool on) => nativeConnectHook = on ? connectNative : null;

/// The `HttpTransport` engine on `dart:io` (Android, iOS, desktop, server).
///
/// By default it runs on Lucia's own HTTP/1.1 client ([HttpEngine]). When
/// `HttpOverrides` are in place (Flutter widget tests, a debugging proxy
/// or certificate override set with `HttpOverrides.global`), it runs on
/// `HttpClient` instead, so those overrides keep working; a request made
/// while overrides are in place uses `HttpClient` even on a client made
/// before they were set. Redirects keep the same rules on both: see
/// [HttpEngine].
final class PlatformClient {
  /// A new client with [connectTimeout]. [withCredentials] is a web
  /// setting and has no effect here. [allowHttpsToHttpRedirect] lets a
  /// redirect go from `https` to `http` (refused by default). [context] is
  /// the TLS context (internal, for tests).
  PlatformClient({
    Duration? connectTimeout,
    bool withCredentials = false,
    bool allowHttpsToHttpRedirect = false,
    SecurityContext? context,
  }) : _engine = HttpOverrides.current == null
           ? HttpEngine(
               connectTimeout: connectTimeout,
               context: context,
               allowHttpsToHttpRedirect: allowHttpsToHttpRedirect,
             )
           : null,
       _connectTimeout = connectTimeout,
       _allowHttpsToHttpRedirect = allowHttpsToHttpRedirect;

  /// Runs on [client], which must be a `dart:io` `HttpClient`. Redirects
  /// keep the [HttpEngine] rules; [allowHttpsToHttpRedirect] lets one go
  /// from `https` to plain `http`.
  PlatformClient.wrap(Object client, {bool allowHttpsToHttpRedirect = false})
    : _engine = null,
      _connectTimeout = null,
      _allowHttpsToHttpRedirect = allowHttpsToHttpRedirect,
      _client = client as HttpClient;

  final HttpEngine? _engine;
  final Duration? _connectTimeout;
  final bool _allowHttpsToHttpRedirect;
  HttpClient? _client;
  HttpClient get _http =>
      _client ??= HttpClient()..connectionTimeout = _connectTimeout;
  bool _closed = false;

  /// Whether requests go through Lucia's own client (for tests).
  bool get usesEngine => _engine != null;

  /// Sends [request]; completes when the status and headers arrive.
  ///
  /// `HttpOverrides` are checked on every request (one zone lookup), not
  /// only when the client is made: overrides set later, or a zone with its
  /// own (`HttpOverrides.runWithHttpOverrides`), send through `HttpClient`
  /// so a proxy or certificate override set there is never bypassed.
  Future<TransportResponse> send(TransportRequest request) {
    final engine = _engine;
    return engine == null || HttpOverrides.current != null
        ? _sendHttpClient(request)
        : _sendEngine(engine, request);
  }

  Future<TransportResponse> _sendEngine(
    HttpEngine engine,
    TransportRequest request,
  ) async {
    final method = request.method;
    final url = request.url;
    if (_closed) {
      throw NetOffline(method, url, 'the transport is closed');
    }
    var stopped = false;
    void Function()? stop;
    void Function()? closeSocket;
    unawaited(
      request.abort.then((_) {
        if (stopped) return;
        stopped = true;
        // The caller hears of the stop first (Net fails its future in this
        // turn); the socket is closed in the very next microtask, before
        // the attempt's own frames unwind, so the server still sees the
        // close at once. The close is a message to the I/O thread that
        // takes ~8-10 us on this thread: done before the caller resumes,
        // it alone would double the time until the call fails. The
        // connection's bookkeeping runs a few microtasks later.
        final close = closeSocket;
        if (close != null) scheduleMicrotask(close);
        final abort = stop;
        if (abort != null) _afterHops(_closeHops, abort);
      }),
    );
    void onAbort(void Function() abort) {
      if (stopped) {
        abort();
      } else {
        stop = abort;
      }
    }

    Object mapped(Object error) {
      if (stopped) return NetCancelled(method, url);
      if (error is NetError) return error;
      if (_isConnectionError(error)) {
        return NetOffline(method, url, '$error', cause: error);
      }
      return error;
    }

    try {
      final response = await engine.send(
        method,
        url,
        request.headers,
        request.body,
        request.contentLength,
        onAbort,
        mapped,
        onSocket: (close) => closeSocket = close,
      );
      if (stopped) {
        stop?.call();
        throw NetCancelled(method, url);
      }
      return TransportResponse(
        status: response.status,
        headers: response.headers,
        body: response.body,
        contentLength: response.contentLength,
      );
    } catch (error, stack) {
      final result = mapped(error);
      if (identical(result, error)) rethrow;
      Error.throwWithStackTrace(result, stack);
    }
  }

  Future<TransportResponse> _sendHttpClient(TransportRequest request) async {
    final method = request.method;
    final url = request.url;
    if (_closed) {
      throw NetOffline(method, url, 'the transport is closed');
    }

    // Two phases. Until the response arrives, HttpClientRequest.abort
    // destroys the socket. After that the SDK ignores it, so the response is
    // released here: its subscription is cancelled, which destroys the
    // connection (the server sees it close).
    HttpClientRequest? out;
    var stopped = false;
    void Function() onStop = () => out?.abort(NetCancelled(method, url));
    unawaited(
      request.abort.then((_) {
        if (stopped) return;
        stopped = true;
        onStop();
      }),
    );

    Object mapped(Object error) {
      if (stopped) return NetCancelled(method, url);
      if (error is NetError) return error;
      if (_isConnectionError(error)) {
        return NetOffline(method, url, '$error', cause: error);
      }
      return error;
    }

    // Redirects are followed here, not by HttpClient, so they keep the
    // same rules as HttpEngine: no https -> http unless allowed, only
    // HttpEngine.crossOriginHeaders go to another origin, 303 -> GET.
    var currentMethod = method;
    var currentUrl = url;
    var currentHeaders = request.headers;
    var currentBody = request.body;
    var currentLength = request.contentLength;
    HttpClientResponse response;
    try {
      for (var redirects = 0; ; redirects++) {
        onStop = () => out?.abort(NetCancelled(method, url));
        final opened = await _http.openUrl(currentMethod, currentUrl);
        out = opened;
        if (stopped) {
          opened.abort(NetCancelled(method, url));
          throw NetCancelled(method, url);
        }
        opened
          ..followRedirects = false
          ..persistentConnection = true;
        // Only a known length is set: -1 would switch on chunked encoding
        // even for a request without a body.
        if (currentLength case final length?) {
          opened.contentLength = length;
        }
        for (final MapEntry(:key, :value) in currentHeaders.entries) {
          // Framing is the client's own: a caller's header is ignored.
          final lower = key.toLowerCase();
          if (lower == 'content-length' || lower == 'transfer-encoding') {
            continue;
          }
          opened.headers.set(key, value, preserveHeaderCase: true);
        }
        final body = currentBody;
        if (body != null) {
          try {
            await opened.addStream(body);
          } catch (error, stack) {
            // The body failed (or the connection did while sending it):
            // close the socket rather than send a truncated request.
            opened.abort(error, stack);
            rethrow;
          }
        }
        response = await opened.close();
        final status = response.statusCode;
        final location = response.headers.value('location');
        final follow =
            location != null &&
            (status == 303 ||
                ((status == 301 ||
                        status == 302 ||
                        status == 307 ||
                        status == 308) &&
                    (currentMethod == 'GET' || currentMethod == 'HEAD')));
        if (!follow) break;
        // The redirect's own body is read and dropped, so the connection
        // can be used again. A stop meanwhile ends the wait at once.
        final drained = Completer<void>();
        final sub = response.listen(
          null,
          onDone: () {
            if (!drained.isCompleted) drained.complete();
          },
          onError: (Object error, StackTrace stack) {
            if (!drained.isCompleted) drained.completeError(error, stack);
          },
          cancelOnError: true,
        );
        onStop = () {
          unawaited(sub.cancel());
          if (!drained.isCompleted) {
            drained.completeError(NetCancelled(method, url));
          }
        };
        if (stopped) onStop();
        await drained.future;
        if (redirects >= HttpEngine.maxRedirects) {
          throw HttpException('Redirect limit exceeded', uri: currentUrl);
        }
        final next = currentUrl.resolve(location);
        if (next.scheme != 'http' && next.scheme != 'https') {
          throw HttpException('Redirect to an unsupported scheme', uri: next);
        }
        if (currentUrl.scheme == 'https' &&
            next.scheme == 'http' &&
            !_allowHttpsToHttpRedirect) {
          throw HttpException('Redirect from https to http refused', uri: next);
        }
        if (status == 303 && currentMethod != 'HEAD') {
          currentMethod = 'GET';
          currentBody = null;
          currentLength = null;
          currentHeaders = {
            for (final MapEntry(:key, :value) in currentHeaders.entries)
              if (key.toLowerCase() != 'content-type') key: value,
          };
        }
        if (next.host != currentUrl.host ||
            next.port != currentUrl.port ||
            next.scheme != currentUrl.scheme) {
          currentHeaders = {
            for (final MapEntry(:key, :value) in currentHeaders.entries)
              if (HttpEngine.crossOriginHeaders.contains(key.toLowerCase()))
                key: value,
          };
        }
        currentUrl = next;
      }
    } catch (error, stack) {
      final result = mapped(error);
      if (identical(result, error)) rethrow;
      Error.throwWithStackTrace(result, stack);
    }

    final headers = <String, String>{};
    response.headers.forEach((name, values) {
      // Names arrive lower case from dart:io.
      headers[name] = values.length == 1
          ? values[0].trimRight()
          : values.map((v) => v.trimRight()).join(',');
    });

    final body = _Body(response, mapped, NetCancelled(method, url));
    onStop = body.abort;
    if (stopped) body.abort();

    return TransportResponse(
      status: response.statusCode,
      headers: headers,
      body: body,
      // -1 when unknown, or when the body is gzip that HttpClient decodes.
      contentLength: response.contentLength < 0 ? null : response.contentLength,
    );
  }

  /// Closes the client and every connection, aborting calls in flight.
  void close() {
    _closed = true;
    _engine?.close();
    _client?.close(force: true);
  }
}

/// Microtask hops between failing a stopped call and closing its socket:
/// enough for the error to pass Net's few async frames to the caller.
const _closeHops = 8;

/// Runs [action] after [hops] microtasks.
void _afterHops(int hops, void Function() action) {
  if (hops <= 0) {
    action();
  } else {
    scheduleMicrotask(() => _afterHops(hops - 1, action));
  }
}

/// Whether [error] means the server could not be reached.
bool _isConnectionError(Object error) =>
    error is SocketException ||
    error is HandshakeException ||
    error is HttpException;

/// The response body, read straight from the `HttpClientResponse`: one
/// subscription, no controller in between. [abort] destroys the connection
/// and ends the listener's stream with the cancel error.
final class _Body extends Stream<List<int>> {
  _Body(this._response, this._mapped, this._cancelled);

  final HttpClientResponse _response;
  final Object Function(Object error) _mapped;
  final NetCancelled _cancelled;

  StreamSubscription<List<int>>? _source;
  Function? _onError;
  void Function()? _onDone;
  bool _listened = false;
  bool _cancelOnError = false;
  bool _aborted = false;
  bool _ended = false;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    if (_listened) throw StateError('The body was already listened to.');
    _listened = true;
    if (_aborted) {
      return Stream<List<int>>.error(_cancelled).listen(
        onData,
        onError: onError,
        onDone: onDone,
        cancelOnError: cancelOnError,
      );
    }
    _onError = onError;
    _onDone = onDone;
    final stopOnError = _cancelOnError = cancelOnError ?? false;
    _source = _response.listen(
      onData,
      onError: (Object error, StackTrace stack) {
        if (stopOnError) _end();
        _deliver(_mapped(error), stack);
      },
      onDone: () {
        _end();
        _onDone?.call();
      },
      cancelOnError: cancelOnError,
    );
    return _Subscription(this);
  }

  void _end() {
    _ended = true;
    _source = null;
  }

  void _deliver(Object error, StackTrace stack) {
    final handler = _onError;
    if (handler is void Function(Object, StackTrace)) {
      handler(error, stack);
    } else if (handler is void Function(Object)) {
      handler(error);
    } else {
      Zone.current.handleUncaughtError(error, stack);
    }
  }

  /// Stops reading: the connection is destroyed (the server sees it
  /// close) and a listener gets [_cancelled], then done.
  void abort() {
    if (_aborted || _ended) return;
    _aborted = true;
    if (_source != null) {
      unawaited(_source?.cancel());
      _source = null;
      _ended = true;
      _deliver(_cancelled, StackTrace.current);
      // An error ends a cancel-on-error subscription: no done event then.
      if (!_cancelOnError) _onDone?.call();
    } else if (!_listened) {
      unawaited(_response.listen(null, onError: (_, _) {}).cancel());
    }
  }
}

/// The listener's handle on a [_Body]: a cancel by the listener ends it,
/// so a later abort does not call its handlers.
final class _Subscription implements StreamSubscription<List<int>> {
  _Subscription(this._body);

  final _Body _body;

  StreamSubscription<List<int>>? get _source => _body._source;

  @override
  Future<void> cancel() {
    final cancelled = _body._source?.cancel();
    _body._end();
    return cancelled ?? Future<void>.value();
  }

  @override
  void onData(void Function(List<int> data)? handleData) =>
      _source?.onData(handleData);

  @override
  void onError(Function? handleError) => _body._onError = handleError;

  @override
  void onDone(void Function()? handleDone) => _body._onDone = handleDone;

  @override
  void pause([Future<void>? resumeSignal]) => _source?.pause(resumeSignal);

  @override
  void resume() => _source?.resume();

  @override
  bool get isPaused => _source?.isPaused ?? false;

  @override
  Future<E> asFuture<E>([E? futureValue]) {
    final done = Completer<E>();
    _body
      .._onDone = (() => done.complete(futureValue as E))
      .._onError = (Object error, StackTrace stack) {
        unawaited(cancel());
        done.completeError(error, stack);
      };
    return done.future;
  }
}
