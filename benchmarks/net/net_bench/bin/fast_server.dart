// A fast canned-response HTTP/1.1 server for the client benchmarks, so the
// server is not the bottleneck. Run it in its own process:
//
//   dart compile exe bin/fast_server.dart -o /tmp/fast_server
//   /tmp/fast_server [isolates]     -> prints "PORTS <fast> <state>"
//
// The "fast" port is served by [isolates] isolates sharing one listening
// socket (shared: true), each answering with precomputed bytes. Keep-alive
// and pipelined requests are supported (requests on one connection are
// answered in order). The "state" port is one isolate with the endpoints
// that need shared state or timers.
//
// Fast port:
//   GET  /item         small JSON object (~90 bytes)
//   GET  /large        5 MiB application/octet-stream
//   GET  /big.json     large JSON array of user objects (~4.6 MB)
//   GET  /slow.json    the same body at ~32 MB/s (64 KiB every 2 ms), like a
//                      fast Wi-Fi link: decoding can overlap the download
//   POST /upload       reads the body (content-length), answers {"received":n}
// State port:
//   GET  /flaky?key=k&fail=n   503 for the first n hits of key k, then /item
//   GET  /delay?ms=n           answers /item after n ms
//   GET  /hang?id=k            never answers; records when the client closes
//   GET  /closed?id=k          {"closedAt":<µs since epoch or -1>} for /hang k
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

const largeSize = 5 * 1024 * 1024;
const bigJsonCount = 20000;

final Uint8List itemJson = utf8.encode(
  '{"id":1,"name":"item 1","price":9.5,"tags":["a","b"],"inStock":true}',
);

/// The /big.json body: [bigJsonCount] user objects.
Uint8List bigJsonBody() {
  final users = [
    for (var i = 0; i < bigJsonCount; i++)
      {
        'id': i,
        'name': 'User Number $i',
        'email': 'user$i@example.com',
        'active': i.isEven,
        'score': i * 1.25,
        'tags': ['t${i % 7}', 't${i % 11}', 'member'],
        'address': {'city': 'City ${i % 100}', 'zip': '${10000 + i}'},
      },
  ];
  return utf8.encode(jsonEncode(users));
}

Uint8List response(
  int status,
  String reason,
  String type,
  List<int> body, {
  bool close = false,
}) {
  final head = ascii.encode(
    'HTTP/1.1 $status $reason\r\n'
    'content-type: $type\r\n'
    'content-length: ${body.length}\r\n'
    '${close ? 'connection: close\r\n' : ''}'
    '\r\n',
  );
  return Uint8List(head.length + body.length)
    ..setAll(0, head)
    ..setAll(head.length, body);
}

final Uint8List notFound = response(404, 'Not Found', 'text/plain', [110, 111]);

Future<void> main(List<String> args) async {
  final isolates = args.isEmpty ? 4 : int.parse(args[0]);
  final first = await ServerSocket.bind(
    InternetAddress.loopbackIPv4,
    0,
    shared: true,
  );
  final port = first.port;
  _serveFast(first);
  for (var i = 1; i < isolates; i++) {
    final ready = ReceivePort();
    await Isolate.spawn(_fastIsolate, (port, ready.sendPort));
    await ready.first;
  }
  final state = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  _serveState(state);
  stdout.writeln('PORTS $port ${state.port}');
  await stdout.flush();
  // Ends when the parent closes stdin.
  await stdin.drain<void>();
  exit(0);
}

Future<void> _fastIsolate((int, SendPort) args) async {
  final (port, ready) = args;
  final socket = await ServerSocket.bind(
    InternetAddress.loopbackIPv4,
    port,
    shared: true,
  );
  _serveFast(socket);
  ready.send(true);
}

/// One parsed request head.
final class Head {
  Head(this.method, this.target, this.contentLength, this.chunked);
  final String method;
  final String target;
  final int contentLength;
  final bool chunked;
}

/// Incremental HTTP/1.1 request reader: feed bytes, get heads; bodies are
/// counted and dropped.
final class RequestReader {
  RequestReader(this.onRequest);

  final void Function(Head head, int bodyBytes) onRequest;
  Uint8List _buf = Uint8List(0);
  int _len = 0;
  Head? _pending;
  int _bodyLeft = 0;
  int _bodyTotal = 0;

  void add(Uint8List data) {
    var offset = 0;
    while (offset < data.length) {
      if (_pending != null) {
        final take = (data.length - offset) < _bodyLeft
            ? data.length - offset
            : _bodyLeft;
        _bodyLeft -= take;
        offset += take;
        if (_bodyLeft == 0) {
          final h = _pending!;
          _pending = null;
          onRequest(h, _bodyTotal);
        }
        continue;
      }
      // Append to the head buffer and look for the blank line.
      final n = data.length - offset;
      if (_len + n > _buf.length) {
        final grown = Uint8List((_len + n) * 2);
        grown.setRange(0, _len, _buf);
        _buf = grown;
      }
      _buf.setRange(_len, _len + n, data, offset);
      final searchFrom = _len < 3 ? 0 : _len - 3;
      _len += n;
      offset = data.length;
      var end = -1;
      for (var i = searchFrom; i + 3 < _len; i++) {
        if (_buf[i] == 13 &&
            _buf[i + 1] == 10 &&
            _buf[i + 2] == 13 &&
            _buf[i + 3] == 10) {
          end = i;
          break;
        }
      }
      if (end < 0) return;
      final head = _parse(latin1.decode(Uint8List.sublistView(_buf, 0, end)));
      final rest = Uint8List.fromList(
        Uint8List.sublistView(_buf, end + 4, _len),
      );
      _len = 0;
      if (head.contentLength > 0) {
        _pending = head;
        _bodyLeft = head.contentLength;
        _bodyTotal = head.contentLength;
      } else {
        onRequest(head, 0);
      }
      if (rest.isNotEmpty) add(rest);
      return;
    }
  }

  static Head _parse(String text) {
    final lines = text.split('\r\n');
    final parts = lines.first.split(' ');
    var length = 0;
    var chunked = false;
    for (var i = 1; i < lines.length; i++) {
      final line = lines[i];
      final colon = line.indexOf(':');
      if (colon < 0) continue;
      final name = line.substring(0, colon).trim().toLowerCase();
      final value = line.substring(colon + 1).trim();
      if (name == 'content-length') length = int.parse(value);
      if (name == 'transfer-encoding' && value.contains('chunked')) {
        chunked = true;
      }
    }
    if (chunked) {
      throw const FormatException('chunked request bodies are not used');
    }
    return Head(parts[0], parts[1], length, chunked);
  }
}

void _serveFast(ServerSocket server) {
  final item = response(200, 'OK', 'application/json', itemJson);
  final large = response(
    200,
    'OK',
    'application/octet-stream',
    Uint8List(largeSize)..setAll(0, List.generate(256, (i) => i)),
  );
  final big = response(200, 'OK', 'application/json', bigJsonBody());
  server.listen((socket) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    // Answers stay in request order when /slow.json takes its time.
    var queue = Future<void>.value();
    var slow = false;
    final reader = RequestReader((head, bodyBytes) {
      final path = head.target.split('?').first;
      if (path == '/slow.json' || slow) {
        slow = true;
        queue = queue.then((_) async {
          if (path != '/slow.json') return socket.add(item);
          const step = 64 * 1024;
          for (var i = 0; i < big.length; i += step) {
            socket.add(
              Uint8List.sublistView(
                big,
                i,
                i + step < big.length ? i + step : big.length,
              ),
            );
            await Future<void>.delayed(const Duration(milliseconds: 2));
          }
        });
        return;
      }
      switch (path) {
        case '/item':
          socket.add(item);
        case '/large':
          socket.add(large);
        case '/big.json':
          socket.add(big);
        case '/upload':
          socket.add(
            response(
              200,
              'OK',
              'application/json',
              utf8.encode('{"received":$bodyBytes}'),
            ),
          );
        default:
          socket.add(notFound);
      }
    });
    socket.listen(
      reader.add,
      onError: (Object _) => socket.destroy(),
      onDone: socket.destroy,
      cancelOnError: true,
    );
  });
}

void _serveState(ServerSocket server) {
  final flaky = <String, int>{};
  final closedAt = <String, int>{};
  final item = response(200, 'OK', 'application/json', itemJson);
  final busy = response(
    503,
    'Service Unavailable',
    'application/json',
    utf8.encode('{"error":"busy"}'),
  );
  server.listen((socket) {
    socket.setOption(SocketOption.tcpNoDelay, true);
    String? hangId;
    // Answers in request order even when one of them waits.
    var queue = Future<void>.value();
    final reader = RequestReader((head, _) {
      final uri = Uri.parse(head.target);
      final q = uri.queryParameters;
      Future<Uint8List?> answer() async {
        switch (uri.path) {
          case '/flaky':
            final key = q['key']!;
            final hits = flaky[key] = (flaky[key] ?? 0) + 1;
            return hits <= int.parse(q['fail'] ?? '2') ? busy : item;
          case '/delay':
            await Future<void>.delayed(
              Duration(milliseconds: int.parse(q['ms']!)),
            );
            return item;
          case '/hang':
            hangId = q['id'];
            return null;
          case '/closed':
            return response(
              200,
              'OK',
              'application/json',
              utf8.encode('{"closedAt":${closedAt[q['id']] ?? -1}}'),
            );
          default:
            return notFound;
        }
      }

      queue = queue.then((_) async {
        final bytes = await answer();
        if (bytes != null) socket.add(bytes);
      });
    });
    void closed() {
      final id = hangId;
      if (id != null) {
        closedAt[id] = DateTime.now().microsecondsSinceEpoch;
      }
      socket.destroy();
    }

    socket.listen(
      reader.add,
      onError: (Object _) => closed(),
      onDone: closed,
      cancelOnError: true,
    );
  });
}
