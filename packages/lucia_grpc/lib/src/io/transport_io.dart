import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:lucia/lucia.dart';

import '../channel.dart';
import '../codec.dart';
import '../framing.dart';
import '../h2/frames.dart';
import '../interceptor.dart';
import '../method.dart';
import '../status.dart';
import '../transport.dart';
import 'connection.dart';

/// How an [Http2Channel] secures its connection (FR-GRPC-16).
final class ChannelSecurity {
  /// TLS with ALPN `h2` (the default). [context] holds trusted roots or a
  /// client certificate; [onBadCertificate] may accept a certificate the
  /// context rejects (for development only); [authority] overrides the
  /// `:authority` header (default `host` or `host:port`).
  const ChannelSecurity.tls({
    this.context,
    this.onBadCertificate,
    this.authority,
  }) : isSecure = true;

  /// HTTP/2 without TLS, with prior knowledge (h2c): for local servers and
  /// private networks.
  const ChannelSecurity.insecure({this.authority})
    : isSecure = false,
      context = null,
      onBadCertificate = null;

  /// Whether TLS is used.
  final bool isSecure;

  /// The TLS context; null for the system's trusted roots.
  final SecurityContext? context;

  /// Accepts a certificate the context rejects.
  final bool Function(X509Certificate certificate)? onBadCertificate;

  /// The `:authority` to send; null for `host[:port]`.
  final String? authority;
}

/// Keepalive pings (FR-GRPC-18). Servers reject pings more often than
/// their policy allows (5 minutes by default in gRPC servers).
final class KeepAlive {
  /// Creates the setting.
  const KeepAlive({
    this.interval = const Duration(minutes: 5),
    this.timeout = const Duration(seconds: 20),
    this.withoutCalls = false,
  });

  /// Time between pings.
  final Duration interval;

  /// How long to wait for the ping's ACK before the connection is closed.
  final Duration timeout;

  /// Whether to ping when no call is open.
  final bool withoutCalls;
}

/// Connection settings of an [Http2Channel] (FR-GRPC-17, FR-GRPC-18).
final class ConnectionOptions {
  /// Creates the settings. The backoff values are gRPC's connection
  /// backoff defaults.
  const ConnectionOptions({
    this.connectTimeout = const Duration(seconds: 20),
    this.idleTimeout = const Duration(minutes: 5),
    this.keepAlive,
    this.backoffBase = const Duration(seconds: 1),
    this.backoffMultiplier = 1.6,
    this.backoffMax = const Duration(seconds: 120),
    this.initialWindowSize = 1 << 20,
    this.connectionWindowSize = 16 << 20,
    this.maxHeaderListSize = 64 * 1024,
  });

  /// Longest wait for one connect (TCP, TLS and the server's SETTINGS).
  final Duration connectTimeout;

  /// A connection with no calls for this long is closed; the channel goes
  /// `idle` and the next call connects again.
  final Duration idleTimeout;

  /// Keepalive pings; null (the default) for none.
  final KeepAlive? keepAlive;

  /// Wait after the first failed connect.
  final Duration backoffBase;

  /// Each next wait is this many times longer (+-20% jitter).
  final double backoffMultiplier;

  /// The longest wait.
  final Duration backoffMax;

  /// Bytes each response stream may hold unread (HTTP/2
  /// SETTINGS_INITIAL_WINDOW_SIZE).
  final int initialWindowSize;

  /// Bytes all response streams together may send ahead.
  final int connectionWindowSize;

  /// The largest response header or trailer block accepted.
  final int maxHeaderListSize;
}

/// gzip compression (FR-GRPC-11), on `dart:io`'s `GZipCodec`. Inflating
/// stops at the call's receive limit ([decodeAtMost]).
final class GzipCodec implements GrpcBoundedCodec {
  /// Creates the codec.
  const GzipCodec();

  @override
  String get name => 'gzip';

  @override
  List<int> encode(List<int> data) => gzip.encode(data);

  @override
  List<int> decode(List<int> data) => gzip.decode(data);

  @override
  List<int>? decodeAtMost(List<int> data, int maxBytes) {
    final out = _CappedSink(maxBytes);
    final input = gzip.decoder.startChunkedConversion(out);
    try {
      input
        ..add(data)
        ..close();
    } on _TooBig {
      return null;
    }
    return out.bytes.takeBytes();
  }
}

final class _TooBig implements Exception {
  const _TooBig();
}

/// Collects inflated bytes; throws [_TooBig] past the cap, which stops the
/// inflater at its next output block.
final class _CappedSink implements Sink<List<int>> {
  _CappedSink(this.cap);
  final int cap;
  final BytesBuilder bytes = BytesBuilder(copy: false);

  @override
  void add(List<int> data) {
    if (bytes.length + data.length > cap) throw const _TooBig();
    bytes.add(data);
  }

  @override
  void close() {}
}

/// A [GrpcChannel] on Lucia's own HTTP/2 client (FR-GRPC-12, FR-GRPC-16),
/// for mobile, desktop and server.
///
/// ```dart
/// final channel = Http2Channel('api.shop.dev'); // TLS on 443
/// final local = Http2Channel(
///   'localhost',
///   port: 50051,
///   security: const ChannelSecurity.insecure(),
/// );
/// ```
final class Http2Channel extends GrpcChannel {
  /// Creates a channel to [host]:[port]. [addresses] are more
  /// `(host, port)` pairs tried in order after the first when a connect
  /// fails. gzip is accepted by default ([codecs]).
  Http2Channel(
    String host, {
    int port = 443,
    ChannelSecurity security = const ChannelSecurity.tls(),
    List<(String, int)> addresses = const [],
    ConnectionOptions connection = const ConnectionOptions(),
    CallOptions options = const CallOptions(),
    List<GrpcInterceptor> interceptors = const [],
    List<GrpcCodec> codecs = const [GzipCodec()],
    String tag = 'grpc',
    String? userAgent,
  }) : super(
         Http2Transport(
           [(host, port), ...addresses],
           security: security,
           connection: connection,
           tag: tag,
         ),
         options: options,
         interceptors: interceptors,
         codecs: codecs,
         tag: tag,
         userAgent: userAgent,
       );
}

/// The HTTP/2 [GrpcTransport] behind [Http2Channel]: one connection at a
/// time (plus old ones draining after GOAWAY), connected lazily, with
/// backoff after failures.
final class Http2Transport implements GrpcTransport {
  /// Creates a transport for [addresses] (tried in order).
  Http2Transport(
    List<(String, int)> addresses, {
    this.security = const ChannelSecurity.tls(),
    this.connection = const ConnectionOptions(),
    this.tag = 'grpc',
  }) : addresses = List.unmodifiable(addresses) {
    if (addresses.isEmpty) throw ArgumentError('no address');
  }

  /// The servers, tried in order.
  final List<(String, int)> addresses;

  /// TLS or h2c.
  final ChannelSecurity security;

  /// Connection settings.
  final ConnectionOptions connection;

  /// Log tag.
  final String tag;

  final Cell<ChannelState> _state = Cell(
    ChannelState.idle,
    label: 'GrpcChannel.state',
  );

  H2Connection? _conn;
  final Set<H2Connection> _all = {};
  // Set by terminate(): open calls end as CANCELLED, not connection lost.
  bool _terminated = false;
  String _authority = '';
  Future<void>? _connecting;
  final List<_H2Call> _waiting = [];
  Timer? _backoff;
  Duration? _lastBackoff;
  Object? _lastError;
  bool _shutdown = false;
  bool _warnedPlainAuth = false;
  final Random _random = Random();

  @override
  Readable<ChannelState> get state => _state;

  @override
  GrpcStream start(
    String path,
    Map<String, String> metadata, {
    bool waitForReady = false,
  }) {
    final call = _H2Call(this, path, metadata, waitForReady);
    if (!security.isSecure && !_warnedPlainAuth) _checkPlainAuth(metadata);
    if (_shutdown) {
      call._fail(GrpcError(StatusCode.unavailable, 'channel shut down'));
      return call;
    }
    _dispatch(call);
    return call;
  }

  void _checkPlainAuth(Map<String, String> metadata) {
    if (!metadata.containsKey('authorization')) return;
    final host = addresses.first.$1;
    final loopback =
        host == 'localhost' ||
        (InternetAddress.tryParse(host)?.isLoopback ?? false);
    if (loopback) return;
    _warnedPlainAuth = true;
    Lucia.logger.log(
      LogLevel.warn,
      'authorization metadata sent without TLS to another machine; '
      'use ChannelSecurity.tls()',
      tag: tag,
    );
  }

  void _dispatch(_H2Call call) {
    final conn = _conn;
    if (conn != null && conn.isUsable) {
      call._open(conn, _authority);
      return;
    }
    if (_state.peek == ChannelState.transientFailure && !call.waitForReady) {
      call._fail(
        GrpcError.full(
          StatusCode.unavailable,
          'cannot connect: ${_lastError ?? 'connection failed'}',
          cause: _lastError,
        ),
      );
      return;
    }
    _waiting.add(call);
    _connect();
  }

  void _connect() {
    if (_connecting != null || _backoff != null || _shutdown) return;
    _state.set(ChannelState.connecting);
    _connecting = _connectAll().whenComplete(() => _connecting = null);
  }

  Future<void> _connectAll() async {
    Object? error;
    for (final (host, port) in addresses) {
      try {
        final conn = await H2Connection.connect(
          host,
          port,
          secure: security.isSecure,
          context: security.context,
          onBadCertificate: security.onBadCertificate,
          timeout: connection.connectTimeout,
          settings: H2Settings(
            initialWindowSize: connection.initialWindowSize,
            connectionWindowSize: connection.connectionWindowSize,
            maxHeaderListSize: connection.maxHeaderListSize,
            keepAliveInterval: connection.keepAlive?.interval,
            keepAliveTimeout:
                connection.keepAlive?.timeout ?? const Duration(seconds: 20),
            keepAliveWithoutCalls: connection.keepAlive?.withoutCalls ?? false,
            idleTimeout: connection.idleTimeout,
          ),
        );
        if (_shutdown) {
          _connectedWhileShuttingDown(conn, host, port);
          return;
        }
        if (!conn.isUsable) {
          // The server closed or drained the connection (e.g. SETTINGS and
          // GOAWAY in one write) before we took it: no callback will fire
          // for it, so count it as a failed attempt.
          conn.close();
          error = const SocketException(
            'connection closed by the server before it was ready',
          );
          continue;
        }
        _connected(conn, host, port);
        return;
      } on Object catch (e) {
        error = e;
      }
    }
    _connectFailed(error!);
  }

  void _setAuthority(String host, int port) {
    final defaultPort = security.isSecure ? 443 : 80;
    final h = host.contains(':') ? '[$host]' : host;
    _authority = security.authority ?? (port == defaultPort ? h : '$h:$port');
  }

  // shutdown() came while connecting: the calls already started still go
  // out on this connection, which then drains and closes.
  void _connectedWhileShuttingDown(H2Connection conn, String host, int port) {
    final waiting = [
      for (final call in _waiting)
        if (!call._cancelled) call,
    ];
    _waiting.clear();
    if (waiting.isEmpty || !conn.isUsable) {
      conn.close();
      for (final call in waiting) {
        call._fail(GrpcError(StatusCode.unavailable, 'channel shut down'));
      }
      return;
    }
    _all.add(conn);
    _setAuthority(host, port);
    conn.onClose = (error) => _all.remove(conn);
    for (final call in waiting) {
      call._open(conn, _authority);
    }
    conn.shutdown();
  }

  void _connected(H2Connection conn, String host, int port) {
    _all.add(conn);
    _conn = conn;
    _lastBackoff = null;
    _lastError = null;
    _setAuthority(host, port);
    conn.onDraining = () => _lost(conn);
    conn.onIdle = () => _lost(conn);
    conn.onClose = (error) {
      _all.remove(conn);
      _lost(conn);
    };
    _state.set(ChannelState.ready);
    final waiting = List.of(_waiting);
    _waiting.clear();
    for (final call in waiting) {
      if (!call._cancelled) call._open(conn, _authority);
    }
  }

  void _lost(H2Connection conn) {
    if (!identical(_conn, conn)) return;
    _conn = null;
    if (_shutdown) return;
    if (_waiting.isNotEmpty) {
      _connect();
    } else {
      _state.set(ChannelState.idle);
    }
  }

  void _connectFailed(Object error) {
    _lastError = error;
    if (_shutdown) {
      // shutdown() left the calls waiting for this attempt.
      final waiting = List.of(_waiting);
      _waiting.clear();
      for (final call in waiting) {
        call._fail(
          GrpcError.full(
            StatusCode.unavailable,
            'cannot connect: $error',
            cause: error,
          ),
        );
      }
      return;
    }
    _state.set(ChannelState.transientFailure);
    final waiting = List.of(_waiting);
    _waiting.clear();
    for (final call in waiting) {
      if (call.waitForReady) {
        _waiting.add(call);
      } else {
        call._fail(
          GrpcError.full(
            StatusCode.unavailable,
            'cannot connect: $error',
            cause: error,
          ),
        );
      }
    }
    final last = _lastBackoff;
    final next = last == null
        ? connection.backoffBase
        : last * connection.backoffMultiplier;
    final capped = next > connection.backoffMax ? connection.backoffMax : next;
    _lastBackoff = capped;
    final jittered = capped * (0.8 + _random.nextDouble() * 0.4);
    if (Lucia.logger.enabled(LogLevel.debug)) {
      Lucia.logger.log(
        LogLevel.debug,
        'connect failed; next try in ${jittered.inMilliseconds} ms',
        tag: tag,
      );
    }
    _backoff = Timer(jittered, () {
      _backoff = null;
      if (_shutdown) return;
      if (_waiting.isNotEmpty) {
        _connect();
      } else {
        _state.set(ChannelState.idle);
      }
    });
  }

  void _unwait(_H2Call call) => _waiting.remove(call);

  @override
  Future<void> shutdown() async {
    if (_shutdown) return;
    _shutdown = true;
    _backoff?.cancel();
    _state.set(ChannelState.shutdown);
    // Calls waiting for a connection attempt already under way go out on
    // it; with no attempt running (backoff) they cannot be sent. With no
    // call waiting, shutdown() does not wait for the attempt either.
    final connecting = _waiting.isEmpty ? null : _connecting;
    if (connecting == null) {
      for (final call in List.of(_waiting)) {
        call._fail(GrpcError(StatusCode.unavailable, 'channel shut down'));
      }
      _waiting.clear();
    }
    final closing = [for (final c in _all) c.done];
    for (final c in List.of(_all)) {
      c.shutdown();
    }
    await Future.wait(closing);
    if (connecting != null) {
      await connecting;
      await Future.wait([for (final c in List.of(_all)) c.done]);
    }
  }

  @override
  Future<void> terminate() async {
    _shutdown = true;
    _terminated = true;
    _backoff?.cancel();
    _state.set(ChannelState.shutdown);
    for (final call in List.of(_waiting)) {
      call._fail(GrpcError(StatusCode.cancelled, 'channel terminated'));
    }
    _waiting.clear();
    final closing = [for (final c in _all) c.done];
    for (final c in List.of(_all)) {
      c.destroy();
    }
    await Future.wait(closing);
  }
}

/// One gRPC call on an HTTP/2 stream.
final class _H2Call implements GrpcStream, GrpcMessageLimit, H2StreamHandler {
  _H2Call(this._transport, this.path, this.metadata, this.waitForReady) {
    _headers.future.ignore();
    _trailers.future.ignore();
  }

  final Http2Transport _transport;
  final String path;
  final Map<String, String> metadata;
  final bool waitForReady;

  late final StreamController<GrpcMessage> _in = StreamController(
    sync: true,
    onPause: () {
      _paused = true;
      _h2?.paused = true;
    },
    onResume: () {
      _paused = false;
      _h2?.paused = false;
    },
    onCancel: cancel,
  );
  final Completer<Map<String, String>> _headers = Completer();
  final Completer<Map<String, String>> _trailers = Completer();
  late final GrpcDeframer _deframer = GrpcDeframer(_onMessage);

  @override
  set maxMessageBytes(int value) => _deframer.maxMessageBytes = value;

  H2Stream? _h2;
  // Paused by the listener (not "no listener yet", which isPaused also
  // reports).
  bool _paused = false;
  bool _cancelled = false;
  bool _sendClosed = false;
  bool _ended = false;
  final List<(GrpcMessage, Completer<void>)> _queued = [];

  @override
  Stream<GrpcMessage> get incoming => _in.stream;

  @override
  Future<Map<String, String>> get headers => _headers.future;

  @override
  Future<Map<String, String>> get trailers => _trailers.future;

  void _open(H2Connection conn, String authority) {
    if (_cancelled || _ended) return;
    final headers = <(String, String)>[
      (':method', 'POST'),
      (':scheme', conn.secure ? 'https' : 'http'),
      (':path', path),
      (':authority', authority),
      ('content-type', 'application/grpc'),
      ('te', 'trailers'),
      for (final e in metadata.entries) (e.key, e.value),
    ];
    final H2Stream h2;
    try {
      h2 = conn.open(this, headers);
    } on StateError {
      _fail(GrpcError.unprocessed('connection closing'));
      return;
    }
    _h2 = h2;
    if (_paused) h2.paused = true;
    for (final (message, done) in _queued) {
      h2
          .send(
            grpcPrefix(message.data.length, compressed: message.compressed),
            message.data,
          )
          .then(done.complete, onError: done.completeError);
    }
    _queued.clear();
    if (_sendClosed) h2.end();
  }

  @override
  Future<void> send(GrpcMessage message) {
    if (_sendClosed || _cancelled) {
      throw StateError('send after closeSend or cancel');
    }
    final h2 = _h2;
    if (h2 == null) {
      final done = Completer<void>();
      _queued.add((message, done));
      return done.future;
    }
    return h2.send(
      grpcPrefix(message.data.length, compressed: message.compressed),
      message.data,
    );
  }

  @override
  void closeSend() {
    if (_sendClosed) return;
    _sendClosed = true;
    _h2?.end();
  }

  @override
  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final h2 = _h2;
    if (h2 != null) {
      h2.cancel();
    } else {
      _transport._unwait(this);
    }
    for (final (_, done) in _queued) {
      done.completeError(StateError('cancelled'));
      done.future.ignore();
    }
    _queued.clear();
    _end(null);
  }

  void _onMessage(Uint8List payload, int flags) {
    // A listener may cancel (or the channel fail the call) while an
    // earlier message from the same DATA piece is delivered: drop the rest.
    if (_ended || _in.isClosed) return;
    if (flags > 1) {
      throw GrpcError(StatusCode.internal, 'bad message flags $flags');
    }
    _in.add(GrpcMessage(payload, compressed: flags == 1));
  }

  @override
  void onStreamHeaders(Map<String, String> headers, bool endStream) {
    if (_ended) return;
    if (!_headers.isCompleted) {
      _headers.complete(headers);
      if (endStream) {
        _finishTrailers(headers);
      } else if (headers[':status'] != '200' ||
          !(headers['content-type'] ?? '').startsWith('application/grpc')) {
        // Not a gRPC answer (a proxy's error page, a captive portal): its
        // body is not read as messages. The channel maps the headers.
        _h2?.cancel();
        if (!_trailers.isCompleted) _trailers.complete(headers);
        _end(null);
      }
      return;
    }
    _finishTrailers(headers);
  }

  void _finishTrailers(Map<String, String> trailers) {
    if (!_deframer.isEmpty) {
      _end(GrpcError(StatusCode.internal, 'response ended inside a message'));
      return;
    }
    if (!_trailers.isCompleted) _trailers.complete(trailers);
    _end(null);
  }

  @override
  void onStreamData(Uint8List piece) {
    if (_ended) return;
    try {
      _deframer.add(piece);
    } on GrpcError catch (e) {
      _h2?.cancel(H2ErrorCode.cancel);
      _end(e);
      return;
    }
    _h2?.consumed(piece.length);
  }

  @override
  void onStreamEnd() {
    if (_ended) return;
    // END_STREAM on DATA: no trailers.
    if (!_headers.isCompleted) _headers.complete(const {});
    _finishTrailers(const {});
  }

  @override
  void onStreamReset(
    int errorCode,
    String reason, {
    required bool unprocessed,
  }) {
    if (_ended) return;
    final GrpcError error;
    if (_transport._terminated) {
      // Open or still waiting for a stream slot: terminate() cancels both.
      error = GrpcError(StatusCode.cancelled, 'channel terminated');
    } else if (unprocessed) {
      error = GrpcError.unprocessed(reason);
    } else {
      error = GrpcError(_codeFor(errorCode), reason);
    }
    _end(error);
  }

  static int _codeFor(int h2Code) => switch (h2Code) {
    H2ErrorCode.refusedStream => StatusCode.unavailable,
    H2ErrorCode.cancel => StatusCode.cancelled,
    H2ErrorCode.enhanceYourCalm => StatusCode.resourceExhausted,
    H2ErrorCode.inadequateSecurity => StatusCode.permissionDenied,
    connectionLost => StatusCode.unavailable,
    _ => StatusCode.internal,
  };

  void _fail(GrpcError error) => _end(error);

  void _end(GrpcError? error) {
    if (_ended) return;
    _ended = true;
    if (error != null) {
      if (!_headers.isCompleted) _headers.completeError(error);
      if (!_trailers.isCompleted) _trailers.completeError(error);
      if (!_in.isClosed) _in.addError(error);
    } else {
      if (!_headers.isCompleted) _headers.complete(const {});
      if (!_trailers.isCompleted) _trailers.complete(const {});
    }
    for (final (_, done) in _queued) {
      done.completeError(StateError('call ended'));
      done.future.ignore();
    }
    _queued.clear();
    if (!_in.isClosed) unawaited(_in.close());
  }
}
