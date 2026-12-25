// One HTTP/2 client connection (RFC 9113) on a dart:io RawSocket or
// RawSecureSocket, written for Lucia.
import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';

import '../h2/flow.dart';
import '../h2/frames.dart';
import '../h2/hpack.dart';

/// The error code [H2StreamHandler.onStreamReset] gets when the whole
/// connection failed (not an RFC 9113 code).
const int connectionLost = -1;

/// What a stream's owner hears from the connection.
abstract interface class H2StreamHandler {
  /// A complete header block arrived ([endStream] when it ends the stream).
  void onStreamHeaders(Map<String, String> headers, bool endStream);

  /// A piece of response body.
  void onStreamData(Uint8List piece);

  /// The peer ended the stream with END_STREAM on DATA.
  void onStreamEnd();

  /// The stream ended abnormally: [errorCode] is the RFC 9113 code
  /// (RST_STREAM from the peer, or the connection's failure); [unprocessed]
  /// when the peer never processed it; [reason] says what happened.
  void onStreamReset(int errorCode, String reason, {required bool unprocessed});
}

/// Settings and limits for one connection.
final class H2Settings {
  /// Creates settings.
  const H2Settings({
    this.initialWindowSize = 1 << 20,
    this.connectionWindowSize = 16 << 20,
    this.maxFrameSize = minMaxFrameSize,
    this.maxHeaderListSize = 64 * 1024,
    this.keepAliveInterval,
    this.keepAliveTimeout = const Duration(seconds: 20),
    this.keepAliveWithoutCalls = false,
    this.idleTimeout = const Duration(minutes: 5),
  });

  /// SETTINGS_INITIAL_WINDOW_SIZE sent: how much each response stream may
  /// buffer before the app reads it.
  final int initialWindowSize;

  /// The connection receive window.
  final int connectionWindowSize;

  /// SETTINGS_MAX_FRAME_SIZE sent.
  final int maxFrameSize;

  /// SETTINGS_MAX_HEADER_LIST_SIZE sent and enforced.
  final int maxHeaderListSize;

  /// Keepalive PING interval; null for none.
  final Duration? keepAliveInterval;

  /// How long to wait for a PING ACK.
  final Duration keepAliveTimeout;

  /// Whether to ping with no calls open.
  final bool keepAliveWithoutCalls;

  /// Close the connection after this long without calls.
  final Duration idleTimeout;
}

/// One client-opened stream.
final class H2Stream {
  H2Stream._(this._conn, this.handler, this._headers, this._endOnOpen)
    : recvWindow = ReceiveWindow(_conn.settings.initialWindowSize),
      sendWindow = SendWindow(_conn._peerInitialWindow);

  final H2Connection _conn;

  /// Who hears about this stream.
  final H2StreamHandler handler;

  /// The stream id; 0 until HEADERS went out.
  int id = 0;

  /// The state machine.
  final StreamMachine machine = StreamMachine();

  /// What this side may still send.
  final SendWindow sendWindow;

  /// What the peer may still send.
  final ReceiveWindow recvWindow;

  List<(String, String)>? _headers;
  final bool _endOnOpen;

  final Queue<_Chunk> _out = Queue();
  int _outBytes = 0;
  bool _endQueued = false;
  bool _inSendQueue = false;
  bool _paused = false;
  int _held = 0;
  bool _gotHeaders = false;

  // Where this stream's last DATA frame header is in the writer, to set
  // END_STREAM on it when the end comes before the flush.
  int _lastDataGen = -1;
  int _lastDataPos = -1;

  /// Whether the stream is over.
  bool get isClosed => machine.state == StreamState.closed;

  /// Queues [prefix] then [payload]; completes when both are written into
  /// the connection's buffer (flow control let them out).
  Future<void> send(Uint8List prefix, Uint8List payload) {
    if (_endQueued || isClosed) {
      return Future.error(StateError('stream closed for sending'));
    }
    final done = Completer<void>();
    _out.add(_Chunk(prefix, null));
    _out.add(_Chunk(payload, done));
    _outBytes += prefix.length + payload.length;
    _conn._queueSend(this);
    return done.future;
  }

  /// Ends the request side (END_STREAM after what is queued).
  void end() {
    if (_endQueued || isClosed) return;
    _endQueued = true;
    if (_out.isEmpty && id != 0) {
      if (_conn._patchEnd(this)) return;
    }
    _conn._queueSend(this);
  }

  /// Resets the stream with [errorCode] (CANCEL by default).
  void cancel([int errorCode = H2ErrorCode.cancel]) =>
      _conn._reset(this, errorCode);

  /// [n] bytes of response body were consumed by the app.
  void consumed(int n) {
    if (_paused) {
      _held += n;
      return;
    }
    _conn._giveBack(this, n);
  }

  /// Stops (true) or restarts (false) giving the peer more window.
  set paused(bool value) {
    if (_paused == value) return;
    _paused = value;
    if (!value && _held > 0) {
      final n = _held;
      _held = 0;
      _conn._giveBack(this, n);
    }
  }
}

final class _Chunk {
  _Chunk(this.bytes, this.done);
  final Uint8List bytes;
  int offset = 0;
  final Completer<void>? done;
}

final class _Out {
  _Out(this.bytes, this.offset, this.length);
  final Uint8List bytes;

  /// Where the bytes to send end in [bytes] (not a count).
  final int length;
  int offset;
}

/// An HTTP/2 client connection.
final class H2Connection implements FrameListener {
  H2Connection._(this._raw, this.settings, this.secure) {
    _reader = FrameReader(this, maxFrameSize: settings.maxFrameSize)
      ..onStreamError = _onStreamError;
    // The peer starts the connection window at 65535 and it can only
    // grow, so a smaller setting cannot be enforced.
    _recvConn = ReceiveWindow(
      settings.connectionWindowSize > 65535
          ? settings.connectionWindowSize
          : 65535,
    );
  }

  /// Connects to [host]:[port]. With [secure], TLS with ALPN `h2` (the
  /// server must choose it); otherwise h2c with prior knowledge. Completes
  /// once the server's first SETTINGS arrived.
  static Future<H2Connection> connect(
    String host,
    int port, {
    required bool secure,
    SecurityContext? context,
    bool Function(X509Certificate certificate)? onBadCertificate,
    Duration timeout = const Duration(seconds: 20),
    H2Settings settings = const H2Settings(),
  }) async {
    // One budget for the whole connect: TCP, TLS and the server's SETTINGS.
    final clock = Stopwatch()..start();
    final ConnectionTask<RawSocket> task = secure
        ? await RawSecureSocket.startConnect(
            host,
            port,
            context: context,
            onBadCertificate: onBadCertificate,
            supportedProtocols: const ['h2'],
          )
        : await RawSocket.startConnect(host, port);
    final RawSocket raw;
    try {
      raw = await task.socket.timeout(
        timeout,
        onTimeout: () {
          task.cancel();
          throw SocketException(
            'Connection timed out after ${timeout.inMilliseconds} ms',
            port: port,
          );
        },
      );
    } catch (_) {
      task.cancel();
      rethrow;
    }
    if (secure) {
      final protocol = (raw as RawSecureSocket).selectedProtocol;
      if (protocol != 'h2') {
        unawaited(raw.close());
        throw TlsException(
          'the server did not choose HTTP/2 with ALPN (got ${protocol ?? 'none'})',
        );
      }
    }
    try {
      raw.setOption(SocketOption.tcpNoDelay, true);
    } on Object {
      // Not every socket takes it.
    }
    final conn = H2Connection._(raw, settings, secure);
    conn._start();
    final left = timeout - clock.elapsed;
    try {
      await conn._ready.future.timeout(
        left > Duration.zero ? left : Duration.zero,
        onTimeout: () => throw SocketException(
          'no HTTP/2 SETTINGS from the server within ${timeout.inMilliseconds} ms',
          port: port,
        ),
      );
    } catch (_) {
      conn.destroy();
      rethrow;
    }
    return conn;
  }

  final RawSocket _raw;

  /// This side's settings.
  final H2Settings settings;

  /// Whether the connection runs over TLS.
  final bool secure;

  late final FrameReader _reader;
  final FrameWriter _w = FrameWriter();
  final HpackEncoder _encoder = HpackEncoder();
  final HpackDecoder _decoder = HpackDecoder();
  final HpackBuffer _headerOut = HpackBuffer();

  final Completer<void> _ready = Completer<void>();
  final Completer<void> _closedCompleter = Completer<void>();

  /// Completes when the socket is closed.
  Future<void> get done => _closedCompleter.future;

  // Peer settings.
  int _peerInitialWindow = 65535;
  int _peerMaxFrameSize = minMaxFrameSize;
  int _peerMaxStreams = 0x7fffffff;

  /// The peer's SETTINGS_MAX_HEADER_LIST_SIZE (advisory), or null.
  int? peerMaxHeaderListSize;

  final SendWindow _sendConn = SendWindow(65535);
  late final ReceiveWindow _recvConn;

  final Map<int, H2Stream> _streams = {};
  final Queue<H2Stream> _waiting = Queue();
  final Queue<H2Stream> _sendQueue = Queue();
  int _nextId = 1;
  int _lastOpened = 0;
  int _opening = 0; // streams with HEADERS sent and not closed

  // Header block being received.
  int _blockStream = 0;
  bool _blockEndStream = false;
  BytesBuilder? _block;

  // DATA frame being received.
  H2Stream? _dataStream;
  int _dataFlow = 0;
  int _dataDelivered = 0;

  // Socket writes.
  final Queue<_Out> _pending = Queue();
  int _pendingBytes = 0;
  bool _flushScheduled = false;
  static const _highWater = 1 << 20;

  bool _goingAway = false;
  bool _sentGoAway = false;
  bool _lingerAfterGoAway = false;
  bool _closed = false;
  int _goAwayLastId = 0x7fffffff;
  // Set by shutdown(): no new streams, but the ones already waiting for a
  // MAX_CONCURRENT_STREAMS slot still go out as slots free up.
  bool _draining = false;

  Timer? _keepAlive;
  Timer? _pingTimeout;
  int _pingCount = 0;
  Timer? _idle;

  /// Called when the peer sent GOAWAY or the connection can take no more
  /// streams; the owner should open a new connection for new calls.
  void Function()? onDraining;

  /// Called once when the connection closed, with the error if it failed.
  void Function(Object? error)? onClose;

  /// Called after [H2Settings.idleTimeout] with no streams; the connection
  /// is closed right after.
  void Function()? onIdle;

  /// Whether new streams may be opened here.
  bool get isUsable => !_goingAway && !_closed;

  /// Streams open or waiting.
  int get activeStreams => _streams.length + _waiting.length;

  void _start() {
    _raw.writeEventsEnabled = false;
    // Never cancelled: it ends with the socket.
    // ignore: cancel_subscriptions
    _raw.listen(
      _onEvent,
      onError: (Object e, StackTrace s) => _fail(e, 'socket error: $e'),
      onDone: () => _fail(null, 'connection closed'),
      cancelOnError: true,
    );
    _w.preface();
    _w.settings([
      (SettingId.enablePush, 0),
      (SettingId.initialWindowSize, settings.initialWindowSize),
      if (settings.maxFrameSize != minMaxFrameSize)
        (SettingId.maxFrameSize, settings.maxFrameSize),
      (SettingId.maxHeaderListSize, settings.maxHeaderListSize),
    ]);
    if (settings.connectionWindowSize > 65535) {
      final increment = settings.connectionWindowSize - 65535;
      _w.windowUpdate(0, increment);
    }
    _scheduleFlush();
    final interval = settings.keepAliveInterval;
    if (interval != null) {
      _keepAlive = Timer.periodic(interval, (_) => _ping());
    }
    _armIdle();
  }

  // ---- Reading ----

  void _onEvent(RawSocketEvent event) {
    switch (event) {
      case RawSocketEvent.read:
        _read();
      case RawSocketEvent.write:
        _drain();
      case RawSocketEvent.readClosed:
        _read();
        _fail(null, 'the server closed the connection');
      case RawSocketEvent.closed:
        _fail(null, 'connection closed');
    }
  }

  void _read() {
    if (_closed) {
      // Lingering after GOAWAY: drop what still comes.
      try {
        while (_raw.available() > 0) {
          if (_raw.read() == null) break;
        }
      } on Object {
        // Closing anyway.
      }
      return;
    }
    while (!_closed) {
      final Uint8List? data;
      try {
        final available = _raw.available();
        if (available <= 0) break;
        data = _raw.read(available > 65536 ? 65536 : available);
      } on Object catch (e) {
        _fail(e, 'read failed: $e');
        return;
      }
      if (data == null) break;
      try {
        _reader.add(data);
      } on H2Error catch (e) {
        if (e.streamId != 0) {
          final stream = _streams[e.streamId];
          if (stream != null) {
            _resetWith(stream, e.code, e.message);
          } else {
            _w.rstStream(e.streamId, e.code);
            _scheduleFlush();
          }
        } else {
          _connectionError(e.code, e.message);
          return;
        }
      } on HpackError catch (e) {
        _connectionError(H2ErrorCode.compressionError, e.message);
        return;
      } on Object catch (e, st) {
        // A bug in a stream listener: the reader's state is no longer
        // trustworthy, so end the connection rather than misparse frames,
        // and still report the error.
        _connectionError(H2ErrorCode.internalError, 'internal error: $e');
        Zone.current.handleUncaughtError(e, st);
        return;
      }
    }
  }

  void _onStreamError(H2Error e) {
    final stream = _streams[e.streamId];
    if (stream != null) {
      _resetWith(stream, e.code, e.message);
    } else {
      _w.rstStream(e.streamId, e.code);
      _owe();
    }
  }

  void _connectionError(int code, String message) {
    if (_closed) return;
    _sentGoAway = true;
    _w.goAway(_lastPeerStream, code, message.codeUnits.take(64).toList());
    _flushNow();
    _lingerAfterGoAway = _pending.isEmpty;
    _fail(H2Error(code, message), 'HTTP/2 ${H2ErrorCode.name(code)}: $message');
  }

  // Client: the peer opens no streams.
  int get _lastPeerStream => 0;

  @override
  void onDataStart(int streamId, int flowLength) {
    if (!_recvConn.receive(flowLength)) {
      throw const H2Error(
        H2ErrorCode.flowControlError,
        'connection window exceeded',
      );
    }
    // Connection credit goes back at once: each stream's own window bounds
    // what waits unread.
    final increment = _recvConn.consume(flowLength);
    if (increment > 0) {
      _w.windowUpdate(0, increment);
      _scheduleFlush();
    }
    _dataStream = null;
    _dataFlow = flowLength;
    _dataDelivered = 0;
    final stream = _streams[streamId];
    if (stream == null) {
      _checkKnown(streamId);
      return;
    }
    if (stream.machine.state != StreamState.open &&
        stream.machine.state != StreamState.halfClosedLocal) {
      _resetWith(stream, H2ErrorCode.streamClosed, 'DATA on a closed stream');
      return;
    }
    if (!stream._gotHeaders) {
      _resetWith(stream, H2ErrorCode.protocolError, 'DATA before HEADERS');
      return;
    }
    if (!stream.recvWindow.receive(flowLength)) {
      _resetWith(
        stream,
        H2ErrorCode.flowControlError,
        'stream window exceeded',
      );
      return;
    }
    _dataStream = stream;
  }

  @override
  void onDataPiece(int streamId, Uint8List piece) {
    final stream = _dataStream;
    if (stream == null || stream.isClosed) return;
    _dataDelivered += piece.length;
    stream.handler.onStreamData(piece);
  }

  @override
  void onDataEnd(int streamId, bool endStream) {
    final stream = _dataStream;
    _dataStream = null;
    if (stream == null || stream.isClosed) return;
    final padding = _dataFlow - _dataDelivered;
    if (padding > 0) _giveBack(stream, padding);
    if (endStream) {
      stream.machine.receive(endStream: true);
      stream.handler.onStreamEnd();
      _closeIfDone(stream);
    }
  }

  void _checkKnown(int streamId) {
    if (streamId.isEven) {
      throw H2Error(
        H2ErrorCode.protocolError,
        'frame on server stream $streamId',
      );
    }
    if (streamId > _lastOpened) {
      throw H2Error(
        H2ErrorCode.protocolError,
        'frame on idle stream $streamId',
      );
    }
    // A stream this side closed already: ignored.
  }

  @override
  void onHeaders(
    int streamId,
    Uint8List fragment,
    bool endStream,
    bool endHeaders,
  ) {
    _blockStream = streamId;
    _blockEndStream = endStream;
    if (endHeaders) {
      _headerBlock(fragment);
    } else {
      _block = BytesBuilder()..add(fragment);
    }
  }

  @override
  void onContinuation(int streamId, Uint8List fragment, bool endHeaders) {
    final block = _block!..add(fragment);
    if (block.length > settings.maxHeaderListSize * 2) {
      throw const H2Error(
        H2ErrorCode.enhanceYourCalm,
        'header block too large',
      );
    }
    if (endHeaders) {
      _block = null;
      _headerBlock(block.takeBytes());
    }
  }

  void _headerBlock(Uint8List block) {
    final headers = <String, String>{};
    final limit = settings.maxHeaderListSize;
    var size = 0;
    // Always decoded, to keep the HPACK state in step with the peer; past
    // the limit nothing more is kept (no strings joined).
    _decoder.decode(block, (name, value) {
      size += name.length + value.length + 32;
      if (size > limit) return;
      final old = headers[name];
      headers[name] = old == null ? value : '$old,$value';
    });
    final streamId = _blockStream;
    final stream = _streams[streamId];
    if (stream == null) {
      _checkKnown(streamId);
      return;
    }
    if (size > settings.maxHeaderListSize) {
      _resetWith(
        stream,
        H2ErrorCode.enhanceYourCalm,
        'header list of $size bytes, limit ${settings.maxHeaderListSize}',
        code: H2ErrorCode.enhanceYourCalm,
      );
      return;
    }
    final endStream = _blockEndStream;
    final error = stream.machine.receive(endStream: endStream);
    if (error != null) {
      _resetWith(
        stream,
        error,
        'HEADERS on a ${stream.machine.state.name} stream',
      );
      return;
    }
    if (!stream._gotHeaders) {
      final status = headers[':status'];
      if (status != null && status.length == 3 && status.startsWith('1')) {
        if (endStream) {
          _resetWith(
            stream,
            H2ErrorCode.protocolError,
            'informational response with END_STREAM',
          );
        }
        return; // 1xx: wait for the real response.
      }
      stream._gotHeaders = true;
    } else if (!endStream) {
      _resetWith(
        stream,
        H2ErrorCode.protocolError,
        'trailers without END_STREAM',
      );
      return;
    }
    stream.handler.onStreamHeaders(headers, endStream);
    if (endStream) _closeIfDone(stream);
  }

  @override
  void onRstStream(int streamId, int errorCode) {
    final stream = _streams[streamId];
    if (stream == null) {
      _checkKnown(streamId);
      return;
    }
    stream.machine.reset();
    _remove(stream);
    stream.handler.onStreamReset(
      errorCode,
      'the server reset the stream (${H2ErrorCode.name(errorCode)})',
      unprocessed: errorCode == H2ErrorCode.refusedStream,
    );
  }

  @override
  void onSettings(bool ack, List<(int, int)> values) {
    if (ack) return;
    for (final (id, value) in values) {
      switch (id) {
        case SettingId.headerTableSize:
          _encoder.setMaxTableSize(value);
        case SettingId.enablePush:
          // RFC 9113 6.5.2: a server must not send ENABLE_PUSH = 1.
          if (value != 0) {
            throw const H2Error(
              H2ErrorCode.protocolError,
              'ENABLE_PUSH from a server must be 0',
            );
          }
        case SettingId.maxConcurrentStreams:
          _peerMaxStreams = value;
        case SettingId.initialWindowSize:
          if (value > maxWindow) {
            throw const H2Error(
              H2ErrorCode.flowControlError,
              'INITIAL_WINDOW_SIZE too large',
            );
          }
          final delta = value - _peerInitialWindow;
          _peerInitialWindow = value;
          for (final stream in _streams.values) {
            if (!stream.sendWindow.adjust(delta)) {
              throw const H2Error(
                H2ErrorCode.flowControlError,
                'window overflow',
              );
            }
          }
          for (final stream in _waiting) {
            stream.sendWindow.size = value;
          }
          for (final stream in _streams.values) {
            if (stream._out.isNotEmpty && !stream._inSendQueue) {
              stream._inSendQueue = true;
              _sendQueue.add(stream);
            }
          }
        case SettingId.maxFrameSize:
          if (value < minMaxFrameSize || value > maxMaxFrameSize) {
            throw const H2Error(
              H2ErrorCode.protocolError,
              'MAX_FRAME_SIZE out of range',
            );
          }
          _peerMaxFrameSize = value;
        case SettingId.maxHeaderListSize:
          peerMaxHeaderListSize = value;
        default:
        // Unknown settings are ignored.
      }
    }
    _w.settingsAck();
    _owe();
    if (_closed) return;
    if (!_ready.isCompleted) _ready.complete();
    _startWaiting();
    _writeData();
  }

  @override
  void onPing(bool ack, Uint8List payload) {
    if (ack) {
      _pingTimeout?.cancel();
      _pingTimeout = null;
      return;
    }
    _w.ping(payload, ack: true);
    _owe();
  }

  // Control-frame replies (PING and SETTINGS ACKs, resets) written since
  // the socket last took everything: a peer that floods them without
  // reading would make them pile up (RFC 9113 10.5).
  int _owed = 0;
  static const _maxOwed = 10000;

  void _owe() {
    if (++_owed > _maxOwed) {
      _connectionError(H2ErrorCode.enhanceYourCalm, 'control frame flood');
      return;
    }
    _scheduleFlush();
  }

  @override
  void onGoAway(int lastStreamId, int errorCode, Uint8List debugData) {
    _goingAway = true;
    _draining = false;
    if (lastStreamId < _goAwayLastId) _goAwayLastId = lastStreamId;
    final reason = 'the server sent GOAWAY (${H2ErrorCode.name(errorCode)})';
    for (final stream in _streams.values.toList()) {
      if (stream.id > lastStreamId) {
        stream.machine.reset();
        _remove(stream);
        stream.handler.onStreamReset(
          H2ErrorCode.refusedStream,
          reason,
          unprocessed: true,
        );
      }
    }
    _failWaiting(reason);
    onDraining?.call();
    if (_streams.isEmpty) close();
  }

  @override
  void onWindowUpdate(int streamId, int increment) {
    if (streamId == 0) {
      if (increment == 0) {
        throw const H2Error(H2ErrorCode.protocolError, 'WINDOW_UPDATE of 0');
      }
      if (!_sendConn.grow(increment)) {
        throw const H2Error(
          H2ErrorCode.flowControlError,
          'connection window overflow',
        );
      }
    } else {
      final stream = _streams[streamId];
      if (stream == null) {
        _checkKnown(streamId);
        return;
      }
      if (increment == 0) {
        _resetWith(stream, H2ErrorCode.protocolError, 'WINDOW_UPDATE of 0');
        return;
      }
      if (!stream.sendWindow.grow(increment)) {
        _resetWith(
          stream,
          H2ErrorCode.flowControlError,
          'stream window overflow',
        );
        return;
      }
      if (stream._out.isNotEmpty || stream._endQueued) _queueSend(stream);
    }
    _writeData();
  }

  // ---- Streams ----

  /// Opens a stream sending [headers] (HEADERS, END_STREAM with
  /// [endStream]). Waits in order when MAX_CONCURRENT_STREAMS is reached.
  /// Throws [StateError] when the connection takes no new streams.
  H2Stream open(
    H2StreamHandler handler,
    List<(String, String)> headers, {
    bool endStream = false,
  }) {
    if (!isUsable) throw StateError('connection not usable');
    final stream = H2Stream._(this, handler, headers, endStream);
    _idle?.cancel();
    _idle = null;
    if (_opening < _peerMaxStreams && _waiting.isEmpty) {
      _sendHeaders(stream);
    } else {
      _waiting.add(stream);
    }
    return stream;
  }

  void _sendHeaders(H2Stream stream) {
    final id = _nextId;
    _nextId += 2;
    stream.id = id;
    _lastOpened = id;
    _opening++;
    _streams[id] = stream;
    final headers = stream._headers!;
    stream._headers = null;
    _headerOut.clear();
    _encoder.encode(headers, _headerOut, sensitive: _isSensitive);
    final end = stream._endOnOpen;
    // A large block would be queued as a view into _headerOut, which the
    // next stream reuses before the flush: copy it.
    final block = _headerOut.bytes;
    _w.headers(
      id,
      block.length >= FrameWriter.zeroCopyFrom
          ? Uint8List.fromList(block)
          : block,
      endStream: end,
      maxFrameSize: _peerMaxFrameSize,
    );
    stream.machine.sendHeaders(endStream: end);
    if (end) stream._endQueued = true;
    _scheduleFlush();
    if (_nextId > 0x7fffffff) {
      // Out of stream ids: new calls go to a new connection.
      _goingAway = true;
      onDraining?.call();
    }
    if (stream._out.isNotEmpty || (stream._endQueued && !end)) {
      _queueSend(stream);
    }
  }

  static bool _isSensitive(String name) =>
      name == 'authorization' ||
      name == 'cookie' ||
      name == 'proxy-authorization' ||
      name.endsWith('-bin');

  bool _startScheduled = false;

  // A microtask later: calls cancelled in the same burst (one token, a
  // terminate) leave the queue first instead of going out as HEADERS
  // followed at once by RST_STREAM.
  void _startWaitingSoon() {
    if (_startScheduled || _waiting.isEmpty) return;
    _startScheduled = true;
    scheduleMicrotask(() {
      _startScheduled = false;
      if (!_closed) _startWaiting();
    });
  }

  void _startWaiting() {
    while (_waiting.isNotEmpty &&
        _opening < _peerMaxStreams &&
        (isUsable || (_draining && !_closed && _nextId <= 0x7fffffff))) {
      _sendHeaders(_waiting.removeFirst());
    }
    if (_goingAway && !_closed && _streams.isEmpty) {
      // Draining with nothing open and no slot to start the rest: they
      // would wait forever.
      _failWaiting('the channel is shutting down');
      close();
    }
  }

  void _queueSend(H2Stream stream) {
    if (stream.id == 0 || stream._inSendQueue) return;
    stream._inSendQueue = true;
    _sendQueue.add(stream);
    _writeData();
  }

  /// Writes DATA for queued streams while windows and the socket allow,
  /// one frame per stream in turn.
  void _writeData() {
    while (_sendQueue.isNotEmpty && !_closed && _pendingBytes < _highWater) {
      final stream = _sendQueue.removeFirst();
      stream._inSendQueue = false;
      if (stream.isClosed || !stream.machine.canSend) continue;
      if (stream._out.isEmpty) {
        if (stream._endQueued) _writeEnd(stream);
        continue;
      }
      final window = stream.sendWindow.size < _sendConn.size
          ? stream.sendWindow.size
          : _sendConn.size;
      if (window <= 0) {
        // Waits for WINDOW_UPDATE (stream) or is queued again (connection).
        if (_sendConn.size <= 0 && stream.sendWindow.size > 0) {
          stream._inSendQueue = true;
          _sendQueue.addFirst(stream);
          return;
        }
        continue;
      }
      var budget = window < _peerMaxFrameSize ? window : _peerMaxFrameSize;
      // One frame: as many queued bytes as fit.
      final frameLength = budget < stream._outBytes ? budget : stream._outBytes;
      final last = frameLength == stream._outBytes;
      final end = last && stream._endQueued;
      _w.frameHeader(
        frameLength,
        FrameType.data,
        end ? FrameFlag.endStream : 0,
        stream.id,
      );
      if (!end) {
        stream._lastDataGen = _w.generation;
        stream._lastDataPos = _w.lastHeaderPos;
      }
      budget = frameLength;
      while (budget > 0) {
        final chunk = stream._out.first;
        final left = chunk.bytes.length - chunk.offset;
        final take = left < budget ? left : budget;
        _w.bytes(chunk.bytes, chunk.offset, chunk.offset + take);
        chunk.offset += take;
        budget -= take;
        if (chunk.offset == chunk.bytes.length) {
          stream._out.removeFirst();
          chunk.done?.complete();
        }
      }
      // Empty chunks (empty messages) complete too.
      while (stream._out.isNotEmpty && stream._out.first.bytes.isEmpty) {
        stream._out.removeFirst().done?.complete();
      }
      stream._outBytes -= frameLength;
      stream.sendWindow.use(frameLength);
      _sendConn.use(frameLength);
      if (end) {
        stream.machine.sendEnd();
        _closeIfDone(stream);
      }
      _scheduleFlush();
      if (stream._out.isNotEmpty || (stream._endQueued && !end)) {
        stream._inSendQueue = true;
        _sendQueue.add(stream);
      }
    }
  }

  void _writeEnd(H2Stream stream) {
    _w.frameHeader(0, FrameType.data, FrameFlag.endStream, stream.id);
    stream.machine.sendEnd();
    _scheduleFlush();
    _closeIfDone(stream);
  }

  /// Sets END_STREAM on [stream]'s last DATA frame if it is still in the
  /// write buffer; true when done.
  bool _patchEnd(H2Stream stream) {
    if (!stream.machine.canSend) return false;
    if (stream._lastDataGen != _w.generation || stream._lastDataPos < 0) {
      return false;
    }
    _w.setFlag(stream._lastDataPos, FrameFlag.endStream);
    stream._lastDataPos = -1;
    stream.machine.sendEnd();
    _closeIfDone(stream);
    return true;
  }

  void _giveBack(H2Stream stream, int n) {
    if (stream.isClosed ||
        stream.machine.state == StreamState.halfClosedRemote) {
      return;
    }
    final increment = stream.recvWindow.consume(n);
    if (increment > 0) {
      _w.windowUpdate(stream.id, increment);
      _scheduleFlush();
    }
  }

  void _reset(H2Stream stream, int errorCode) {
    if (stream.id == 0) {
      _waiting.remove(stream);
      stream.machine.reset();
      _failChunks(stream);
      _armIdleIfEmpty();
      return;
    }
    if (stream.isClosed) return;
    stream.machine.reset();
    _w.rstStream(stream.id, errorCode);
    _scheduleFlush();
    _remove(stream);
  }

  void _resetWith(H2Stream stream, int errorCode, String reason, {int? code}) {
    _reset(stream, errorCode);
    stream.handler.onStreamReset(code ?? errorCode, reason, unprocessed: false);
  }

  void _closeIfDone(H2Stream stream) {
    if (stream.machine.state == StreamState.closed) _remove(stream);
  }

  void _remove(H2Stream stream) {
    if (_streams.remove(stream.id) == null) return;
    _opening--;
    if (_dataStream == stream) _dataStream = null;
    _failChunks(stream);
    _startWaitingSoon();
    if (_streams.isEmpty && _waiting.isEmpty && _goingAway) {
      close();
    } else {
      _armIdleIfEmpty();
    }
  }

  void _failChunks(H2Stream stream) {
    while (stream._out.isNotEmpty) {
      final done = stream._out.removeFirst().done;
      if (done != null && !done.isCompleted) {
        done.completeError(StateError('stream closed'));
        done.future.ignore();
      }
    }
    stream._outBytes = 0;
  }

  void _failWaiting(String reason) {
    while (_waiting.isNotEmpty) {
      final stream = _waiting.removeFirst();
      stream.machine.reset();
      _failChunks(stream);
      stream.handler.onStreamReset(
        H2ErrorCode.refusedStream,
        reason,
        unprocessed: true,
      );
    }
  }

  // ---- Timers ----

  void _ping() {
    if (_closed || _pingTimeout != null) return;
    if (_streams.isEmpty && !settings.keepAliveWithoutCalls) return;
    final payload = Uint8List(8);
    final n = ++_pingCount;
    for (var i = 0; i < 8; i++) {
      payload[7 - i] = (n >> (8 * i)) & 0xff;
    }
    _w.ping(payload);
    _scheduleFlush();
    _pingTimeout = Timer(settings.keepAliveTimeout, () {
      _pingTimeout = null;
      _fail(
        const SocketException('keepalive ping not answered'),
        'keepalive ping not answered within ${settings.keepAliveTimeout.inMilliseconds} ms',
      );
    });
  }

  void _armIdleIfEmpty() {
    if (_streams.isEmpty && _waiting.isEmpty) _armIdle();
  }

  void _armIdle() {
    if (_closed) return;
    _idle?.cancel();
    _idle = Timer(settings.idleTimeout, () {
      _idle = null;
      if (_streams.isNotEmpty || _waiting.isNotEmpty) return;
      _goingAway = true;
      onIdle?.call();
      close();
    });
  }

  // ---- Closing ----

  /// Sends GOAWAY(NO_ERROR), takes no new streams, and closes once the open
  /// ones end. Streams already waiting for a MAX_CONCURRENT_STREAMS slot
  /// still go out as slots free up.
  void shutdown() {
    if (_closed) return;
    // With no stream open, nothing frees a slot for the waiting ones.
    _draining = _streams.isNotEmpty && _nextId <= 0x7fffffff;
    _goingAway = true;
    if (!_sentGoAway) {
      _sentGoAway = true;
      _w.goAway(_lastPeerStream, H2ErrorCode.noError);
      _scheduleFlush();
    }
    if (!_draining) _failWaiting('the channel is shutting down');
    if (_streams.isEmpty) close();
  }

  /// Sends GOAWAY and closes after the last write.
  void close() {
    if (_closed) return;
    if (!_sentGoAway) {
      _sentGoAway = true;
      _w.goAway(_lastPeerStream, H2ErrorCode.noError);
    }
    _goingAway = true;
    _flushNow();
    _lingerAfterGoAway = _pending.isEmpty;
    _fail(null, 'connection closed');
  }

  /// Closes the socket at once; open streams fail.
  void destroy() => _fail(null, 'connection closed');

  void _fail(Object? error, String reason) {
    if (_closed) return;
    _closed = true;
    _goingAway = true;
    _keepAlive?.cancel();
    _pingTimeout?.cancel();
    _idle?.cancel();
    for (final stream in _streams.values.toList()) {
      stream.machine.reset();
      _failChunks(stream);
      stream.handler.onStreamReset(connectionLost, reason, unprocessed: false);
    }
    _streams.clear();
    _failWaiting(reason);
    // Unwritten bytes (a final GOAWAY) get one last try.
    if (_pending.isNotEmpty) {
      try {
        for (final out in _pending) {
          final n = _raw.write(out.bytes, out.offset, out.length - out.offset);
          if (n < out.length - out.offset) break;
        }
      } on Object {
        // Closing anyway.
      }
    }
    _pending.clear();
    _pendingBytes = 0;
    if (_lingerAfterGoAway) {
      // Let the peer read the GOAWAY: no more sending, keep reading (and
      // dropping) for a moment, then close. Closing with unread input at
      // once can make the OS reset the connection, losing the GOAWAY.
      try {
        _raw.shutdown(SocketDirection.send);
      } on Object {
        // Closing anyway.
      }
      Timer(const Duration(milliseconds: 100), () {
        unawaited(_raw.close().then((_) {}, onError: (Object _) {}));
      });
    } else {
      unawaited(_raw.close().then((_) {}, onError: (Object _) {}));
    }
    if (!_ready.isCompleted) {
      _ready.completeError(error ?? SocketException(reason));
      _ready.future.ignore();
    }
    if (!_closedCompleter.isCompleted) _closedCompleter.complete();
    onClose?.call(error);
  }

  // ---- Writing ----

  void _scheduleFlush() {
    if (_flushScheduled || _closed) return;
    _flushScheduled = true;
    // Two hops: work queued by callbacks of this turn (a request's END_STREAM
    // after its message) joins the same socket write.
    scheduleMicrotask(_flushHop);
  }

  // Made once: while a large message goes out, a flush is scheduled for
  // nearly every frame (each WINDOW_UPDATE lets one more out).
  late final void Function() _flushHop = () => scheduleMicrotask(_flushCall);
  late final void Function() _flushCall = _flush;
  late final int Function(Uint8List, int, int) _writeRange = (b, s, e) =>
      _raw.write(b, s, e - s);

  void _flush() {
    _flushScheduled = false;
    _flushNow();
  }

  void _flushNow() {
    if (_closed || _w.isEmpty) return;
    try {
      if (_pending.isEmpty) {
        // Straight from the writer to the socket: frame headers from its
        // buffer, payloads from the caller's lists. Nothing is copied or
        // allocated unless the socket takes less than offered.
        final rest = _w.flushTo(_writeRange);
        if (rest == null) {
          _owed = 0;
          return;
        }
        for (final (bytes, start, end) in rest) {
          _pending.add(_Out(bytes, start, end));
          _pendingBytes += end - start;
        }
        _raw.writeEventsEnabled = true;
        return;
      }
      for (final (bytes, start, end) in _w.takeRanges()) {
        _pending.add(_Out(bytes, start, end));
        _pendingBytes += end - start;
      }
      _drain();
    } on Object catch (e) {
      _fail(e, 'write failed: $e');
    }
  }

  void _drain() {
    try {
      while (_pending.isNotEmpty && !_closed) {
        final out = _pending.first;
        final n = _raw.write(out.bytes, out.offset, out.length - out.offset);
        out.offset += n;
        _pendingBytes -= n;
        if (out.offset < out.length) {
          _raw.writeEventsEnabled = true;
          return;
        }
        _pending.removeFirst();
      }
    } on Object catch (e) {
      _fail(e, 'write failed: $e');
      return;
    }
    if (_closed) return;
    _owed = 0;
    _raw.writeEventsEnabled = false;
    if (_sendQueue.isNotEmpty) _writeData();
  }
}
