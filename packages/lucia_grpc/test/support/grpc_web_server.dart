// A small gRPC-Web server on dart:io (HTTP/1.1), for the gRPC-Web tests.
// Browser tests run it through spawnHybridUri (hybridMain); it sends its
// port, then answers 'stats' requests on the channel.
//
// Messages are raw bytes. Methods (all under /test.Echo/):
//   Unary      echoes the request; header x-echo = request x-meta; trailer x-trail
//   Stream     request "count,size,delayMs": count messages of size bytes
//   Fail       Trailers-Only: grpc-status 5, grpc-message "not here"
//   FailAfter  one message, then grpc-status 13 in the trailer frame
//   Collect    client-streaming: answers with the number of request messages
//   Hold       headers, then nothing until the client goes; counts the closes
//   Http500    plain HTTP 500, no gRPC
// Text mode (application/grpc-web-text) answers in base64, each frame
// padded on its own, so the client must decode padding mid-body.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

final class WebServerStats {
  int holdsClosed = 0;
  String? lastTimeout;
  String? lastUserAgent;
  final List<int> closeMicros = [];
}

final stats = WebServerStats();

Future<HttpServer> startGrpcWebServer() async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.autoCompress = false;
  server.listen((req) {
    // A client that leaves early makes writes fail: not a server error.
    _handle(req).catchError((Object _) {});
  });
  return server;
}

void _cors(HttpRequest req, HttpHeaders h) {
  h
    ..set('access-control-allow-origin', '*')
    ..set('access-control-allow-methods', 'POST, OPTIONS')
    ..set(
      'access-control-expose-headers',
      'grpc-status, grpc-message, x-echo, content-type',
    )
    ..set('access-control-max-age', '600');
  final asked = req.headers.value('access-control-request-headers');
  if (asked != null) h.set('access-control-allow-headers', asked);
}

Uint8List _frame(int flags, List<int> data) {
  final out = Uint8List(5 + data.length);
  out[0] = flags;
  ByteData.sublistView(out).setUint32(1, data.length);
  out.setRange(5, out.length, data);
  return out;
}

Uint8List _trailer(Map<String, String> t) => _frame(
  0x80,
  latin1.encode(t.entries.map((e) => '${e.key}: ${e.value}\r\n').join()),
);

List<Uint8List> _messages(List<int> body) {
  final out = <Uint8List>[];
  var at = 0;
  while (at + 5 <= body.length) {
    final n = ByteData.sublistView(Uint8List.fromList(body), at).getUint32(1);
    out.add(Uint8List.fromList(body.sublist(at + 5, at + 5 + n)));
    at += 5 + n;
  }
  return out;
}

Future<void> _handle(HttpRequest req) async {
  final res = req.response;
  _cors(req, res.headers);
  if (req.method == 'OPTIONS') {
    res.statusCode = 204;
    await res.close();
    return;
  }
  final type = req.headers.value('content-type') ?? '';
  final text = type.startsWith('application/grpc-web-text');
  stats.lastTimeout = req.headers.value('grpc-timeout');
  stats.lastUserAgent = req.headers.value('x-user-agent');
  var raw = await req.fold<List<int>>([], (all, c) => all..addAll(c));
  if (text) raw = base64.decode(ascii.decode(raw));
  final requests = _messages(raw);
  final path = req.uri.path;

  List<int> out(List<int> frame) =>
      text ? ascii.encode(base64.encode(frame)) : frame;

  if (path == '/test.Echo/Http500') {
    res.statusCode = 500;
    res.write('boom');
    await res.close();
    return;
  }
  if (path == '/test.Echo/Hold') {
    final socket = await res.detachSocket(writeHeaders: false);
    socket.write(
      'HTTP/1.1 200 OK\r\n'
      'content-type: application/grpc-web+proto\r\n'
      'access-control-allow-origin: *\r\n'
      'access-control-expose-headers: grpc-status, grpc-message\r\n'
      'transfer-encoding: chunked\r\n\r\n',
    );
    await socket.flush();
    socket.listen(
      (_) {},
      onDone: () {
        stats.holdsClosed++;
        stats.closeMicros.add(DateTime.now().microsecondsSinceEpoch);
        socket.destroy();
      },
      onError: (Object _) {
        stats.holdsClosed++;
        stats.closeMicros.add(DateTime.now().microsecondsSinceEpoch);
        socket.destroy();
      },
    );
    return;
  }
  // dart:io's HttpResponse holds small chunked writes until close, so the
  // answer is written on the raw socket: each flush reaches the client.
  final socket = await res.detachSocket(writeHeaders: false);
  final head = <String, String>{
    'content-type': text
        ? 'application/grpc-web-text'
        : 'application/grpc-web+proto',
    'access-control-allow-origin': '*',
    'access-control-expose-headers':
        'grpc-status, grpc-message, x-echo, content-type',
  };
  final chunks = <List<int>>[];
  Future<void> send({bool last = false}) async {
    if (!_headSent.contains(socket)) {
      _headSent.add(socket);
      socket.write(
        'HTTP/1.1 200 OK\r\n'
        '${head.entries.map((e) => '${e.key}: ${e.value}\r\n').join()}'
        'transfer-encoding: chunked\r\nconnection: close\r\n\r\n',
      );
    }
    for (final c in chunks) {
      socket
        ..write('${c.length.toRadixString(16)}\r\n')
        ..add(c)
        ..write('\r\n');
    }
    chunks.clear();
    if (last) socket.write('0\r\n\r\n');
    await socket.flush();
  }

  switch (path) {
    case '/test.Echo/Unary':
      final meta = req.headers.value('x-meta');
      if (meta != null) head['x-echo'] = meta;
      chunks
        ..add(out(_frame(0, requests.single)))
        ..add(out(_trailer({'grpc-status': '0', 'x-trail': 'done'})));
    case '/test.Echo/Stream':
      final parts = utf8.decode(requests.single).split(',');
      final count = int.parse(parts[0]);
      final size = int.parse(parts[1]);
      final delay = int.parse(parts[2]);
      for (var i = 0; i < count; i++) {
        chunks.add(out(_frame(0, List.filled(size, i & 0xff))));
        await send();
        if (delay > 0) {
          await Future<void>.delayed(Duration(milliseconds: delay));
        }
      }
      chunks.add(out(_trailer({'grpc-status': '0'})));
    case '/test.Echo/Fail':
      head['grpc-status'] = '5';
      head['grpc-message'] = 'not%20here';
    case '/test.Echo/FailAfter':
      chunks
        ..add(out(_frame(0, [1, 2, 3])))
        ..add(
          out(_trailer({'grpc-status': '13', 'grpc-message': 'broke%20mid'})),
        );
    case '/test.Echo/Collect':
      chunks
        ..add(out(_frame(0, utf8.encode('${requests.length}'))))
        ..add(out(_trailer({'grpc-status': '0'})));
    default:
      head['grpc-status'] = '12';
  }
  try {
    await send(last: true);
  } on Object {
    // The client left early.
  }
  _headSent.remove(socket);
  await socket.close().catchError((Object _) => socket);
  socket.destroy();
}

final _headSent = <Object>{};

/// Entry point for spawnHybridUri.
Future<void> hybridMain(dynamic channel) async {
  final server = await startGrpcWebServer();
  // ignore: avoid_dynamic_calls
  final sink = channel.sink as StreamSink<Object?>;
  // ignore: avoid_dynamic_calls
  final stream = channel.stream as Stream<Object?>;
  sink.add(server.port);
  await for (final message in stream) {
    if (message == 'stats') {
      sink.add({
        'holdsClosed': stats.holdsClosed,
        'lastTimeout': stats.lastTimeout,
        'lastUserAgent': stats.lastUserAgent,
      });
    }
  }
}
