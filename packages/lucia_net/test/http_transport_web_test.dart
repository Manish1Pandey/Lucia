// FR-52: HttpTransport in the browser (fetch and XMLHttpRequest through
// dart:js_interop) against real local servers. The servers run on the VM
// through spawnHybridCode; the calls go through the browser's network stack.
@TestOn('browser')
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

/// The VM side: an HttpServer with CORS, and a raw socket server that
/// counts open connections (it sees a TCP close itself).
const _servers = r'''
import 'dart:async';
import 'dart:convert';
import 'dart:io';

void cors(HttpRequest req, HttpResponse res) {
  res.headers
    ..set('access-control-allow-origin', '*')
    ..set('access-control-allow-methods', 'GET, POST, PUT, PATCH, DELETE')
    ..set('access-control-expose-headers', '*')
    ..set('access-control-max-age', '600');
  final asked = req.headers.value('access-control-request-headers');
  if (asked != null) res.headers.set('access-control-allow-headers', asked);
}

Future<void> hybridMain(dynamic channel) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.autoCompress = false;
  server.listen((req) async {
    final raw = await req.fold<List<int>>([], (all, c) => all..addAll(c));
    final res = req.response;
    cors(req, res);
    if (req.method == 'OPTIONS') {
      res.statusCode = 204;
      await res.close();
      return;
    }
    final path = req.uri.path;
    switch (path) {
      case '/echo':
        res.headers.contentType = ContentType.json;
        res.headers.set('X-Trace-Id', 'abc', preserveHeaderCase: true);
        res.write(jsonEncode({
          'method': req.method,
          'query': req.uri.queryParameters,
          'auth': req.headers.value('authorization'),
          'type': req.headers.contentType?.mimeType,
          'body': utf8.decode(raw, allowMalformed: true),
        }));
      case '/raw':
        res.headers.contentType = ContentType.json;
        res.write(jsonEncode({
          'type': req.headers.value('content-type'),
          'length': raw.length,
          'base64': base64.encode(raw),
        }));
      case '/paced':
        res.headers.contentLength = 200000;
        for (var i = 0; i < 4; i++) {
          res.add(List.filled(50000, i));
          await res.flush();
          await Future<void>.delayed(const Duration(milliseconds: 60));
        }
      case '/gzip':
        res.headers
          ..contentType = ContentType.json
          ..set('content-encoding', 'gzip');
        res.add(gzip.encode(utf8.encode(jsonEncode({'text': 'a' * 20000}))));
      case '/status':
        res.statusCode = 418;
        res.write('teapot');
      case '/slow':
        try {
          for (var i = 0; i < 40; i++) {
            res.add(List.filled(65536, 32));
            await res.flush();
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        } on Object {
          // The client went away.
        }
      default:
        if (path.startsWith('/redirect/')) {
          final left = int.parse(path.split('/').last);
          if (left > 0) {
            res.statusCode = HttpStatus.found;
            res.headers.set('location', '/redirect/${left - 1}');
          } else {
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode({'arrived': true}));
          }
        } else {
          res.statusCode = 404;
        }
    }
    try {
      await res.close();
    } on Object {
      // The client went away.
    }
  });

  final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  var open = 0;
  var received = 0;
  raw.listen((socket) {
    var counted = false;
    var gone = false;
    var started = false;
    void left() {
      if (gone) return;
      gone = true;
      if (counted) open--;
      socket.destroy();
    }
    socket.listen((chunk) {
      received += chunk.length;
      if (started) return;
      started = true;
      final head = latin1.decode(chunk.take(16).toList());
      if (head.startsWith('OPTIONS')) {
        socket.write('HTTP/1.1 204 No Content\r\n'
            'access-control-allow-origin: *\r\n'
            'access-control-allow-methods: GET, POST, PUT\r\n'
            'access-control-allow-headers: accept, content-type\r\n'
            'content-length: 0\r\nconnection: close\r\n\r\n');
        socket.flush().then((_) => left(), onError: (_) => left());
        return;
      }
      counted = true;
      open++;
      if (head.startsWith('GET')) {
        () async {
          try {
            socket.write('HTTP/1.1 200 OK\r\n'
                'access-control-allow-origin: *\r\n'
                'content-length: ${100 * 65536}\r\n\r\n');
            for (var i = 0; i < 100 && !gone; i++) {
              socket.add(List.filled(65536, 32));
              await Future<void>.delayed(const Duration(milliseconds: 30));
            }
          } on Object {
            left();
          }
        }();
      }
      // Other methods: read the upload, never answer.
    }, onDone: left, onError: (_) => left());
  });

  final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final closedPort = closed.port;
  await closed.close();

  channel.stream.listen((message) {
    channel.sink.add({'open': open, 'received': received});
  });
  channel.sink.add({
    'http': server.port,
    'raw': raw.port,
    'closed': closedPort,
  });
}
''';

void main() {
  late Stream<Object?> replies;
  late StreamSink<Object?> requests;
  late Net net;
  late int rawPort;
  late int closedPort;

  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    final channel = spawnHybridCode(_servers, stayAlive: true);
    replies = channel.stream.asBroadcastStream();
    requests = channel.sink;
    final ports = (await replies.first)! as Map;
    // Numbers cross the channel as JS numbers (doubles under dart2wasm).
    rawPort = (ports['raw']! as num).toInt();
    closedPort = (ports['closed']! as num).toInt();
    net = Net(
      baseUrl: 'http://127.0.0.1:${(ports['http']! as num).toInt()}',
      retry: const RetryPolicy(times: 0),
    );
  });

  tearDownAll(() => net.close());

  Future<Map<Object?, Object?>> stats() async {
    final reply = replies.first;
    requests.add('stats');
    return (await reply)! as Map;
  }

  Future<void> until(Future<bool> Function() done) async {
    for (var i = 0; i < 80; i++) {
      if (await done()) return;
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  test('JSON round trip with query and headers (fetch)', () async {
    final r = await net.send(
      NetRequest(
        'POST',
        '/echo',
        json: {'a': 1},
        query: {'q': 'x y'},
        headers: {'Authorization': 'Bearer t'},
      ),
    );
    expect(r.json, {
      'method': 'POST',
      'query': {'q': 'x y'},
      'auth': 'Bearer t',
      'type': 'application/json',
      'body': '{"a":1}',
    });
    expect(r.headers['x-trace-id'], 'abc');
    expect(r.headers.keys.every((k) => k == k.toLowerCase()), isTrue);
  });

  test('download progress streams from fetch in steps', () async {
    final progress = <(int, int?)>[];
    final r = await net.send(
      NetRequest(
        'GET',
        '/paced',
        onReceive: (got, total) => progress.add((got, total)),
      ),
    );
    expect(r.bytes, hasLength(200000));
    expect(progress.length, greaterThan(1));
    expect(progress.every((p) => p.$2 == 200000), isTrue);
    expect(progress.last, (200000, 200000));
  });

  test('upload progress from XMLHttpRequest ends at the total', () async {
    final bytes = List<int>.filled(2 * 1024 * 1024, 7);
    final progress = <(int, int?)>[];
    final r = await net.send(
      NetRequest(
        'PUT',
        '/raw',
        bytes: bytes,
        onSend: (sent, total) => progress.add((sent, total)),
      ),
    );
    expect((r.json! as Map)['length'], bytes.length);
    expect(progress, isNotEmpty);
    expect(progress.last, (bytes.length, bytes.length));
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i].$1, greaterThan(progress[i - 1].$1));
    }
  });

  test('multipart reaches the server byte for byte', () async {
    final file = List<int>.generate(5000, (i) => i % 256);
    for (final onSend in [null, (int s, int? t) {}]) {
      final r = await net.send(
        NetRequest(
          'POST',
          '/raw',
          form: {'title': 'Ünïcode'},
          files: [FormFile('doc', file, filename: 'a.bin')],
          onSend: onSend,
        ),
      );
      final json = r.json! as Map;
      final type = json['type'] as String;
      final boundary = type.split('boundary=').last;
      expect(type, 'multipart/form-data; boundary=$boundary');
      expect(base64.decode(json['base64'] as String), [
        ...utf8.encode(
          '--$boundary\r\ncontent-disposition: form-data; name="title"\r\n'
          '\r\nÜnïcode\r\n'
          '--$boundary\r\ncontent-disposition: form-data; name="doc"; '
          'filename="a.bin"\r\ncontent-type: application/octet-stream'
          '\r\n\r\n',
        ),
        ...file,
        ...utf8.encode('\r\n--$boundary--\r\n'),
      ]);
    }
  });

  test('gzip is decoded by the browser; no misleading length', () async {
    final progress = <(int, int?)>[];
    final r = await net.send(
      NetRequest(
        'GET',
        '/gzip',
        onReceive: (got, total) => progress.add((got, total)),
      ),
    );
    expect(r.json, {'text': 'a' * 20000});
    expect(progress.last, (r.bytes.length, null));
  });

  test('redirects are followed', () async {
    expect(await net.get<Object?>('/redirect/3'), {'arrived': true});
  });

  test('HTTP status, timeout and an unreachable server', () async {
    await expectLater(
      net.get<Object?>('/status'),
      throwsA(isA<NetHttpError>().having((e) => e.body, 'body', 'teapot')),
    );
    await expectLater(
      net.get<Object?>('/slow', timeout: const Duration(milliseconds: 100)),
      throwsA(isA<NetTimeout>()),
    );
    final offline = Net(
      baseUrl: 'http://127.0.0.1:$closedPort',
      retry: const RetryPolicy(times: 0),
    );
    await expectLater(offline.get<Object?>('/'), throwsA(isA<NetOffline>()));
    offline.close();
  });

  test('cancel aborts the fetch connection', () async {
    final slow = Net(
      baseUrl: 'http://127.0.0.1:$rawPort',
      retry: const RetryPolicy(times: 0),
    );
    addTearDown(slow.close);
    final cancel = CancelToken();
    final call = slow.get<Object?>('/slow', cancel: cancel);
    await until(() async => (await stats())['open'] == 1);
    expect((await stats())['open'], 1);
    cancel.cancel();
    await expectLater(call, throwsA(isA<NetCancelled>()));
    await until(() async => (await stats())['open'] == 0);
    expect((await stats())['open'], 0);
  });

  test('cancel aborts an XMLHttpRequest upload', () async {
    final slow = Net(
      baseUrl: 'http://127.0.0.1:$rawPort',
      retry: const RetryPolicy(times: 0),
    );
    addTearDown(slow.close);
    final cancel = CancelToken();
    final call = slow.send(
      NetRequest(
        'POST',
        '/upload',
        bytes: List<int>.filled(256 * 1024, 1),
        cancel: cancel,
        timeout: const Duration(seconds: 20),
        onSend: (_, _) {},
      ),
    );
    await until(() async => (await stats())['open'] == 1);
    expect((await stats())['open'], 1);
    cancel.cancel();
    await expectLater(call, throwsA(isA<NetCancelled>()));
    await until(() async => (await stats())['open'] == 0);
    expect((await stats())['open'], 0);
  });
}
