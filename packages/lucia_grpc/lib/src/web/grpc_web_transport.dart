import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

import '../status.dart';
import '../transport.dart';
import 'http_io.dart' if (dart.library.js_interop) 'http_web.dart';

/// How a gRPC-Web call is put on the wire.
enum GrpcWebMode {
  /// `application/grpc-web+proto`: binary frames, the smallest and fastest.
  binary,

  /// `application/grpc-web-text`: the same frames in base64, for proxies
  /// and older browsers that cannot stream binary bodies.
  text,
}

/// A [GrpcTransport] speaking gRPC-Web (FR-GRPC-30): one HTTP request per
/// call, so it runs in browsers, where HTTP/2 framing is out of reach.
///
/// Each call is sent through a `lucia_net` [Transport]. By default that is
/// the browser's `fetch` through `dart:js_interop` (conditional import on
/// `dart.library.js_interop`): an `AbortController` cancels, and the
/// response body streams through a `ReadableStream` reader. Off the web
/// (tests, servers behind a gRPC-Web proxy) it is `lucia_net`'s
/// `HttpTransport`.
/// Responses stream as they arrive; the trailers come from the trailer
/// frame (flag `0x80`) or, for a Trailers-Only answer, from the headers.
///
/// What a browser allows (the gRPC-Web protocol itself):
/// - unary and server-streaming calls: fully supported;
/// - client-streaming: the requests are collected and sent in one body
///   once the request stream ends, then the single answer arrives;
/// - bidi: the same, so requests and responses cannot interleave
///   (a browser cannot read a response while it is still sending).
///
/// Use it through [GrpcWebChannel]; build one by hand only to share a
/// [Transport] or to wrap it in a test double.
final class GrpcWebTransport implements GrpcTransport {
  /// Calls go to [baseUrl] joined with the method path
  /// (`https://api.shop.dev` + `/shop.Catalog/List`). [http] carries them;
  /// by default the browser's `fetch` (through `dart:js_interop`), and
  /// `lucia_net`'s `HttpTransport` off the web. [withCredentials] sends
  /// cookies on cross-origin calls. A default carrier is closed with this
  /// transport; one passed in is not.
  GrpcWebTransport(
    this.baseUrl, {
    this.mode = GrpcWebMode.binary,
    Transport? http,
    bool withCredentials = false,
  }) : _http = http ?? defaultWebHttp(withCredentials: withCredentials),
       _ownsHttp = http == null;

  /// Where calls go: the scheme, host, port and any path prefix.
  final Uri baseUrl;

  /// Binary or base64 text frames.
  final GrpcWebMode mode;

  final Transport _http;
  final bool _ownsHttp;
  final Cell<ChannelState> _state = Cell(ChannelState.idle);
  final Set<_WebStream> _open = {};
  Completer<void>? _drained;
  bool _closing = false;

  @override
  Readable<ChannelState> get state => _state;

  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) {
    final stream = _WebStream(this, path, metadata);
    if (_closing) {
      stream._fail(
        GrpcError(StatusCode.unavailable, 'the channel is shut down'),
      );
      return stream;
    }
    _open.add(stream);
    return stream;
  }

  void _ended(_WebStream stream) {
    _open.remove(stream);
    if (_closing && _open.isEmpty) _finish();
  }

  void _finish() {
    final drained = _drained;
    if (drained != null && !drained.isCompleted) {
      if (_ownsHttp) _http.close();
      _state.value = ChannelState.shutdown;
      drained.complete();
    }
  }

  @override
  Future<void> shutdown() {
    _closing = true;
    final drained = _drained ??= Completer<void>();
    if (_open.isEmpty) _finish();
    return drained.future;
  }

  @override
  Future<void> terminate() {
    _closing = true;
    _drained ??= Completer<void>();
    for (final stream in [..._open]) {
      stream.cancel();
    }
    _open.clear();
    _finish();
    return _drained!.future;
  }

  Uri _url(String path) {
    final base = baseUrl.path.endsWith('/')
        ? baseUrl.path.substring(0, baseUrl.path.length - 1)
        : baseUrl.path;
    return baseUrl.replace(path: '$base$path');
  }
}

/// Names the transport sets itself; app metadata cannot change them, and
/// browsers refuse some of them anyway.
const _reserved = {
  'content-type',
  'te',
  'user-agent',
  'host',
  'content-length',
  'connection',
  'accept',
};

final class _WebStream implements GrpcStream, GrpcMessageLimit {
  _WebStream(this._owner, this._path, this._metadata) {
    _headers.future.ignore();
    _trailers.future.ignore();
    _out = StreamController<GrpcMessage>(
      onPause: () {
        _paused = true;
        _body?.pause();
      },
      onResume: () {
        _paused = false;
        _body?.resume();
      },
      onCancel: () {
        if (!_done) cancel();
      },
    );
  }

  final GrpcWebTransport _owner;
  final String _path;
  final Map<String, String> _metadata;
  final List<GrpcMessage> _requests = [];
  final Completer<Map<String, String>> _headers = Completer();
  final Completer<Map<String, String>> _trailers = Completer();
  final Completer<void> _abort = Completer<void>.sync();
  late final StreamController<GrpcMessage> _out;
  StreamSubscription<List<int>>? _body;
  // Paused by the listener (not "no listener yet", which isPaused also
  // reports); applied to the body when it arrives.
  bool _paused = false;
  bool _sent = false;
  bool _done = false;
  int _maxMessage = 4 * 1024 * 1024;

  @override
  set maxMessageBytes(int value) => _maxMessage = value;
  bool _cancelled = false;

  @override
  Stream<GrpcMessage> get incoming => _out.stream;

  @override
  Future<Map<String, String>> get headers => _headers.future;

  @override
  Future<Map<String, String>> get trailers => _trailers.future;

  @override
  Future<void> send(GrpcMessage message) {
    if (_sent || _cancelled) {
      throw StateError('gRPC-Web: send() after closeSend() or cancel()');
    }
    // Already ended (the transport was shut down): the message is dropped
    // and [incoming] reports why, as the HTTP/2 transport does.
    if (_done) return Future<void>.value();
    _requests.add(message);
    return Future<void>.value();
  }

  @override
  void closeSend() {
    if (_sent || _done) return;
    _sent = true;
    unawaited(_go());
  }

  @override
  void cancel() {
    if (_done) return;
    _cancelled = true;
    if (!_abort.isCompleted) _abort.complete();
    _fail(GrpcError(StatusCode.cancelled, 'cancelled by the client'));
  }

  /// Ends the call with [error] on every channel still waiting.
  void _fail(GrpcError error) {
    if (_done) return;
    _done = true;
    _body?.cancel().ignore();
    if (!_headers.isCompleted) _headers.completeError(error);
    if (!_trailers.isCompleted) _trailers.completeError(error);
    if (!_out.isClosed) {
      _out
        ..addError(error)
        ..close();
    }
    _owner._ended(this);
  }

  void _end(Map<String, String> trailers) {
    if (_done) return;
    _done = true;
    if (!_headers.isCompleted) _headers.complete(trailers);
    if (!_trailers.isCompleted) _trailers.complete(trailers);
    if (!_out.isClosed) unawaited(_out.close());
    _owner._ended(this);
  }

  Future<void> _go() async {
    final text = _owner.mode == GrpcWebMode.text;
    final type = text
        ? 'application/grpc-web-text'
        : 'application/grpc-web+proto';
    final headers = <String, String>{
      for (final MapEntry(:key, :value) in _metadata.entries)
        if (!_reserved.contains(key.toLowerCase()) && !key.startsWith(':'))
          key: value,
      'content-type': type,
      'accept': type,
      'x-grpc-web': '1',
      // Browsers will not send a script's `user-agent`: the channel's goes
      // in `x-user-agent`, as grpc-web clients do.
      'x-user-agent': _metadata['user-agent'] ?? 'grpc-web-lucia',
    };
    final framed = _frame(_requests);
    _requests.clear();
    final List<int> body = text ? ascii.encode(base64.encode(framed)) : framed;

    final TransportResponse response;
    try {
      response = await _owner._http.send(
        TransportRequest(
          method: 'POST',
          url: _owner._url(_path),
          headers: headers,
          body: Stream.value(body),
          contentLength: body.length,
          abort: _abort.future,
        ),
      );
    } on NetCancelled {
      return _fail(GrpcError(StatusCode.cancelled, 'cancelled by the client'));
    } on NetError catch (error) {
      _owner._state.value = ChannelState.transientFailure;
      return _fail(
        GrpcError.full(StatusCode.unavailable, error.message, cause: error),
      );
    } on Object catch (error) {
      // A Transport may throw anything (a bad URL scheme, a custom
      // Transport's own bug): the call still ends, with the error.
      return _fail(GrpcError.full(StatusCode.internal, '$error', cause: error));
    }
    if (_done) {
      // Cancelled while the headers were on their way.
      response.body.listen(null).cancel().ignore();
      return;
    }
    _owner._state.value = ChannelState.ready;
    final head = {...response.headers, ':status': '${response.status}'};
    _headers.complete(head);
    final contentType = response.headers['content-type'] ?? '';
    final grpcBody =
        response.status == 200 &&
        contentType.startsWith('application/grpc-web');
    if (response.headers.containsKey('grpc-status') || !grpcBody) {
      // Trailers-Only (the status is in the headers), or not a gRPC-Web
      // answer at all: the channel maps `:status` and the content type.
      response.body.listen(null).cancel().ignore();
      return _end(head);
    }
    final reader = _Deframer(
      maxMessage: _maxMessage,
      textMode: contentType.startsWith('application/grpc-web-text'),
      onMessage: (message) {
        if (!_out.isClosed) _out.add(message);
      },
      onTrailers: _end,
    );
    _body = response.body.listen(
      (chunk) {
        try {
          reader.add(chunk);
        } on GrpcError catch (error) {
          _fail(error);
        } on FormatException catch (error) {
          _fail(GrpcError(StatusCode.internal, 'gRPC-Web: ${error.message}'));
        }
      },
      onError: (Object error) {
        if (_cancelled) return;
        _fail(
          GrpcError.full(
            StatusCode.unavailable,
            error is NetError ? error.message : 'gRPC-Web: $error',
            cause: error,
          ),
        );
      },
      onDone: () {
        if (_done) return;
        if (reader.midFrame) {
          return _fail(
            GrpcError(StatusCode.internal, 'gRPC-Web: body ended mid-frame'),
          );
        }
        // No trailer frame: the channel reports the missing status.
        _end(const {});
      },
      cancelOnError: true,
    );
    // Paused before the response arrived: hold the body back too.
    if (_paused && !_done) _body!.pause();
  }
}

/// The request body: each message behind its 5-byte prefix.
Uint8List _frame(List<GrpcMessage> messages) {
  var size = 0;
  for (final m in messages) {
    size += 5 + m.data.length;
  }
  final out = Uint8List(size);
  var at = 0;
  for (final m in messages) {
    final n = m.data.length;
    out[at] = m.compressed ? 1 : 0;
    out[at + 1] = n >> 24;
    out[at + 2] = (n >> 16) & 0xff;
    out[at + 3] = (n >> 8) & 0xff;
    out[at + 4] = n & 0xff;
    out.setRange(at + 5, at + 5 + n, m.data);
    at += 5 + n;
  }
  return out;
}

/// Splits a gRPC-Web response body into messages and the trailer frame,
/// whatever the chunk boundaries. In text mode it first undoes the base64
/// (which may be padded in the middle, one padded run per server write).
final class _Deframer {
  _Deframer({
    required this.maxMessage,
    required this.textMode,
    required this.onMessage,
    required this.onTrailers,
  });

  final int maxMessage;
  final bool textMode;
  final void Function(GrpcMessage message) onMessage;
  final void Function(Map<String, String> trailers) onTrailers;

  final Uint8List _head = Uint8List(5);
  int _headFill = 0;
  Uint8List? _payload;
  int _payloadFill = 0;
  String _textRest = '';
  bool _ended = false;

  /// Whether a frame (or base64 group) is only partly read.
  bool get midFrame =>
      _headFill > 0 || _payload != null || _textRest.isNotEmpty;

  void add(List<int> chunk) {
    if (_ended) return;
    if (textMode) {
      _addText(chunk);
    } else {
      _addBinary(chunk is Uint8List ? chunk : Uint8List.fromList(chunk));
    }
  }

  void _addText(List<int> chunk) {
    // Base64 characters only: line breaks and spaces some proxies add are
    // dropped (no RegExp, which would add to web builds).
    final text =
        _textRest +
        String.fromCharCodes([
          for (final c in chunk)
            if (c > 0x20 && c < 0x7f) c,
        ]);
    // Decode up to the end of each padded group, then the whole groups.
    var at = 0;
    while (at < text.length) {
      final pad = text.indexOf('=', at);
      var end = pad < 0 ? text.length - (text.length - at) % 4 : pad;
      if (pad >= 0) {
        // The padded group ends at the next multiple of 4 from `at`.
        end = at + ((pad - at) ~/ 4 + 1) * 4;
        if (end > text.length) break;
      }
      if (end <= at) break;
      _addBinary(base64.decode(text.substring(at, end)));
      at = end;
      if (_ended) return;
    }
    _textRest = text.substring(at);
  }

  void _addBinary(Uint8List chunk) {
    var at = 0;
    final length = chunk.length;
    while (at < length && !_ended) {
      final payload = _payload;
      if (payload == null) {
        if (_headFill == 0 && length - at >= 5) {
          // Fast path: the whole prefix, and maybe the payload, are here.
          final n = _length(chunk, at);
          final flags = chunk[at];
          _check(flags, n);
          if (length - at - 5 >= n) {
            _emit(flags, Uint8List.sublistView(chunk, at + 5, at + 5 + n));
            at += 5 + n;
            continue;
          }
          _head.setRange(0, 5, chunk, at);
          _headFill = 5;
          at += 5;
        } else {
          final take = _min(5 - _headFill, length - at);
          _head.setRange(_headFill, _headFill + take, chunk, at);
          _headFill += take;
          at += take;
          if (_headFill < 5) return;
        }
        final n = _length(_head, 0);
        _check(_head[0], n);
        if (n == 0) {
          _headFill = 0;
          _emit(_head[0], Uint8List(0));
          continue;
        }
        _payload = Uint8List(n);
        _payloadFill = 0;
        continue;
      }
      final take = _min(payload.length - _payloadFill, length - at);
      payload.setRange(_payloadFill, _payloadFill + take, chunk, at);
      _payloadFill += take;
      at += take;
      if (_payloadFill == payload.length) {
        _payload = null;
        _headFill = 0;
        _emit(_head[0], payload);
      }
    }
  }

  /// The largest trailer frame taken: 64 KiB, as HTTP/2's default
  /// `ConnectionOptions.maxHeaderListSize`.
  static const maxTrailers = 64 * 1024;

  /// Refuses a message over [maxMessage], or a trailer frame over
  /// [maxTrailers], from its prefix, before any of it is buffered.
  void _check(int flags, int n) {
    if (flags & 0x80 != 0) {
      if (n > maxTrailers) {
        _ended = true;
        throw GrpcError(
          StatusCode.resourceExhausted,
          'trailer frame of $n bytes, limit $maxTrailers',
        );
      }
      return;
    }
    if (n > maxMessage) {
      _ended = true;
      throw GrpcError(
        StatusCode.resourceExhausted,
        'response message of $n bytes, limit $maxMessage',
      );
    }
  }

  void _emit(int flags, Uint8List data) {
    if (flags & 0x80 != 0) {
      _ended = true;
      onTrailers(_parseTrailers(data));
      return;
    }
    onMessage(GrpcMessage(data, compressed: flags & 1 != 0));
  }

  static int _length(Uint8List b, int at) =>
      (b[at + 1] << 24) | (b[at + 2] << 16) | (b[at + 3] << 8) | b[at + 4];

  static int _min(int a, int b) => a < b ? a : b;
}

/// Parses a trailer frame's payload: HTTP/1-style `name: value` lines.
/// Names are lower-cased; repeated names are joined with `,`.
Map<String, String> _parseTrailers(List<int> block) {
  final out = <String, String>{};
  for (final line in latin1.decode(block).split('\r\n')) {
    final colon = line.indexOf(':');
    if (colon <= 0) continue;
    final name = line.substring(0, colon).trim().toLowerCase();
    final value = line.substring(colon + 1).trim();
    final previous = out[name];
    out[name] = previous == null ? value : '$previous,$value';
  }
  return out;
}
