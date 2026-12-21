import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'wire_io.dart';

/// Opens a plain `http` connection on the native engine (see
/// native_connect.dart), or null to use `dart:io` sockets. Set only through
/// `HttpTransport.useNativeSockets`, so an app that never opts in links
/// none of the native engine.
Future<WireBase?>? Function(
  Uri url,
  void Function(void Function() abort) onAbort,
  Duration? timeout,
)?
nativeConnectHook;

/// Lucia's own HTTP/1.1 client on `dart:io` sockets: the engine behind the
/// default `HttpTransport` on Android, iOS, desktop and server.
///
/// It does what `HttpClient` does for `lucia_net` (keep-alive pool per
/// host, TLS, chunked and fixed-length bodies, gzip, redirects for GET and
/// HEAD and after a 303, connect timeout, aborts that close the socket),
/// with far less work per request: one socket subscription per connection,
/// a byte-level response parser, body chunks handed on as views (no
/// copies), and no timer per request.
///
/// Redirects: a redirect from `https` to `http` is refused (an
/// [HttpException]) unless [allowHttpsToHttpRedirect] is set. When a
/// redirect goes to another origin (scheme, host or port), only
/// [crossOriginHeaders] go with it; every other header the caller set
/// (`authorization`, `cookie`, `x-api-key`, a custom token, `host`) stays
/// with the origin it was meant for.
///
/// Framing: the engine always writes its own `content-length` or
/// `transfer-encoding: chunked` (a caller's header of either name is
/// dropped) and checks that a fixed-length body sends exactly that many
/// bytes. Responses are parsed strictly (status line, header names, a
/// single `content-length` value, chunk endings, size limits); anything
/// else fails the call and closes the connection.
///
/// Internal to `lucia_net`.
final class HttpEngine {
  /// An engine; [context] is the TLS context (the platform's trusted roots
  /// when null).
  HttpEngine({
    this.connectTimeout,
    this.context,
    this.allowHttpsToHttpRedirect = false,
  });

  /// How long opening a connection may take.
  final Duration? connectTimeout;

  /// The TLS context for `https`.
  final SecurityContext? context;

  /// Whether a redirect may go from `https` to plain `http`.
  final bool allowHttpsToHttpRedirect;

  /// The headers a redirect to another origin keeps.
  static const crossOriginHeaders = {
    'accept',
    'accept-encoding',
    'accept-language',
    'cache-control',
    'content-language',
    'content-type',
    'pragma',
    'user-agent',
  };

  /// How long an unused connection stays open.
  static const idleTimeout = Duration(seconds: 15);

  /// Redirects followed before giving up.
  static const maxRedirects = 5;

  final Map<String, List<_Conn>> _idle = {};
  final Set<_Conn> _all = {};
  Timer? _sweep;
  bool _closed = false;

  static final String _userAgent = () {
    final version = Platform.version.split(' ').first.split('.');
    return 'Dart/${version[0]}.${version.length > 1 ? version[1] : '0'} '
        '(dart:io)';
  }();

  /// Sends a request and completes with the response head. [onAbort]
  /// receives the function that stops the exchange (destroying its socket)
  /// once one is under way; the caller calls it on cancel or timeout.
  /// [mapError] turns a failure while the body is read into what its
  /// listener gets. [onSocket], when given, receives a function that only
  /// closes the exchange's socket (the server sees the close at once; the
  /// bookkeeping is left to the `abort` function, called later), so a
  /// caller can close first and fail its call without waiting for the rest.
  Future<EngineResponse> send(
    String method,
    Uri url,
    Map<String, String> headers,
    Stream<List<int>>? body,
    int? contentLength,
    void Function(void Function() abort) onAbort,
    Object Function(Object error) mapError, {
    void Function(void Function() closeSocket)? onSocket,
  }) async {
    var currentMethod = method;
    var currentUrl = url;
    var currentHeaders = headers;
    var currentBody = body;
    var currentLength = contentLength;
    for (var redirects = 0; ; redirects++) {
      final response = await _sendOnce(
        currentMethod,
        currentUrl,
        currentHeaders,
        currentBody,
        currentLength,
        onAbort,
        mapError,
        onSocket,
      );
      final status = response.status;
      final location = response.headers['location'];
      final follow =
          location != null &&
          (status == 303 ||
              ((status == 301 ||
                      status == 302 ||
                      status == 307 ||
                      status == 308) &&
                  (currentMethod == 'GET' || currentMethod == 'HEAD')));
      if (!follow) return response;
      // The redirect's own body is read and dropped, so the connection can
      // be used again.
      await response.body.drain<void>();
      if (redirects >= maxRedirects) {
        throw HttpException('Redirect limit exceeded', uri: currentUrl);
      }
      final next = currentUrl.resolve(location);
      if (next.scheme != 'http' && next.scheme != 'https') {
        throw HttpException('Redirect to an unsupported scheme', uri: next);
      }
      if (currentUrl.scheme == 'https' &&
          next.scheme == 'http' &&
          !allowHttpsToHttpRedirect) {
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
        // Credentials and custom headers stay with the origin they were
        // meant for: only a safe allow-list goes on.
        currentHeaders = {
          for (final MapEntry(:key, :value) in currentHeaders.entries)
            if (crossOriginHeaders.contains(key.toLowerCase())) key: value,
        };
      }
      currentUrl = next;
    }
  }

  Future<EngineResponse> _sendOnce(
    String method,
    Uri url,
    Map<String, String> headers,
    Stream<List<int>>? body,
    int? contentLength,
    void Function(void Function() abort) onAbort,
    Object Function(Object error) mapError,
    void Function(void Function() closeSocket)? onSocket,
  ) async {
    if (_closed) throw const SocketException('The client is closed');
    final scheme = url.scheme;
    if (scheme != 'http' && scheme != 'https') {
      throw ArgumentError.value(url, 'url', 'Unsupported scheme');
    }
    final head = _requestHead(method, url, headers, body, contentLength);
    final key = '$scheme://${url.host}:${url.port}';
    // A pooled connection the server closed meanwhile fails before any
    // byte of the answer arrives. A request without a body that may be
    // sent twice is then sent once more on a new connection.
    final retryable = body == null && _idempotent.contains(method);
    while (true) {
      final pooled = _takeIdle(key);
      final conn = pooled ?? await _connect(key, url, onAbort);
      final exchange = _Exchange(method == 'HEAD', mapError);
      conn.start(exchange);
      // Only while this exchange owns the connection: once it is back in
      // the pool another request may be using it.
      // An upload still being written keeps the connection out of the
      // pool, so aborting it then is safe too.
      onAbort(() {
        if (identical(conn._current, exchange) ||
            identical(conn._writer, exchange)) {
          conn.destroy();
        }
      });
      onSocket?.call(() {
        if (identical(conn._current, exchange) ||
            identical(conn._writer, exchange)) {
          conn.closeSocket();
        }
      });
      try {
        conn.socket.add(head);
      } catch (error) {
        conn.destroy();
        if (!exchange.head.isCompleted) rethrow;
      }
      // The body is written while the answer is awaited: an early final
      // answer (413, 401) is returned at once and stops the upload.
      if (body != null) conn.upload(exchange, body, contentLength);
      try {
        return await exchange.head.future;
      } on _StaleConnection {
        if (pooled != null && retryable && !_closed) continue;
        throw const SocketException(
          'Connection closed before full header was received',
        );
      }
    }
  }

  static const _idempotent = {'GET', 'HEAD', 'PUT', 'DELETE', 'OPTIONS'};

  Uint8List _requestHead(
    String method,
    Uri url,
    Map<String, String> headers,
    Stream<List<int>>? body,
    int? contentLength,
  ) {
    // The method goes on the wire as is: it must be an RFC 9110 token.
    if (method.isEmpty) throw FormatException('Invalid method', method);
    for (var i = 0; i < method.length; i++) {
      final c = method.codeUnitAt(i);
      if (c >= 128 || _tchar[c] == 0) {
        throw FormatException('Invalid method', method);
      }
    }
    final out = StringBuffer(method)
      ..write(' ')
      ..write(url.path.isEmpty ? '/' : url.path);
    if (url.hasQuery) {
      out
        ..write('?')
        ..write(url.query);
    }
    out.write(' HTTP/1.1\r\n');
    var hasHost = false, hasAgent = false, hasEncoding = false, hasAuth = false;
    for (final MapEntry(:key, :value) in headers.entries) {
      _checkHeader(key, value);
      switch (key.length) {
        case 4 when _same(key, 'host'):
          hasHost = true;
        case 10 when _same(key, 'user-agent'):
          hasAgent = true;
        case 15 when _same(key, 'accept-encoding'):
          hasEncoding = true;
        case 13 when _same(key, 'authorization'):
          hasAuth = true;
        // The engine writes the body framing itself.
        case 14 when _same(key, 'content-length'):
          continue;
        case 17 when _same(key, 'transfer-encoding'):
          continue;
      }
      out
        ..write(key)
        ..write(': ')
        ..write(value)
        ..write('\r\n');
    }
    if (!hasHost) {
      final host = url.host.contains(':') ? '[${url.host}]' : url.host;
      out.write('host: $host');
      final port = url.port;
      if (!((url.scheme == 'http' && port == 80) ||
          (url.scheme == 'https' && port == 443))) {
        out.write(':$port');
      }
      out.write('\r\n');
    }
    if (!hasAgent) out.write('user-agent: $_userAgent\r\n');
    if (!hasEncoding) out.write('accept-encoding: gzip\r\n');
    if (!hasAuth && url.userInfo.isNotEmpty) {
      out.write(
        'authorization: Basic '
        '${base64.encode(utf8.encode(Uri.decodeComponent(url.userInfo)))}\r\n',
      );
    }
    if (body == null) {
      if (method == 'POST' || method == 'PUT' || method == 'PATCH') {
        out.write('content-length: 0\r\n');
      }
    } else if (contentLength != null) {
      if (contentLength < 0) {
        throw ArgumentError.value(contentLength, 'contentLength');
      }
      out.write('content-length: $contentLength\r\n');
    } else {
      out.write('transfer-encoding: chunked\r\n');
    }
    out.write('\r\n');
    final text = out.toString();
    // Header text is Latin-1; anything else is sent as UTF-8.
    for (var i = 0; i < text.length; i++) {
      if (text.codeUnitAt(i) > 0xff) return utf8.encode(text);
    }
    return latin1.encode(text);
  }

  static bool _same(String name, String lower) {
    if (name == lower) return true;
    return name.toLowerCase() == lower;
  }

  static void _checkHeader(String name, String value) {
    for (var i = 0; i < name.length; i++) {
      final c = name.codeUnitAt(i);
      if (c <= 32 || c >= 127 || c == 58) {
        throw FormatException('Invalid header name', name);
      }
    }
    for (var i = 0; i < value.length; i++) {
      final c = value.codeUnitAt(i);
      if (c == 13 || c == 10 || c == 0) {
        throw FormatException('Invalid header value', value);
      }
    }
  }

  /// 1 for the bytes RFC 9110 allows in a token (method, header name).
  static final Uint8List _tchar = () {
    final table = Uint8List(128);
    for (final c in "!#\$%&'*+-.^_`|~".codeUnits) {
      table[c] = 1;
    }
    for (var c = 48; c <= 57; c++) {
      table[c] = 1;
    }
    for (var c = 65; c <= 90; c++) {
      table[c] = 1;
      table[c + 32] = 1;
    }
    return table;
  }();

  static List<int> _chunk(List<int> data) {
    if (data.isEmpty) return const [];
    final size = ascii.encode('${data.length.toRadixString(16)}\r\n');
    return Uint8List(size.length + data.length + 2)
      ..setRange(0, size.length, size)
      ..setRange(size.length, size.length + data.length, data)
      ..[size.length + data.length] = 13
      ..[size.length + data.length + 1] = 10;
  }

  static final Uint8List _lastChunk = Uint8List.fromList(
    ascii.encode('0\r\n\r\n'),
  );

  _Conn? _takeIdle(String key) {
    final list = _idle[key];
    if (list == null) return null;
    while (list.isNotEmpty) {
      final conn = list.removeLast();
      if (!conn.dead) return conn;
    }
    return null;
  }

  Future<_Conn> _connect(
    String key,
    Uri url,
    void Function(void Function() abort) onAbort,
  ) async {
    final hook = nativeConnectHook;
    if (url.scheme == 'http' && hook != null) {
      final native = hook(url, onAbort, connectTimeout);
      if (native != null) {
        final socket = await native;
        if (socket != null) {
          if (_closed) {
            socket.destroy();
            throw const SocketException('The client is closed');
          }
          return _adopt(key, socket);
        }
        // The native engine cannot make this one: dart:io below.
      }
    }
    final task = await RawSocket.startConnect(url.host, url.port);
    // The TLS handshake runs on a socket of our own (not
    // RawSecureSocket.startConnect, whose cancel does nothing once the TCP
    // connection is up): a timeout or an abort during the handshake closes
    // it, so no half-open socket is left behind.
    // A handshake whose socket is closed under it may never complete:
    // [stopped] ends the wait.
    RawSocket? tcp;
    final stopped = Completer<RawSocket>()..future.ignore();
    void stop() {
      task.cancel();
      unawaited(tcp?.close());
      if (!stopped.isCompleted) {
        stopped.completeError(const SocketException('Connection aborted'));
      }
    }

    Future<RawSocket> open() async {
      final socket = tcp = await task.socket;
      if (stopped.isCompleted) {
        unawaited(socket.close());
        throw const SocketException('Connection aborted');
      }
      if (url.scheme != 'https') return socket;
      return Future.any([
        RawSecureSocket.secure(socket, host: url.host, context: context),
        stopped.future,
      ]);
    }

    onAbort(stop);
    final timeout = connectTimeout;
    final RawSocket raw;
    try {
      raw = timeout == null
          ? await open()
          : await open().timeout(
              timeout,
              onTimeout: () {
                stop();
                throw SocketException(
                  'Connection timed out after ${timeout.inMilliseconds} ms',
                  address: InternetAddress.tryParse(url.host),
                  port: url.port,
                );
              },
            );
    } catch (_) {
      stop();
      rethrow;
    }
    if (_closed) {
      unawaited(raw.close());
      throw const SocketException('The client is closed');
    }
    final socket = Wire(raw);
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } on Object {
      // Not every socket type takes it.
    }
    return _adopt(key, socket);
  }

  _Conn _adopt(String key, WireBase socket) {
    final conn = _Conn(this, key, socket);
    _all.add(conn);
    return conn;
  }

  void _release(_Conn conn) {
    if (_closed || conn.dead) {
      conn.destroy();
      return;
    }
    conn.idleSince = _sweepTicks;
    (_idle[conn.key] ??= []).add(conn);
    _sweep ??= Timer.periodic(const Duration(seconds: 5), (_) => _sweepIdle());
  }

  /// Sweeps so far. Idle time is counted in sweeps, not read from the wall
  /// clock, so simulated time (Flutter widget tests) closes idle
  /// connections and ends the sweep timer the same way real time does.
  int _sweepTicks = 0;

  /// A connection idle for more than this many sweeps (5 s apart) has been
  /// idle for at least [idleTimeout]: 15-20 s.
  static final _staleTicks = idleTimeout.inSeconds ~/ 5;

  void _sweepIdle() {
    _sweepTicks++;
    final limit = _sweepTicks - _staleTicks;
    // Destroying a connection takes it out of _idle, so the stale ones are
    // collected first and destroyed after the walk.
    final stale = <_Conn>[];
    _idle.removeWhere((_, list) {
      list.removeWhere((conn) {
        if (conn.dead) return true;
        if (conn.idleSince >= limit) return false;
        stale.add(conn);
        return true;
      });
      return list.isEmpty;
    });
    for (final conn in stale) {
      conn.destroy();
    }
    if (_idle.isEmpty) {
      _sweep?.cancel();
      _sweep = null;
    }
  }

  void _forget(_Conn conn) {
    _all.remove(conn);
    final list = _idle[conn.key];
    if (list != null && list.remove(conn) && list.isEmpty) {
      _idle.remove(conn.key);
    }
  }

  /// Closes every connection; exchanges in flight fail.
  void close() {
    _closed = true;
    _sweep?.cancel();
    _sweep = null;
    for (final conn in [..._all]) {
      conn.destroy();
    }
    _all.clear();
    _idle.clear();
  }
}

/// A response head and its body.
final class EngineResponse {
  EngineResponse._(this.status, this.headers, this.body, this.contentLength);

  /// The status code.
  final int status;

  /// The headers, lower-case names; repeated ones joined with a comma.
  final Map<String, String> headers;

  /// The body, decoded when it was gzip. Single subscription.
  final Stream<List<int>> body;

  /// The body length when known (not for gzip or chunked bodies).
  final int? contentLength;
}

/// The connection closed before any byte of the answer arrived.
final class _StaleConnection implements Exception {
  const _StaleConnection();
}

/// One request/response on a connection.
final class _Exchange {
  _Exchange(this.isHead, this.mapError);

  final bool isHead;

  /// What a failure becomes for the body's listener.
  final Object Function(Object error) mapError;
  // Failures before anyone awaits it (the connection drops during an
  // upload) are still seen by the later await.
  final Completer<EngineResponse> head = Completer<EngineResponse>()
    ..future.ignore();
  StreamController<List<int>>? body;
  ByteConversionSink? gunzip;
  bool gotBytes = false;

  /// The request body being written, if any.
  _Upload? upload;

  /// 1xx answers seen so far.
  int informational = 0;

  /// Whether the body's listener has paused the socket (undone when the
  /// answer completes, so a connection never goes back to the pool paused).
  bool paused = false;

  /// Whether the last body bytes are being handed over: a listener that
  /// stops then has had everything, and the connection stays reusable.
  bool complete = false;
}

/// A request body on its way to the socket: framed (chunked when its
/// length is not known), counted against its declared length, and
/// stoppable (an early final answer ends it).
final class _Upload {
  _Upload(this._source, this._length, this._onFail);

  final Stream<List<int>> _source;
  final int? _length;

  /// Told at once when the body fails (its source errs, or its length is
  /// wrong), before the connection could report anything else.
  final void Function(Object error, StackTrace? stack) _onFail;
  int _sent = 0;
  StreamSubscription<List<int>>? _sub;

  /// The source ended, failed or was stopped: nothing more is written.
  bool finished = false;

  late final StreamController<List<int>> _out = StreamController(
    sync: true,
    onListen: () {
      _sub = _source.listen(_onData, onError: _end, onDone: _onDone);
    },
    onPause: () => _sub?.pause(),
    onResume: () => _sub?.resume(),
    onCancel: () => _sub?.cancel(),
  );

  Stream<List<int>> get stream => _out.stream;

  void _onData(List<int> data) {
    final length = _length;
    if (length == null) {
      if (data.isNotEmpty) _out.add(HttpEngine._chunk(data));
      return;
    }
    _sent += data.length;
    if (_sent > length) {
      // The extra bytes would be read as another request: none is sent.
      _end(
        HttpException(
          'The request body is longer than its content-length ($length)',
        ),
      );
      return;
    }
    _out.add(data);
  }

  void _onDone() {
    if (finished) return;
    final length = _length;
    if (length == null) {
      _out.add(HttpEngine._lastChunk);
    } else if (_sent != length) {
      _end(
        HttpException(
          'The request body is shorter ($_sent) than its content-length '
          '($length)',
        ),
      );
      return;
    }
    finished = true;
    unawaited(_out.close());
  }

  void _end(Object error, [StackTrace? stack]) {
    if (finished) return;
    finished = true;
    unawaited(_sub?.cancel());
    unawaited(_out.close());
    _onFail(error, stack);
  }

  /// Stops writing (the server already answered).
  void stop() {
    if (finished) return;
    finished = true;
    unawaited(_sub?.cancel());
    unawaited(_out.close());
  }
}

enum _State {
  head,
  fixed,
  chunkSize,
  chunkData,
  chunkEnd,
  chunkEndLf,
  trailer,
  untilClose,
  done,
}

/// One keep-alive connection: one socket subscription for its whole life,
/// parsing the answers of the exchanges sent on it one after another.
final class _Conn {
  _Conn(this.engine, this.key, this.socket) {
    // Write errors also end the subscription below; this only keeps them
    // from being reported as uncaught.
    socket.done.then<void>((_) {}, onError: (Object _) {});
    _sub = socket.listen(
      _onData,
      onError: _onError,
      onDone: _onDone,
      cancelOnError: true,
    );
  }

  final HttpEngine engine;
  final String key;
  final WireBase socket;
  late final StreamSubscription<Uint8List> _sub;
  int idleSince = 0;
  bool dead = false;

  _Exchange? _current;
  _State _state = _State.head;
  bool _keepAlive = true;

  // The head being read (it may come in several packets).
  Uint8List _headBuf = Uint8List(0);
  int _headLen = 0;

  // Bytes of the body left (fixed length, or the current chunk).
  int _left = 0;

  // A chunk-size or trailer line being read, and the trailer bytes so far.
  final List<int> _line = [];
  int _trailerBytes = 0;

  /// Longest chunk-size or trailer line, and all trailers together.
  static const _maxLine = 8 * 1024;
  static const _maxTrailers = 64 * 1024;

  /// Most 1xx answers before the final one.
  static const _maxInformational = 10;

  // The exchange whose request body is still being written (the
  // connection is not reused until it is done), and whether the answer
  // finished meanwhile with the connection fit for reuse.
  _Exchange? _writer;
  bool _releaseAfterWrite = false;

  // Bytes that arrived before the body had a listener (views of the
  // socket's packets, which are not reused), and how many.
  List<Uint8List>? _held;
  int _heldBytes = 0;

  /// Past this many unread bytes the socket stops being read until the
  /// body gets a listener.
  static const _holdLimit = 256 * 1024;

  void start(_Exchange exchange) {
    _current = exchange;
    _state = _State.head;
    _headLen = 0;
    _keepAlive = true;
  }

  /// Writes [exchange]'s request [body] in the background.
  void upload(_Exchange exchange, Stream<List<int>> body, int? length) {
    final up = _Upload(
      body,
      length,
      (error, stack) => _uploadDone(exchange, error, stack),
    );
    exchange.upload = up;
    _writer = exchange;
    unawaited(
      socket
          .addStream(up.stream)
          .then<void>(
            (_) => _uploadDone(exchange, null, null),
            onError: (Object error, StackTrace stack) =>
                _uploadDone(exchange, error, stack),
          ),
    );
  }

  void _uploadDone(_Exchange exchange, Object? error, StackTrace? stack) {
    if (identical(_writer, exchange)) _writer = null;
    if (error != null) {
      if (identical(_current, exchange) && !exchange.head.isCompleted) {
        _fail(error, stack);
      }
      _releaseAfterWrite = false;
      destroy();
      return;
    }
    if (_releaseAfterWrite) {
      _releaseAfterWrite = false;
      engine._release(this);
    }
  }

  /// Closes the socket only (the server sees it close); [destroy] still
  /// does the rest. The connection is never reused after this.
  void closeSocket() {
    if (dead) return;
    _keepAlive = false;
    _socketClosed = true;
    socket.destroy();
  }

  /// Set by [closeSocket]: the end of the socket that follows is a stop,
  /// never the end of a read-until-close body.
  bool _socketClosed = false;

  void destroy() {
    if (dead) return;
    dead = true;
    engine._forget(this);
    unawaited(_sub.cancel());
    socket.destroy();
    _fail(const SocketException('Connection closed'));
  }

  void _onError(Object error, StackTrace stack) {
    if (dead) return;
    dead = true;
    engine._forget(this);
    socket.destroy();
    _fail(error, stack);
  }

  void _onDone() {
    if (dead) return;
    dead = true;
    engine._forget(this);
    socket.destroy();
    final exchange = _current;
    if (exchange != null && _state == _State.untilClose && !_socketClosed) {
      _finish(exchange, reuse: false);
      return;
    }
    if (exchange != null && _pendingFinish != null && !_socketClosed) {
      // The answer is complete and only waits for its body's listener
      // (the server closed right after it): it ends when the listener
      // comes, and the connection is not reused.
      _pendingFinish = false;
      return;
    }
    _fail(
      // Not after closeSocket: a stopped exchange is never sent again.
      exchange != null && !exchange.gotBytes && !_socketClosed
          ? const _StaleConnection()
          : const HttpException('Connection closed while receiving data'),
    );
  }

  void _fail(Object error, [StackTrace? stack]) {
    final exchange = _current;
    if (exchange == null) return;
    _current = null;
    if (!exchange.head.isCompleted) {
      exchange.head.completeError(error, stack);
      return;
    }
    final body = exchange.body;
    if (body != null && !body.isClosed) {
      body.addError(exchange.mapError(error), stack);
      unawaited(body.close());
    }
  }

  void _onData(Uint8List data) {
    final exchange = _current;
    if (exchange == null) {
      // Bytes nobody asked for: the connection cannot be trusted.
      destroy();
      return;
    }
    exchange.gotBytes = true;
    _feed(exchange, data, 0);
  }

  /// Parses [data] from [offset] for [exchange].
  void _feed(_Exchange exchange, Uint8List data, int offset) {
    var i = offset;
    final end = data.length;
    while (i < end && identical(_current, exchange) && _state != _State.done) {
      switch (_state) {
        case _State.done:
          break;
        case _State.head:
          i = _readHead(exchange, data, i);
        case _State.fixed:
          final n = end - i < _left ? end - i : _left;
          _left -= n;
          final view = Uint8List.sublistView(data, i, i + n);
          i += n;
          if (_left == 0) {
            exchange.complete = true;
            _deliver(exchange, view);
            _finish(exchange, reuse: _keepAlive && i == end);
          } else {
            _deliver(exchange, view);
          }
        case _State.untilClose:
          _deliver(exchange, i == 0 ? data : Uint8List.sublistView(data, i));
          i = end;
        case _State.chunkSize:
          final c = data[i++];
          if (c == 10) {
            final size = _chunkSize();
            if (size < 0) {
              _protocolError('Bad chunk size');
              return;
            }
            _left = size;
            if (size == 0) {
              _state = _State.trailer;
              _trailerBytes = 0;
            } else {
              _state = _State.chunkData;
            }
          } else if (c != 13) {
            if (_line.length >= _maxLine) {
              _line.clear();
              _protocolError('Chunk size line too long');
              return;
            }
            _line.add(c);
          }
        case _State.chunkData:
          final n = end - i < _left ? end - i : _left;
          _left -= n;
          _deliver(exchange, Uint8List.sublistView(data, i, i + n));
          i += n;
          if (_left == 0) _state = _State.chunkEnd;
        case _State.chunkEnd:
          // Chunk data ends with exactly CR LF.
          if (data[i++] != 13) {
            _protocolError('Bad chunk ending');
            return;
          }
          _state = _State.chunkEndLf;
        case _State.chunkEndLf:
          if (data[i++] != 10) {
            _protocolError('Bad chunk ending');
            return;
          }
          _state = _State.chunkSize;
        case _State.trailer:
          final c = data[i++];
          if (++_trailerBytes > _maxTrailers) {
            _line.clear();
            _protocolError('Response trailers too large');
            return;
          }
          if (c == 10) {
            if (_line.isEmpty) {
              _finish(exchange, reuse: _keepAlive && i == end);
            } else {
              _line.clear();
            }
          } else if (c != 13) {
            if (_line.length >= _maxLine) {
              _line.clear();
              _protocolError('Response trailer line too long');
              return;
            }
            _line.add(c);
          }
      }
    }
    if (i < end && !dead) {
      // More bytes after the answer: not something HTTP/1.1 allows without
      // a request; drop the connection. An answer already complete (its
      // body waiting for a listener) still ends normally.
      if (_state == _State.done && identical(_current, exchange)) {
        _pendingFinish = false;
        _kill();
      } else {
        destroy();
      }
    }
  }

  /// Closes the socket without failing the current exchange.
  void _kill() {
    if (dead) return;
    dead = true;
    engine._forget(this);
    unawaited(_sub.cancel());
    socket.destroy();
  }

  int _chunkSize() {
    var size = 0;
    var digits = 0;
    for (final c in _line) {
      final int v;
      if (c >= 48 && c <= 57) {
        v = c - 48;
      } else if (c >= 97 && c <= 102) {
        v = c - 87;
      } else if (c >= 65 && c <= 70) {
        v = c - 55;
      } else if (c == 59 || c == 32 || c == 9) {
        break; // chunk extensions
      } else {
        _line.clear();
        return -1;
      }
      if (++digits > 15) {
        _line.clear();
        return -1;
      }
      size = size * 16 + v;
    }
    _line.clear();
    return digits == 0 ? -1 : size;
  }

  static const _maxHead = 64 * 1024;

  /// Reads head bytes from [data] at [i]; returns where the body starts
  /// (or [data].length when the head is not complete yet).
  int _readHead(_Exchange exchange, Uint8List data, int i) {
    // Look for CRLF CRLF, continuing across packets.
    final end = data.length;
    final prior = _headLen;
    var stop = -1;
    for (var k = i; k < end; k++) {
      if (data[k] != 10) continue;
      // An LF ends the head when the bytes before it are CR LF CR.
      final back1 = _byteBefore(data, i, k, 1);
      final back2 = _byteBefore(data, i, k, 2);
      final back3 = _byteBefore(data, i, k, 3);
      if (back1 == 13 && back2 == 10 && back3 == 13) {
        stop = k + 1;
        break;
      }
    }
    final take = (stop < 0 ? end : stop) - i;
    if (prior + take > _maxHead) {
      _protocolError('Response header too large');
      return end;
    }
    final Uint8List head;
    if (prior == 0 && stop >= 0) {
      head = Uint8List.sublistView(data, i, stop);
    } else {
      if (_headBuf.length < prior + take) {
        final grown = Uint8List((prior + take) * 2);
        grown.setRange(0, prior, _headBuf);
        _headBuf = grown;
      }
      _headBuf.setRange(prior, prior + take, data, i);
      _headLen = prior + take;
      if (stop < 0) return end;
      head = Uint8List.sublistView(_headBuf, 0, _headLen);
    }
    _headLen = 0;
    _onHead(exchange, head);
    return stop;
  }

  /// The byte [back] places before index [k] of [data], looking into the
  /// saved head bytes when the packet started after [start].
  int _byteBefore(Uint8List data, int start, int k, int back) {
    final at = k - back;
    if (at >= start) return data[at];
    final saved = _headLen + (at - start);
    return saved >= 0 ? _headBuf[saved] : -1;
  }

  void _onHead(_Exchange exchange, Uint8List bytes) {
    final text = latin1.decode(bytes);
    // Status line: HTTP/1.1 200 OK (exactly one digit of minor version,
    // one space, three digits, then a space or the end of the line).
    if (text.length < 13 ||
        !text.startsWith('HTTP/1.') ||
        text.codeUnitAt(8) != 32) {
      _protocolError('Invalid response status line');
      return;
    }
    final minor = text.codeUnitAt(7) - 48;
    final d0 = text.codeUnitAt(9) - 48;
    final d1 = text.codeUnitAt(10) - 48;
    final d2 = text.codeUnitAt(11) - 48;
    final after = text.codeUnitAt(12);
    if (minor < 0 ||
        minor > 9 ||
        d0 < 1 ||
        d0 > 9 ||
        d1 < 0 ||
        d1 > 9 ||
        d2 < 0 ||
        d2 > 9 ||
        (after != 32 && after != 13 && after != 10)) {
      _protocolError('Invalid response status line');
      return;
    }
    final status = d0 * 100 + d1 * 10 + d2;
    final headers = <String, String>{};
    final tchar = HttpEngine._tchar;
    var lineStart = text.indexOf('\n') + 1;
    while (lineStart < text.length) {
      var lineEnd = text.indexOf('\n', lineStart);
      if (lineEnd < 0) lineEnd = text.length;
      var stop = lineEnd;
      if (stop > lineStart && text.codeUnitAt(stop - 1) == 13) stop--;
      if (stop > lineStart) {
        final colon = text.indexOf(':', lineStart);
        if (colon <= lineStart || colon > stop) {
          _protocolError('Invalid response header');
          return;
        }
        // The name is a token: no whitespace before the colon, no line
        // folding (a line starting with a space or tab).
        var upper = false;
        for (var k = lineStart; k < colon; k++) {
          final c = text.codeUnitAt(k);
          if (c >= 128 || tchar[c] == 0) {
            _protocolError('Invalid response header');
            return;
          }
          if (c <= 90 && c >= 65) upper = true;
        }
        final raw = text.substring(lineStart, colon);
        final name = upper ? raw.toLowerCase() : raw;
        final value = text.substring(colon + 1, stop).trim();
        final had = headers[name];
        headers[name] = had == null ? value : '$had,$value';
      }
      lineStart = lineEnd + 1;
    }
    if (status < 200) {
      // 100 Continue, 103 Early Hints: the real answer follows.
      if (++exchange.informational > _maxInformational) {
        _protocolError('Too many 1xx responses');
        return;
      }
      _state = _State.head;
      return;
    }
    final connection = headers['connection'];
    _keepAlive = minor >= 1
        ? connection == null || !_hasToken(connection, 'close')
        : connection != null && _hasToken(connection, 'keep-alive');
    final noBody = exchange.isHead || status == 204 || status == 304;
    final encoding = headers['transfer-encoding'];
    final length = headers['content-length'];
    int? contentLength;
    if (noBody) {
      _state = _State.head;
    } else if (encoding != null) {
      // Both framings at once: answer by transfer-encoding, then close.
      if (length != null) _keepAlive = false;
      if (_endsWithChunked(encoding)) {
        _state = _State.chunkSize;
        _line.clear();
      } else {
        // Not ending in chunked: the body runs until the server closes.
        _state = _State.untilClose;
        _keepAlive = false;
      }
    } else if (length != null) {
      final n = _parseLength(length);
      if (n < 0) {
        _protocolError('Invalid content-length');
        return;
      }
      contentLength = n;
      _left = n;
      _state = _State.fixed;
    } else {
      _state = _State.untilClose;
      _keepAlive = false;
    }
    final up = exchange.upload;
    if (up != null && !up.finished) {
      // A final answer before the whole request body was sent: stop
      // sending. The server will not read the rest as this request, so the
      // connection is closed once this answer is read.
      up.stop();
      _keepAlive = false;
    }
    final contentEncoding = headers['content-encoding'];
    final gzipped =
        !noBody &&
        contentEncoding != null &&
        _hasToken(contentEncoding, 'gzip');
    final controller = StreamController<List<int>>(
      sync: true,
      onListen: _resumeHeld,
      onPause: () {
        if (identical(_current, exchange) && !exchange.paused) {
          exchange.paused = true;
          _sub.pause();
        }
      },
      onResume: () {
        if (exchange.paused) {
          exchange.paused = false;
          _sub.resume();
        }
      },
      onCancel: () {
        // The listener stopped before the end: the rest of the body would
        // still come on this connection, so it is closed.
        if (identical(_current, exchange) && !exchange.complete) destroy();
      },
    );
    exchange.body = controller;
    if (gzipped) {
      exchange.gunzip = gzip.decoder.startChunkedConversion(
        _ControllerSink(controller),
      );
    }
    exchange.head.complete(
      EngineResponse._(
        status,
        headers,
        controller.stream,
        gzipped ? null : contentLength,
      ),
    );
    if (noBody || (contentLength == 0 && _state == _State.fixed)) {
      _finish(exchange, reuse: _keepAlive);
    }
  }

  void _deliver(_Exchange exchange, Uint8List bytes) {
    if (bytes.isEmpty) return;
    final body = exchange.body!;
    if (!body.hasListener) {
      // Nobody listens yet (the head was just handed over): keep the bytes.
      (_held ??= []).add(bytes);
      _heldBytes += bytes.length;
      if (_heldBytes > _holdLimit && !_holdPaused) {
        _holdPaused = true;
        _sub.pause();
      }
      return;
    }
    final gunzip = exchange.gunzip;
    if (gunzip != null) {
      try {
        gunzip.add(bytes);
      } catch (error, stack) {
        body.addError(error, stack);
        unawaited(body.close());
        destroy();
      }
    } else {
      body.add(bytes);
    }
  }

  void _resumeHeld() {
    final exchange = _current;
    final held = _held;
    _held = null;
    _heldBytes = 0;
    if (held != null && exchange != null) {
      for (final bytes in held) {
        _deliver(exchange, bytes);
      }
    }
    if (_pendingFinish != null) {
      final reuse = _pendingFinish!;
      _pendingFinish = null;
      if (exchange != null) _finish(exchange, reuse: reuse);
    }
    if (_holdPaused) {
      _holdPaused = false;
      if (!dead) _sub.resume();
    }
  }

  bool? _pendingFinish;

  /// Whether [_deliver] paused the socket while nobody listened.
  bool _holdPaused = false;

  /// The answer is complete: hand the connection back, then end the body.
  void _finish(_Exchange exchange, {required bool reuse}) {
    _state = _State.done;
    final body = exchange.body!;
    if (_held != null) {
      // Still waiting for a listener: finish once it has the bytes.
      _pendingFinish = reuse;
      return;
    }
    _current = null;
    if (exchange.paused) {
      // The listener paused on the last bytes: the pause is its own, not
      // the connection's (its resume may never come once the body ends).
      exchange.paused = false;
      if (!dead) _sub.resume();
    }
    if (reuse && !dead) {
      // Back to the pool only once the request body is fully written too.
      if (_writer != null) {
        _releaseAfterWrite = true;
      } else {
        engine._release(this);
      }
    } else if (!dead) {
      dead = true;
      engine._forget(this);
      unawaited(_sub.cancel());
      socket.destroy();
    }
    final gunzip = exchange.gunzip;
    if (gunzip != null) {
      try {
        gunzip.close();
      } catch (error, stack) {
        body.addError(error, stack);
      }
    }
    unawaited(body.close());
  }

  void _protocolError(String message) {
    final error = HttpException(message);
    final exchange = _current;
    if (exchange != null) exchange.gotBytes = true;
    _fail(error);
    if (!dead) {
      dead = true;
      engine._forget(this);
      unawaited(_sub.cancel());
      socket.destroy();
    }
  }

  /// A `content-length` value: 1 to 18 digits. Repeated headers (joined
  /// with commas) must all carry the same number. -1 when invalid.
  static int _parseLength(String value) {
    final n = value.length;
    var result = -1;
    var i = 0;
    while (true) {
      while (i < n && (value.codeUnitAt(i) == 32 || value.codeUnitAt(i) == 9)) {
        i++;
      }
      final start = i;
      var number = 0;
      while (i < n) {
        final c = value.codeUnitAt(i) - 48;
        if (c < 0 || c > 9) break;
        number = number * 10 + c;
        i++;
      }
      final digits = i - start;
      if (digits == 0 || digits > 18) return -1;
      while (i < n && (value.codeUnitAt(i) == 32 || value.codeUnitAt(i) == 9)) {
        i++;
      }
      if (result >= 0 && result != number) return -1;
      result = number;
      if (i == n) return result;
      if (value.codeUnitAt(i) != 44) return -1;
      i++;
    }
  }

  /// Whether the last transfer coding in [value] is `chunked`.
  static bool _endsWithChunked(String value) {
    if (value.length == 7) return value.toLowerCase() == 'chunked';
    final comma = value.lastIndexOf(',');
    return value.substring(comma + 1).trim().toLowerCase() == 'chunked';
  }

  static bool _hasToken(String value, String token) {
    if (value.length == token.length) {
      return value.toLowerCase() == token;
    }
    for (final part in value.split(',')) {
      if (part.trim().toLowerCase() == token) return true;
    }
    return false;
  }
}

/// Feeds gunzipped bytes into the body.
final class _ControllerSink implements Sink<List<int>> {
  _ControllerSink(this._out);
  final StreamController<List<int>> _out;

  @override
  void add(List<int> data) => _out.add(data);

  @override
  void close() {}
}
