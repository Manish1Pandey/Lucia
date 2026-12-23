import 'dart:async';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

import 'package:lucia_net/lucia_net.dart';

/// The default carrier in the browser: `fetch` with an `AbortController`,
/// the response body read as it arrives through a `ReadableStream` reader.
/// Only what gRPC-Web needs (no upload progress, no XHR), so web builds
/// stay small.
Transport defaultWebHttp({required bool withCredentials}) =>
    _Fetch(withCredentials);

final class _Fetch implements Transport {
  _Fetch(this._withCredentials);

  final bool _withCredentials;
  final Set<void Function()> _inFlight = {};
  bool _closed = false;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    final url = request.url;
    if (_closed) throw NetOffline('POST', url, 'the transport is closed');
    final controller = _AbortController();
    var stopped = false;
    void stop() {
      if (stopped) return;
      stopped = true;
      controller.abort();
    }

    _inFlight.add(stop);
    unawaited(request.abort.then((_) => stop()));
    final source = request.body;
    final bytes = source == null
        ? null
        : await source.fold<BytesBuilder>(
            BytesBuilder(copy: false),
            (all, chunk) => all..add(chunk),
          );
    if (stopped) {
      _inFlight.remove(stop);
      throw NetCancelled(request.method, url);
    }
    final headers = JSObject();
    for (final MapEntry(:key, :value) in request.headers.entries) {
      headers[key] = value.toJS;
    }
    final init = JSObject()
      ..['method'] = request.method.toJS
      ..['headers'] = headers
      ..['credentials'] = (_withCredentials ? 'include' : 'same-origin').toJS
      ..['signal'] = controller.signal;
    if (bytes != null && bytes.isNotEmpty) {
      init['body'] = bytes.takeBytes().toJS;
    }

    final _Response response;
    try {
      response = await _fetch(url.toString().toJS, init).toDart;
    } catch (error) {
      _inFlight.remove(stop);
      if (stopped) throw NetCancelled(request.method, url);
      throw NetOffline(request.method, url, '$error', cause: error);
    }
    final out = <String, String>{};
    response.headers.forEach(
      ((JSString value, JSString name) {
        final key = name.toDart.toLowerCase();
        final previous = out[key];
        out[key] = previous == null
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
            if (stopped) throw NetCancelled(request.method, url);
            throw NetOffline(request.method, url, '$error', cause: error);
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
        if (!finished) reader.cancel().toDart.ignore();
      }
    }

    return TransportResponse(
      status: response.status,
      headers: out,
      body: read(),
    );
  }

  @override
  void close() {
    _closed = true;
    for (final stop in [..._inFlight]) {
      stop();
    }
    _inFlight.clear();
  }
}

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
