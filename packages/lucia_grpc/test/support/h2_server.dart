// A tiny HTTP/2 + gRPC server for the end-to-end tests, on dart:io
// ServerSocket. Just enough of RFC 9113 to drive the client: flow control
// both ways, GOAWAY, RST_STREAM, PING, trailers-only answers.
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lucia_grpc/src/framing.dart';
import 'package:lucia_grpc/src/h2/frames.dart';
import 'package:lucia_grpc/src/h2/hpack.dart';

typedef Handler = Future<void> Function(ServerCall call);

/// The server.
final class TestServer {
  TestServer._(this._socket, this.handlers, this.options);

  final Stream<Socket> _socket;
  final Map<String, Handler> handlers;
  final ServerOptions options;
  late final int port;
  late final Future<void> Function() _close;

  final List<ServerConn> connections = [];

  /// Every call the server saw, in order.
  final List<ServerCall> calls = [];

  static Future<TestServer> start(
    Map<String, Handler> handlers, {
    ServerOptions options = const ServerOptions(),
    SecurityContext? tls,
    int port = 0,
  }) async {
    if (tls != null) {
      // SecureServerSocket's supportedProtocols alone did not select h2 on
      // the work Mac (Dart 3.14.0); setting it on the context does.
      tls.setAlpnProtocols(const ['h2'], true);
      final s = await SecureServerSocket.bind(
        InternetAddress.loopbackIPv4,
        port,
        tls,
        supportedProtocols: const ['h2'],
      );
      final server = TestServer._(s, handlers, options)..port = s.port;
      server._close = s.close;
      server._listen();
      return server;
    }
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, port);
    final server = TestServer._(s, handlers, options)..port = s.port;
    server._close = s.close;
    server._listen();
    return server;
  }

  void _listen() {
    _socket.listen((socket) {
      connections.add(ServerConn(this, socket));
    });
  }

  /// Closes the listening socket and every connection.
  Future<void> stop() async {
    await _close();
    for (final c in List.of(connections)) {
      c.destroy();
    }
  }
}

final class ServerOptions {
  const ServerOptions({
    this.initialWindowSize = 1 << 20,
    this.autoCredit = true,
    this.maxConcurrentStreams,
    this.answerPings = true,
    this.headerTableSize,
  });

  /// SETTINGS_INITIAL_WINDOW_SIZE the server sends.
  final int initialWindowSize;

  /// Whether request data is credited back as it arrives (else the
  /// handler calls [ServerCall.credit]).
  final bool autoCredit;

  final int? maxConcurrentStreams;
  final bool answerPings;
  final int? headerTableSize;
}

final class ServerConn implements FrameListener {
  ServerConn(this.server, this.socket) {
    reader = FrameReader(this);
    socket.setOption(SocketOption.tcpNoDelay, true);
    socket.listen(_onData, onError: (Object _) => destroy(), onDone: destroy);
    w.settings([
      (SettingId.initialWindowSize, server.options.initialWindowSize),
      if (server.options.maxConcurrentStreams != null)
        (SettingId.maxConcurrentStreams, server.options.maxConcurrentStreams!),
      if (server.options.headerTableSize != null)
        (SettingId.headerTableSize, server.options.headerTableSize!),
    ]);
    flush();
  }

  final TestServer server;
  final Socket socket;
  late final FrameReader reader;
  final FrameWriter w = FrameWriter();
  final HpackDecoder decoder = HpackDecoder();
  final HpackEncoder encoder = HpackEncoder();
  final HpackBuffer out = HpackBuffer();
  final Map<int, ServerCall> streams = {};
  int lastStream = 0;
  int sendWindow = 65535;
  int peerInitialWindow = 65535;
  int peerMaxFrame = 16384;
  bool closed = false;
  int pingsReceived = 0;
  int windowUpdatesReceived = 0;

  final Uint8List _preface = Uint8List(24);
  int _prefaceFill = 0;
  BytesBuilder? _block;
  int _blockStream = 0;
  bool _blockEnd = false;

  void _onData(Uint8List data) {
    if (closed) return;
    var chunk = data;
    if (_prefaceFill < 24) {
      final take = 24 - _prefaceFill < chunk.length
          ? 24 - _prefaceFill
          : chunk.length;
      _preface.setRange(_prefaceFill, _prefaceFill + take, chunk);
      _prefaceFill += take;
      chunk = Uint8List.sublistView(chunk, take);
      if (_prefaceFill == 24 &&
          String.fromCharCodes(_preface) !=
              'PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n') {
        destroy();
        return;
      }
    }
    try {
      reader.add(chunk);
    } on H2Error catch (e) {
      w.goAway(lastStream, e.code);
      flush();
      destroy();
    }
  }

  void flush() {
    if (closed || w.isEmpty) return;
    for (final c in w.take()) {
      socket.add(c);
    }
  }

  void destroy() {
    if (closed) return;
    closed = true;
    for (final call in streams.values) {
      call._cancel();
    }
    socket.destroy();
    server.connections.remove(this);
  }

  /// Sends GOAWAY with [lastStreamId] (default: the last stream seen).
  void goAway({int? lastStreamId, int code = H2ErrorCode.noError}) {
    w.goAway(lastStreamId ?? lastStream, code);
    flush();
  }

  @override
  void onDataStart(int streamId, int flowLength) {
    // Connection credit at once; the stream's per its call.
    if (flowLength > 0) w.windowUpdate(0, flowLength);
    flush();
    _dataCall = streams[streamId];
    _dataCall?._flow += flowLength;
  }

  ServerCall? _dataCall;

  @override
  void onDataPiece(int streamId, Uint8List piece) {
    _dataCall?._data(piece);
  }

  @override
  void onDataEnd(int streamId, bool endStream) {
    final call = _dataCall;
    if (call == null) return;
    if (server.options.autoCredit) call.credit(call._flow);
    if (endStream) call._endRequests();
  }

  @override
  void onHeaders(
    int streamId,
    Uint8List fragment,
    bool endStream,
    bool endHeaders,
  ) {
    _blockStream = streamId;
    _blockEnd = endStream;
    if (endHeaders) {
      _headers(Uint8List.fromList(fragment));
    } else {
      _block = BytesBuilder()..add(fragment);
    }
  }

  @override
  void onContinuation(int streamId, Uint8List fragment, bool endHeaders) {
    _block!.add(fragment);
    if (endHeaders) _headers(_block!.takeBytes());
  }

  void _headers(Uint8List block) {
    final headers = <String, String>{};
    decoder.decode(block, (n, v) {
      headers[n] = headers.containsKey(n) ? '${headers[n]},$v' : v;
    });
    final existing = streams[_blockStream];
    if (existing != null) {
      // Request trailers are not used by gRPC; treat as end.
      if (_blockEnd) existing._endRequests();
      return;
    }
    lastStream = _blockStream;
    final call = ServerCall._(this, _blockStream, headers);
    streams[_blockStream] = call;
    server.calls.add(call);
    if (_blockEnd) call._endRequests();
    final handler = server.handlers[headers[':path']];
    if (handler == null) {
      call.trailersOnly(12, message: 'no handler for ${headers[':path']}');
      return;
    }
    unawaited(
      handler(call).catchError((Object e) {
        if (!call.done && !call.isCancelled)
          call.trailersOnly(13, message: '$e');
      }),
    );
  }

  @override
  void onRstStream(int streamId, int errorCode) {
    streams.remove(streamId)?._cancel(errorCode);
  }

  @override
  void onSettings(bool ack, List<(int, int)> settings) {
    if (ack) return;
    for (final (id, value) in settings) {
      if (id == SettingId.initialWindowSize) {
        final delta = value - peerInitialWindow;
        peerInitialWindow = value;
        for (final s in streams.values) {
          s._window += delta;
        }
      } else if (id == SettingId.maxFrameSize) {
        peerMaxFrame = value;
      } else if (id == SettingId.headerTableSize) {
        encoder.setMaxTableSize(value);
      }
    }
    w.settingsAck();
    flush();
    _pump();
  }

  @override
  void onPing(bool ack, Uint8List payload) {
    if (ack) return;
    pingsReceived++;
    if (!server.options.answerPings) return;
    w.ping(payload, ack: true);
    flush();
  }

  @override
  void onGoAway(int lastStreamId, int errorCode, Uint8List debugData) {}

  @override
  void onWindowUpdate(int streamId, int increment) {
    windowUpdatesReceived++;
    if (streamId == 0) {
      sendWindow += increment;
    } else {
      streams[streamId]?._window += increment;
    }
    _pump();
  }

  void writeHeaders(int id, Map<String, String> headers, {required bool end}) {
    out.clear();
    encoder.encode([for (final e in headers.entries) (e.key, e.value)], out);
    w.headers(
      id,
      Uint8List.fromList(out.bytes),
      endStream: end,
      maxFrameSize: peerMaxFrame,
    );
    flush();
  }

  void _pump() {
    var progress = true;
    while (progress && !closed) {
      progress = false;
      for (final call in streams.values.toList()) {
        if (call._pending.isEmpty) continue;
        final room = [
          sendWindow,
          call._window,
          peerMaxFrame,
        ].reduce((a, b) => a < b ? a : b);
        if (room <= 0) continue;
        final chunk = call._pending.first;
        final n = chunk.$1.length - call._offset < room
            ? chunk.$1.length - call._offset
            : room;
        w.frameHeader(n, FrameType.data, 0, call.id);
        w.bytes(chunk.$1, call._offset, call._offset + n);
        sendWindow -= n;
        call._window -= n;
        call.bytesSent += n;
        call._offset += n;
        if (call._offset == chunk.$1.length) {
          call._pending.removeFirst();
          call._offset = 0;
          chunk.$2.complete();
        }
        progress = true;
      }
      flush();
    }
    for (final call in streams.values.toList()) {
      if (call._pending.isEmpty && call._afterDrain != null) {
        final f = call._afterDrain!;
        call._afterDrain = null;
        f();
      }
    }
  }
}

/// One request on the server.
final class ServerCall {
  ServerCall._(this.conn, this.id, this.headers)
    : _window = conn.peerInitialWindow;

  final ServerConn conn;
  final int id;
  final Map<String, String> headers;

  int _window;
  int get debugWindow => _window;
  int _flow = 0;
  int bytesSent = 0;
  int creditGiven = 0;
  int bytesReceived = 0;
  final Queue<(Uint8List, Completer<void>)> _pending = Queue();
  int _offset = 0;
  void Function()? _afterDrain;
  bool _sentHeaders = false;
  bool done = false;
  int? resetCode;

  late final GrpcDeframer _deframer = GrpcDeframer((payload, flags) {
    _requests.add((Uint8List.fromList(payload), flags == 1));
  }, maxMessageBytes: 1 << 30);
  final StreamController<(Uint8List, bool)> _requests = StreamController();
  final Completer<void> _cancelled = Completer();

  /// Request messages: payload and compressed flag.
  Stream<(Uint8List, bool)> get requests => _requests.stream;

  /// Payloads only.
  Stream<Uint8List> get messages => _requests.stream.map((m) => m.$1);

  /// Completes when the client reset the stream.
  Future<void> get cancelled => _cancelled.future;

  bool get isCancelled => _cancelled.isCompleted;

  void _data(Uint8List piece) {
    bytesReceived += piece.length;
    _deframer.add(piece);
  }

  void _endRequests() {
    if (!_requests.isClosed) unawaited(_requests.close());
  }

  void _cancel([int code = H2ErrorCode.cancel]) {
    resetCode = code;
    done = true;
    if (!_cancelled.isCompleted) _cancelled.complete();
    if (!_requests.isClosed) {
      _requests.addError(StateError('cancelled'));
      unawaited(_requests.close());
    }
    for (final p in _pending) {
      if (!p.$2.isCompleted) p.$2.completeError(StateError('cancelled'));
      p.$2.future.ignore();
    }
    _pending.clear();
  }

  /// Gives the client [n] more bytes of window on this stream.
  void credit(int n) {
    if (n <= 0 || done) return;
    _flow -= n;
    creditGiven += n;
    conn.w.windowUpdate(id, n);
    conn.flush();
  }

  void sendHeaders([Map<String, String> extra = const {}]) {
    if (_sentHeaders || done) return;
    _sentHeaders = true;
    conn.writeHeaders(id, {
      ':status': '200',
      'content-type': 'application/grpc',
      ...extra,
    }, end: false);
  }

  /// Sends one message; completes when all of it went out.
  Future<void> send(List<int> payload, {bool compressed = false}) {
    if (done) return Future.error(StateError('done'));
    sendHeaders();
    final done0 = Completer<void>();
    _pending.add((grpcFrame(payload, compressed: compressed), done0));
    conn._pump();
    return done0.future;
  }

  /// Sends a UTF-8 string message.
  Future<void> sendText(String text) => send(utf8.encode(text));

  /// Ends with trailers after everything queued went out.
  void finish(
    int status, {
    String? message,
    Map<String, String> extra = const {},
  }) {
    if (done) return;
    void write() {
      if (done) return;
      done = true;
      if (!_sentHeaders) {
        sendHeaders();
      }
      conn.writeHeaders(id, {
        'grpc-status': '$status',
        if (message != null) 'grpc-message': message,
        ...extra,
      }, end: true);
      conn.streams.remove(id);
    }

    if (_pending.isEmpty) {
      write();
    } else {
      _afterDrain = write;
    }
  }

  /// A Trailers-Only response.
  void trailersOnly(
    int status, {
    String? message,
    Map<String, String> extra = const {},
  }) {
    if (done) return;
    done = true;
    _sentHeaders = true;
    conn.writeHeaders(id, {
      ':status': '200',
      'content-type': 'application/grpc',
      'grpc-status': '$status',
      if (message != null) 'grpc-message': message,
      ...extra,
    }, end: true);
    conn.streams.remove(id);
  }

  /// Sends a raw header block (for odd responses).
  void rawHeaders(Map<String, String> headers, {required bool end}) {
    _sentHeaders = true;
    conn.writeHeaders(id, headers, end: end);
    if (end) {
      done = true;
      conn.streams.remove(id);
    }
  }

  /// Resets the stream.
  void reset(int code) {
    done = true;
    conn.w.rstStream(id, code);
    conn.flush();
    conn.streams.remove(id);
  }
}
