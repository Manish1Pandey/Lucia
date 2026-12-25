import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'body.dart';
import 'errors.dart';
import 'transport.dart';

/// No native engine in the browser.
void setNativeSockets(bool on) {}

/// The `HttpTransport` engine in the browser.
///
/// - `fetch` with an `AbortController`: the response body streams through a
///   `ReadableStream` reader, so download progress follows the bytes.
/// - `XMLHttpRequest` when the call reports upload progress: its
///   `upload.onprogress` counts the bytes that really went out.
final class PlatformClient {
  /// The browser client. Browsers set their own connect timeout, so
  /// [connectTimeout] has no effect; [withCredentials] sends cookies on
  /// cross-origin requests.
  /// [connectTimeout] and [allowHttpsToHttpRedirect] have no effect here:
  /// the browser decides both.
  PlatformClient({
    Duration? connectTimeout,
    bool withCredentials = false,
    bool allowHttpsToHttpRedirect = false,
  }) : _withCredentials = withCredentials;

  /// There is no client object to wrap on web (`httpTransportWith` lives in
  /// `package:lucia_net/io.dart`, which needs `dart:io`).
  factory PlatformClient.wrap(
    Object client, {
    bool allowHttpsToHttpRedirect = false,
  }) => throw UnsupportedError('httpTransportWith needs dart:io');

  final bool _withCredentials;
  bool _closed = false;
  final Set<void Function()> _inFlight = {};

  /// Sends [request]; completes when the status and headers arrive.
  Future<TransportResponse> send(TransportRequest request) async {
    if (_closed) {
      throw NetOffline(request.method, request.url, 'the transport is closed');
    }
    final body = request.body;
    if (body is ProgressBody) return _sendXhr(request, body);
    return _sendFetch(request);
  }

  /// Aborts calls in flight; later calls fail with `NetOffline`.
  void close() {
    _closed = true;
    for (final abort in [..._inFlight]) {
      abort();
    }
    _inFlight.clear();
  }

  Future<TransportResponse> _sendFetch(TransportRequest request) async {
    final method = request.method;
    final url = request.url;
    final controller = _AbortController();
    var stopped = false;
    void stop() {
      stopped = true;
      controller.abort();
    }

    _inFlight.add(stop);
    unawaited(request.abort.then((_) => stop()));

    final body = request.body;
    final bytes = body == null ? null : await _collect(body);
    if (stopped) {
      _inFlight.remove(stop);
      throw NetCancelled(method, url);
    }

    final init = JSObject()
      ..['method'] = method.toJS
      ..['headers'] = _headers(request.headers)
      ..['redirect'] = 'follow'.toJS
      ..['credentials'] = (_withCredentials ? 'include' : 'same-origin').toJS
      ..['signal'] = controller.signal;
    if (bytes != null && bytes.isNotEmpty) init['body'] = bytes.toJS;

    final _Response response;
    try {
      response = await _fetch(url.toString().toJS, init).toDart;
    } catch (error) {
      _inFlight.remove(stop);
      if (stopped) throw NetCancelled(method, url);
      // fetch rejects only for network failures (a TypeError) and aborts.
      throw NetOffline(method, url, _describe(error), cause: error);
    }

    final headers = <String, String>{};
    response.headers.forEach(
      ((JSString value, JSString name) {
        final key = name.toDart.toLowerCase();
        final previous = headers[key];
        headers[key] = previous == null
            ? value.toDart
            : '$previous,${value.toDart}';
      }).toJS,
    );

    final stream = response.body;
    Stream<List<int>> read() async* {
      if (stream == null) {
        _inFlight.remove(stop);
        return;
      }
      final reader = stream.getReader();
      var finished = false;
      try {
        while (true) {
          final _ReadResult chunk;
          try {
            chunk = await reader.read().toDart;
          } catch (error) {
            finished = true;
            if (stopped) throw NetCancelled(method, url);
            throw NetOffline(method, url, _describe(error), cause: error);
          }
          if (chunk.done) {
            finished = true;
            return;
          }
          final value = chunk.value;
          if (value != null) yield value.toDart;
        }
      } finally {
        _inFlight.remove(stop);
        // The listener left early: release the connection.
        if (!finished) unawaited(_ignore(reader.cancel().toDart));
      }
    }

    return TransportResponse(
      status: response.status,
      headers: headers,
      body: read(),
      contentLength: _length(headers),
    );
  }

  Future<TransportResponse> _sendXhr(
    TransportRequest request,
    ProgressBody body,
  ) async {
    final method = request.method;
    final url = request.url;
    final xhr = _Xhr();
    var stopped = false;
    var opened = false;
    void stop() {
      if (stopped) return;
      stopped = true;
      if (opened) xhr.abort();
    }

    _inFlight.add(stop);
    unawaited(request.abort.then((_) => stop()));

    final bytes = await _collect(body.source);
    if (stopped) {
      _inFlight.remove(stop);
      throw NetCancelled(method, url);
    }

    final head = Completer<TransportResponse>();
    final out = StreamController<List<int>>();
    void fail(NetError error) {
      _inFlight.remove(stop);
      if (!head.isCompleted) {
        head.completeError(error);
      } else if (!out.isClosed) {
        out
          ..addError(error)
          ..close();
      }
    }

    void respond() {
      if (head.isCompleted) return;
      final headers = _parseHeaders(xhr.getAllResponseHeaders().toDart);
      head.complete(
        TransportResponse(
          status: xhr.status,
          headers: headers,
          body: out.stream,
          contentLength: _length(headers),
        ),
      );
    }

    xhr.open(method.toJS, url.toString().toJS);
    opened = true;
    xhr
      ..responseType = 'arraybuffer'.toJS
      ..withCredentials = _withCredentials;
    for (final MapEntry(:key, :value) in request.headers.entries) {
      if (_forbidden(key)) continue;
      xhr.setRequestHeader(key.toJS, value.toJS);
    }
    xhr.upload
      ..onprogress = ((_ProgressEvent event) {
        body.report(event.loaded);
      }).toJS
      ..onload = ((JSObject _) {
        body.report(body.total);
      }).toJS;
    xhr
      ..onreadystatechange = ((JSObject _) {
        // 2: HEADERS_RECEIVED. The whole body has gone out by then.
        if (xhr.readyState >= 2 && xhr.status != 0) {
          body.report(body.total);
          respond();
        }
      }).toJS
      ..onload = ((JSObject _) {
        _inFlight.remove(stop);
        body.report(body.total);
        respond();
        final response = xhr.response;
        if (response != null && !out.isClosed) {
          out.add((response as JSArrayBuffer).toDart.asUint8List());
        }
        if (!out.isClosed) unawaited(out.close());
      }).toJS
      ..onerror = ((JSObject _) {
        fail(
          stopped
              ? NetCancelled(method, url)
              : NetOffline(method, url, 'XMLHttpRequest failed'),
        );
      }).toJS
      ..onabort = ((JSObject _) {
        fail(NetCancelled(method, url));
      }).toJS;
    out.onCancel = () {
      // The listener left early: drop the connection.
      if (xhr.readyState != 4) stop();
    };

    xhr.send(bytes.isEmpty ? null : bytes.toJS);
    if (bytes.isEmpty) body.report(0);
    return head.future;
  }
}

/// Reads [body] into one list.
Future<Uint8List> _collect(Stream<List<int>> body) async {
  final builder = BytesBuilder(copy: false);
  await body.forEach(builder.add);
  return builder.takeBytes();
}

Future<void> _ignore(Future<Object?> work) async {
  try {
    await work;
  } on Object {
    // Nothing to report: the call has ended.
  }
}

String _describe(Object error) {
  if (error is JSObject) {
    final message = error['message'];
    if (message != null && message.isA<JSString>()) {
      return (message as JSString).toDart;
    }
  }
  return '$error';
}

/// The body length from the headers. Null when unknown, or when the
/// browser decodes a compressed body (the header counts compressed bytes).
int? _length(Map<String, String> headers) {
  final encoding = headers['content-encoding'];
  if (encoding != null && encoding != 'identity') return null;
  final value = headers['content-length'];
  return value == null ? null : int.tryParse(value.trim());
}

JSObject _headers(Map<String, String> headers) {
  final out = JSObject();
  for (final MapEntry(:key, :value) in headers.entries) {
    if (_forbidden(key)) continue;
    out[key] = value.toJS;
  }
  return out;
}

Map<String, String> _parseHeaders(String raw) {
  final headers = <String, String>{};
  for (final line in raw.split('\r\n')) {
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    final key = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    final previous = headers[key];
    headers[key] = previous == null ? value : '$previous,$value';
  }
  return headers;
}

/// Headers the browser sets itself and refuses from scripts (Fetch spec,
/// "forbidden request-header"). Skipped instead of logging a refusal.
bool _forbidden(String name) {
  final key = name.toLowerCase();
  return _forbiddenNames.contains(key) ||
      key.startsWith('proxy-') ||
      key.startsWith('sec-');
}

const _forbiddenNames = {
  'accept-charset',
  'accept-encoding',
  'access-control-request-headers',
  'access-control-request-method',
  'connection',
  'content-length',
  'cookie',
  'cookie2',
  'date',
  'dnt',
  'expect',
  'host',
  'keep-alive',
  'origin',
  'referer',
  'te',
  'trailer',
  'transfer-encoding',
  'upgrade',
  'via',
};

// The browser APIs used, through dart:js_interop only.

@JS('fetch')
external JSPromise<_Response> _fetch(JSString url, JSObject init);

@JS('AbortController')
extension type _AbortController._(JSObject _) implements JSObject {
  external _AbortController();
  external JSObject get signal;
  external void abort();
}

extension type _Response._(JSObject _) implements JSObject {
  external int get status;
  external _Headers get headers;
  external _ReadableStream? get body;
}

extension type _Headers._(JSObject _) implements JSObject {
  external void forEach(JSFunction callback);
}

extension type _ReadableStream._(JSObject _) implements JSObject {
  external _Reader getReader();
}

extension type _Reader._(JSObject _) implements JSObject {
  external JSPromise<_ReadResult> read();
  external JSPromise<JSAny?> cancel();
}

extension type _ReadResult._(JSObject _) implements JSObject {
  external bool get done;
  external JSUint8Array? get value;
}

@JS('XMLHttpRequest')
extension type _Xhr._(JSObject _) implements JSObject {
  external _Xhr();
  external void open(JSString method, JSString url);
  external void setRequestHeader(JSString name, JSString value);
  external set responseType(JSString value);
  external set withCredentials(bool value);
  external _XhrUpload get upload;
  external int get readyState;
  external int get status;
  external JSAny? get response;
  external JSString getAllResponseHeaders();
  external void send(JSAny? body);
  external void abort();
  external set onreadystatechange(JSFunction? handler);
  external set onload(JSFunction? handler);
  external set onerror(JSFunction? handler);
  external set onabort(JSFunction? handler);
}

extension type _XhrUpload._(JSObject _) implements JSObject {
  external set onprogress(JSFunction? handler);
  external set onload(JSFunction? handler);
}

extension type _ProgressEvent._(JSObject _) implements JSObject {
  external int get loaded;
}
