// A hostile HTTP/2 server for adversarial tests of the lucia_grpc client.
//
// dart:io only. It speaks just enough HTTP/2 to get a client past the
// connection preface, then hands control to a scenario that can send any
// byte sequence, valid or not.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// HTTP/2 frame types (RFC 9113 section 6).
abstract final class Ft {
  static const data = 0x0;
  static const headers = 0x1;
  static const priority = 0x2;
  static const rstStream = 0x3;
  static const settings = 0x4;
  static const pushPromise = 0x5;
  static const ping = 0x6;
  static const goaway = 0x7;
  static const windowUpdate = 0x8;
  static const continuation = 0x9;
}

/// Frame flags.
abstract final class Ff {
  static const endStream = 0x1;
  static const ack = 0x1;
  static const endHeaders = 0x4;
  static const padded = 0x8;
}

/// One parsed frame received from the client.
class Frame {
  Frame(this.type, this.flags, this.stream, this.payload);
  final int type;
  final int flags;
  final int stream;
  final Uint8List payload;
  @override
  String toString() =>
      'Frame(type=$type flags=0x${flags.toRadixString(16)} stream=$stream len=${payload.length})';
}

/// Encodes one frame.
Uint8List frame(
  int type,
  int flags,
  int stream,
  List<int> payload, {
  int? lengthOverride,
}) {
  final len = lengthOverride ?? payload.length;
  final b = BytesBuilder(copy: false)
    ..add([(len >> 16) & 0xff, (len >> 8) & 0xff, len & 0xff, type, flags])
    ..add([
      (stream >> 24) & 0x7f,
      (stream >> 16) & 0xff,
      (stream >> 8) & 0xff,
      stream & 0xff,
    ])
    ..add(payload);
  return b.takeBytes();
}

List<int> u32(int v) => [
  (v >> 24) & 0xff,
  (v >> 16) & 0xff,
  (v >> 8) & 0xff,
  v & 0xff,
];

Uint8List settingsFrame(Map<int, int> s, {bool ack = false}) {
  final p = <int>[];
  s.forEach(
    (k, v) => p
      ..add((k >> 8) & 0xff)
      ..add(k & 0xff)
      ..addAll(u32(v)),
  );
  return frame(Ft.settings, ack ? Ff.ack : 0, 0, p);
}

Uint8List windowUpdate(int stream, int inc) =>
    frame(Ft.windowUpdate, 0, stream, u32(inc & 0x7fffffff));
Uint8List rst(int stream, int code) =>
    frame(Ft.rstStream, 0, stream, u32(code));
Uint8List goaway(int last, int code, [String debug = '']) =>
    frame(Ft.goaway, 0, 0, [...u32(last), ...u32(code), ...utf8.encode(debug)]);
Uint8List ping(List<int> data, {bool ack = false}) =>
    frame(Ft.ping, ack ? Ff.ack : 0, 0, data);

/// HPACK integer with an N-bit prefix (RFC 7541 5.1).
List<int> hpackInt(int value, int prefixBits, int firstByteMask) {
  final max = (1 << prefixBits) - 1;
  if (value < max) return [firstByteMask | value];
  final out = <int>[firstByteMask | max];
  var v = value - max;
  while (v >= 128) {
    out.add((v & 0x7f) | 0x80);
    v >>= 7;
  }
  out.add(v);
  return out;
}

List<int> hpackString(List<int> bytes, {bool huffman = false}) => [
  ...hpackInt(bytes.length, 7, huffman ? 0x80 : 0),
  ...bytes,
];

/// Literal header field without indexing, new name (RFC 7541 6.2.2).
List<int> literal(String name, String value) => [
  0x00,
  ...hpackString(utf8.encode(name)),
  ...hpackString(utf8.encode(value)),
];

/// Header block from name/value pairs, literal-without-indexing only.
List<int> block(List<List<String>> headers) => [
  for (final h in headers) ...literal(h[0], h[1]),
];

List<int> okResponseHeaders({
  String contentType = 'application/grpc',
  String status = '200',
}) => block([
  [':status', status],
  ['content-type', contentType],
]);

List<int> trailers({String? grpcStatus = '0', String? message}) => block([
  if (grpcStatus != null) ['grpc-status', grpcStatus],
  if (message != null) ['grpc-message', message],
]);

/// A gRPC length-prefixed message.
List<int> grpcMessage(
  List<int> body, {
  bool compressed = false,
  int? lengthOverride,
}) => [compressed ? 1 : 0, ...u32(lengthOverride ?? body.length), ...body];

typedef Scenario = Future<void> Function(H2Peer peer);

/// The server side of one accepted connection.
class H2Peer {
  H2Peer(this.socket) {
    _sub = socket.listen(
      _onData,
      onError: (Object _) => _closed(),
      onDone: _closed,
      cancelOnError: true,
    );
    // Writes after the client reset the connection fail later, through
    // socket.done, not in send(): a hostile server expects that.
    socket.done.catchError((Object _) => _writeFailed = true);
  }

  final Socket socket;
  late final StreamSubscription<Uint8List> _sub;
  final _buf = BytesBuilder(copy: false);
  Uint8List _pending = Uint8List(0);
  bool _prefaceSeen = false;
  final _frames = StreamController<Frame>.broadcast();
  final List<Frame> received = [];
  final _done = Completer<void>();
  /// True once the connection ended or a write to it failed. A paused
  /// reader hears nothing about a reset, so a failed write counts too:
  /// adding to a socket after its write failed trips dart:io's own
  /// assertions (`_SocketStreamConsumer`, seen on Linux).
  bool get isClosed => _done.isCompleted || _writeFailed;
  bool _writeFailed = false;
  Future<void> get done => _done.future;
  int bytesReceived = 0;

  /// Frames from the client after the preface.
  Stream<Frame> get frames => _frames.stream;

  static const preface = 'PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n';

  void _closed() {
    if (!_done.isCompleted) _done.complete();
    if (!_frames.isClosed) _frames.close();
  }

  void _onData(Uint8List d) {
    bytesReceived += d.length;
    _buf.add(_pending);
    _buf.add(d);
    final b = _buf.takeBytes();
    var off = 0;
    if (!_prefaceSeen) {
      if (b.length < 24) {
        _pending = b;
        return;
      }
      _prefaceSeen = true;
      off = 24;
    }
    while (b.length - off >= 9) {
      final len = (b[off] << 16) | (b[off + 1] << 8) | b[off + 2];
      if (b.length - off < 9 + len) break;
      final f = Frame(
        b[off + 3],
        b[off + 4],
        ((b[off + 5] & 0x7f) << 24) |
            (b[off + 6] << 16) |
            (b[off + 7] << 8) |
            b[off + 8],
        Uint8List.fromList(b.sublist(off + 9, off + 9 + len)),
      );
      off += 9 + len;
      received.add(f);
      if (!_frames.isClosed) _frames.add(f);
    }
    _pending = Uint8List.fromList(b.sublist(off));
  }

  /// Sends raw bytes; errors from a closed socket are swallowed (the client
  /// is allowed to hang up on a hostile server).
  void send(List<int> bytes) {
    if (isClosed) return;
    try {
      socket.add(bytes);
    } catch (_) {}
  }

  Future<void> flush() async {
    if (isClosed) return;
    try {
      await socket.flush();
    } catch (_) {
      _writeFailed = true;
    }
  }

  /// Waits for the first frame matching [test].
  Future<Frame> waitFor(
    bool Function(Frame) test, {
    Duration timeout = const Duration(seconds: 5),
  }) {
    for (final f in received) {
      if (test(f)) return Future.value(f);
    }
    return frames.firstWhere(test).timeout(timeout);
  }

  /// Waits for the client's first HEADERS frame (a request).
  Future<Frame> waitRequest({int after = 0}) =>
      waitFor((f) => f.type == Ft.headers && f.stream > after);

  /// Standard opening: our SETTINGS plus an ACK of the client's.
  void handshake([Map<int, int> settings = const {}]) {
    send(settingsFrame(settings));
    send(settingsFrame(const {}, ack: true));
  }

  /// Did the client send GOAWAY (and with which error code)?
  int? get goawayCode {
    for (final f in received) {
      if (f.type == Ft.goaway && f.payload.length >= 8) {
        return (f.payload[4] << 24) |
            (f.payload[5] << 16) |
            (f.payload[6] << 8) |
            f.payload[7];
      }
    }
    return null;
  }

  /// RST_STREAM codes the client sent, by stream.
  Map<int, int> get rstCodes => {
    for (final f in received)
      if (f.type == Ft.rstStream && f.payload.length == 4)
        f.stream:
            (f.payload[0] << 24) |
            (f.payload[1] << 16) |
            (f.payload[2] << 8) |
            f.payload[3],
  };

  /// Stops reading from the socket (the client's writes back up).
  void pauseReading() => _sub.pause();

  /// Reads again.
  void resumeReading() => _sub.resume();

  /// Waits until the client ended its side of [stream] (END_STREAM).
  Future<Frame> requestEnd(
    int stream, {
    Duration timeout = const Duration(seconds: 5),
  }) => waitFor(
    (f) =>
        f.stream == stream &&
        (f.type == Ft.data || f.type == Ft.headers) &&
        f.flags & Ff.endStream != 0,
    timeout: timeout,
  );

  /// A complete, valid unary answer on [stream].
  void respondOk(
    int stream,
    List<List<int>> messages, {
    List<int>? headerBlock,
    List<int>? trailerBlock,
  }) {
    send(
      frame(
        Ft.headers,
        Ff.endHeaders,
        stream,
        headerBlock ?? okResponseHeaders(),
      ),
    );
    for (final m in messages) {
      send(frame(Ft.data, 0, stream, grpcMessage(m)));
    }
    send(
      frame(
        Ft.headers,
        Ff.endHeaders | Ff.endStream,
        stream,
        trailerBlock ?? trailers(),
      ),
    );
  }

  Future<void> close() async {
    try {
      await socket.close();
    } catch (_) {}
    socket.destroy();
    await _sub.cancel();
    _closed();
  }
}

/// A plain-TCP (h2c prior knowledge) hostile server.
class HostileServer {
  HostileServer._(ServerSocket this._server, this.scenario) : _tlsServer = null;
  final ServerSocket? _server;
  final Scenario scenario;
  final List<H2Peer> peers = [];
  final List<Object> scenarioErrors = [];
  int get port => _server?.port ?? _tlsServer!.port;

  /// Connections accepted so far.
  int get connections => peers.length;

  static Future<HostileServer> start(Scenario scenario) async {
    final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final hs = HostileServer._(s, scenario);
    s.listen(hs._accept);
    return hs;
  }

  /// A TLS server offering only [alpn] (for example `['http/1.1']`).
  static Future<HostileServer> startTls(
    Scenario scenario,
    SecurityContext context,
  ) async {
    final s = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    final hs = HostileServer._tls(s, scenario);
    s.listen(hs._accept, onError: (Object _) {});
    return hs;
  }

  HostileServer._tls(this._tlsServer, this.scenario) : _server = null;
  final SecureServerSocket? _tlsServer;

  void _accept(Socket sock) {
    sock.setOption(SocketOption.tcpNoDelay, true);
    final p = H2Peer(sock);
    peers.add(p);
    scenario(p).catchError(scenarioErrors.add);
  }

  Future<void> close() async {
    await _server?.close();
    await _tlsServer?.close();
    for (final p in peers) {
      await p.close();
    }
  }
}
