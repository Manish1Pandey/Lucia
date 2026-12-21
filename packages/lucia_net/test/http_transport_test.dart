// FR-52: HttpTransport against a real local server (real sockets).
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/io.dart';
import 'package:lucia_net/lucia_net.dart';

void main() {
  late HttpServer server;
  late Net net;
  final seen = <String>[];
  final rawBodies = <List<int>>[];
  final rawHeaders = <HttpHeaders>[];
  final acceptEncoding = <String?>[];

  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.autoCompress = false;
    server.listen((req) async {
      final raw = await req.fold<List<int>>([], (all, c) => all..addAll(c));
      final body = utf8.decode(raw, allowMalformed: true);
      seen.add(
        '${req.method} ${req.uri.path} ${req.headers.contentType?.mimeType} ${body.length}',
      );
      final res = req.response;
      switch (req.uri.path) {
        case '/echo':
          res.headers.contentType = ContentType.json;
          res.write(
            jsonEncode({
              'method': req.method,
              'query': req.uri.queryParameters,
              'auth': req.headers.value('authorization'),
              'body': body,
            }),
          );
        case '/slow':
          // 40 x 64 KB over 2 s, unless the client goes away.
          try {
            for (var i = 0; i < 40; i++) {
              res.add(List.filled(65536, 32));
              await res.flush();
              await Future<void>.delayed(const Duration(milliseconds: 50));
            }
          } on Object {
            // The client closed the connection.
          }
        case '/file':
          res.headers.contentLength = 300000;
          for (var i = 0; i < 300; i++) {
            res.add(List.filled(1000, i % 256));
            await res.flush();
          }
        case '/paced':
          res.headers.contentLength = 200000;
          for (var i = 0; i < 4; i++) {
            res.add(List.filled(50000, i));
            await res.flush();
            await Future<void>.delayed(const Duration(milliseconds: 30));
          }
        case '/status':
          res.statusCode = 418;
          res.write('teapot');
        case '/raw':
          rawBodies.add(raw);
          rawHeaders.add(req.headers);
          res.headers.contentType = ContentType.json;
          res.write(jsonEncode({'length': raw.length}));
        case '/see-other':
          res.statusCode = HttpStatus.seeOther;
          res.headers.set('location', '/echo');
        case '/loop':
          res.statusCode = HttpStatus.found;
          res.headers.set('location', '/loop');
        case final path when path.startsWith('/redirect/'):
          final left = int.parse(path.split('/').last);
          if (left > 0) {
            res.statusCode = left.isEven
                ? HttpStatus.movedPermanently
                : HttpStatus.found;
            res.headers.set('location', '/redirect/${left - 1}');
          } else {
            res.headers.contentType = ContentType.json;
            res.write(jsonEncode({'method': req.method, 'arrived': true}));
          }
        case '/gzip':
          acceptEncoding.add(req.headers.value('accept-encoding'));
          res.headers
            ..contentType = ContentType.json
            ..set('content-encoding', 'gzip');
          res.add(gzip.encode(utf8.encode(jsonEncode({'text': 'a' * 20000}))));
        case '/headers':
          res.headers
            ..set('X-Trace-Id', 'abc', preserveHeaderCase: true)
            ..set('Cache-Control', 'no-store', preserveHeaderCase: true)
            ..add('x-multi', 'one')
            ..add('x-multi', 'two')
            ..add('set-cookie', 'a=1')
            ..add('set-cookie', 'b=2');
          res.write(
            jsonEncode({
              'custom': req.headers.value('x-custom'),
              'agent': req.headers.value('user-agent'),
            }),
          );
      }
      try {
        await res.close();
      } on Object {
        // The client closed the connection.
      }
    });
    net = Net(
      baseUrl: 'http://127.0.0.1:${server.port}',
      retry: const RetryPolicy(times: 0),
    );
  });

  tearDownAll(() async {
    net.close();
    await server.close(force: true);
  });

  test('JSON round trip with query and headers', () async {
    final r = await net.post<Object?>(
      '/echo',
      json: {'a': 1},
      query: {'q': 'x y'},
      headers: {'Authorization': 'Bearer t'},
    );
    expect(r, {
      'method': 'POST',
      'query': {'q': 'x y'},
      'auth': 'Bearer t',
      'body': '{"a":1}',
    });
  });

  test('multipart upload of a file from disk with progress', () async {
    final dir = Directory.systemTemp.createTempSync('lucia_net');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/photo.bin')
      ..writeAsBytesSync(List.filled(50000, 1));
    var last = 0;
    await net.post<Object?>(
      '/echo',
      files: [fileFromPath('photo', file.path)],
      form: {'title': 'cat'},
      onSend: (sent, total) => last = sent,
    );
    expect(seen.last, startsWith('POST /echo multipart/form-data'));
    expect(last, greaterThan(50000));
  });

  test('cancel aborts the real connection', () async {
    // A raw socket server: it sees the TCP close itself. (HttpServer's
    // connectionsInfo can keep counting a connection whose peer has gone
    // while a flush is pending, which made this check flaky.)
    final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    var open = 0;
    raw.listen((socket) {
      open++;
      var gone = false;
      void left() {
        if (gone) return;
        gone = true;
        open--;
        socket.destroy();
      }

      socket.listen((_) {}, onDone: left, onError: (_) => left());
      () async {
        try {
          socket.write(
            'HTTP/1.1 200 OK\r\ncontent-length: ${40 * 65536}\r\n\r\n',
          );
          for (var i = 0; i < 40 && !gone; i++) {
            socket.add(List.filled(65536, 32));
            await Future<void>.delayed(const Duration(milliseconds: 50));
          }
        } on Object {
          left();
        }
      }();
    });
    final slowNet = Net(
      baseUrl: 'http://127.0.0.1:${raw.port}',
      retry: const RetryPolicy(times: 0),
    );
    addTearDown(() async {
      slowNet.close();
      await raw.close();
    });
    final cancel = CancelToken();
    final call = slowNet.get<Object?>('/slow', cancel: cancel);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(open, 1);
    cancel.cancel();
    await expectLater(call, throwsA(isA<NetCancelled>()));
    // The connection is really closed: the server sees it go.
    for (var i = 0; i < 40 && open > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(open, 0);
  });

  test('timeout on a real connection', () async {
    await expectLater(
      net.get<Object?>('/slow', timeout: const Duration(milliseconds: 100)),
      throwsA(isA<NetTimeout>()),
    );
  });

  test('HTTP status and an unreachable server', () async {
    await expectLater(
      net.get<Object?>('/status'),
      throwsA(isA<NetHttpError>().having((e) => e.body, 'body', 'teapot')),
    );
    final closed = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = closed.port;
    await closed.close();
    final offline = Net(
      baseUrl: 'http://127.0.0.1:$port',
      retry: const RetryPolicy(times: 0),
    );
    await expectLater(offline.get<Object?>('/'), throwsA(isA<NetOffline>()));
    offline.close();
  });

  test(
    'downloadTo streams to disk with progress; no partial file on failure',
    () async {
      final dir = Directory.systemTemp.createTempSync('lucia_dl');
      addTearDown(() => dir.deleteSync(recursive: true));
      var progress = (0, 0 as int?);
      final file = await downloadTo(
        net,
        '/file',
        File('${dir.path}/f.bin'),
        onReceive: (d, t) => progress = (d, t),
      );
      expect(file.lengthSync(), 300000);
      expect(progress, (300000, 300000));
      final cancel = CancelToken();
      final failing = downloadTo(
        net,
        '/slow',
        File('${dir.path}/g.bin'),
        cancel: cancel,
        timeout: const Duration(seconds: 5),
      );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      cancel.cancel();
      await expectLater(failing, throwsA(isA<NetCancelled>()));
      expect(dir.listSync().map((f) => f.uri.pathSegments.last), ['f.bin']);
    },
  );

  test('multipart reaches the server byte for byte', () async {
    final dir = Directory.systemTemp.createTempSync('lucia_mp');
    addTearDown(() => dir.deleteSync(recursive: true));
    final bytes = List<int>.generate(70000, (i) => (i * 7) % 256);
    final file = File('${dir.path}/scan.pdf')..writeAsBytesSync(bytes);
    await net.post<Object?>(
      '/raw',
      form: {'title': 'Ünïcode'},
      files: [
        fileFromPath('doc', file.path, contentType: 'application/pdf'),
        FormFile('small', const [0, 13, 10, 255], filename: 'x.bin'),
      ],
    );
    final headers = rawHeaders.last;
    final type = headers.value('content-type')!;
    final boundary = type.split('boundary=').last;
    expect(type, 'multipart/form-data; boundary=$boundary');
    final expected = [
      ...utf8.encode(
        '--$boundary\r\ncontent-disposition: form-data; name="title"\r\n'
        '\r\nÜnïcode\r\n'
        '--$boundary\r\ncontent-disposition: form-data; name="doc"; '
        'filename="scan.pdf"\r\ncontent-type: application/pdf\r\n\r\n',
      ),
      ...bytes,
      ...utf8.encode(
        '\r\n--$boundary\r\ncontent-disposition: form-data; name="small"; '
        'filename="x.bin"\r\ncontent-type: application/octet-stream'
        '\r\n\r\n',
      ),
      0,
      13,
      10,
      255,
      ...utf8.encode('\r\n--$boundary--\r\n'),
    ];
    expect(rawBodies.last, expected);
    // A known length: sent with content-length, not chunked.
    expect(headers.contentLength, expected.length);
    expect(headers.chunkedTransferEncoding, isFalse);
  });

  test('upload progress follows the socket and ends at the total', () async {
    final bytes = List<int>.filled(3 * 1024 * 1024, 7);
    final progress = <(int, int?)>[];
    final r = await net.send(
      NetRequest(
        'PUT',
        '/raw',
        bytes: bytes,
        onSend: (sent, total) => progress.add((sent, total)),
      ),
    );
    expect(r.json, {'length': bytes.length});
    expect(progress.last, (bytes.length, bytes.length));
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i].$1, greaterThanOrEqualTo(progress[i - 1].$1));
    }
  });

  test('download progress arrives in steps with the total', () async {
    final progress = <(int, int?)>[];
    final r = await net.send(
      NetRequest(
        'GET',
        '/paced',
        onReceive: (got, total) => progress.add((got, total)),
      ),
    );
    expect(r.bytes, hasLength(200000));
    expect(progress.length, greaterThanOrEqualTo(4));
    expect(progress.every((p) => p.$2 == 200000), isTrue);
    expect(progress.last, (200000, 200000));
    for (var i = 1; i < progress.length; i++) {
      expect(progress[i].$1, greaterThan(progress[i - 1].$1));
    }
  });

  test('a GET without a body sends neither a length nor chunks', () async {
    await net.get<Object?>('/raw');
    expect(rawBodies.last, isEmpty);
    expect(rawHeaders.last.value('transfer-encoding'), isNull);
  });

  test(
    'redirects: followed for GET, 303 turns POST into GET, loops stop',
    () async {
      expect(await net.get<Object?>('/redirect/4'), {
        'method': 'GET',
        'arrived': true,
      });
      final r = await net.send(
        NetRequest('POST', '/see-other', json: {'a': 1}),
      );
      expect(r.status, 200);
      expect((r.json! as Map)['method'], 'GET');
      // More than 5 redirects: the server cannot be reached properly.
      await expectLater(net.get<Object?>('/loop'), throwsA(isA<NetOffline>()));
    },
  );

  test('gzip: asked for, decoded, and no misleading length', () async {
    final progress = <(int, int?)>[];
    final r = await net.send(
      NetRequest(
        'GET',
        '/gzip',
        onReceive: (got, total) => progress.add((got, total)),
      ),
    );
    expect(acceptEncoding.last, contains('gzip'));
    expect(r.json, {'text': 'a' * 20000});
    expect(progress.last.$1, r.bytes.length);
    expect(progress.last.$2, isNull);
  });

  test('headers: names sent as given, received lower case, joined', () async {
    final r = await net.send(
      NetRequest('GET', '/headers', headers: {'X-Custom': 'yes'}),
    );
    expect((r.json! as Map)['custom'], 'yes');
    expect(r.headers['x-trace-id'], 'abc');
    expect(r.headers['cache-control'], 'no-store');
    // dart:io's server folds repeated values into one line.
    expect(r.headers['x-multi'], 'one, two');
    // Separate header lines are joined by the transport.
    expect(r.headers['set-cookie'], 'a=1,b=2');
    expect(r.headers.keys.every((k) => k == k.toLowerCase()), isTrue);
  });

  test('httpTransportWith runs on your own HttpClient', () async {
    final custom = Net(
      baseUrl: 'http://127.0.0.1:${server.port}',
      transport: httpTransportWith(HttpClient()..userAgent = 'shop/1.4'),
      retry: const RetryPolicy(times: 0),
    );
    final r = await custom.get<Map<String, dynamic>>('/headers');
    expect(r['agent'], 'shop/1.4');
    custom.close();
    // A closed transport cannot reach the server.
    await expectLater(
      custom.get<Object?>('/headers'),
      throwsA(isA<NetOffline>()),
    );
  });

  test(
    'cancel during an upload closes the socket and stops the body',
    () async {
      final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      var open = 0;
      var received = 0;
      raw.listen((socket) {
        open++;
        var gone = false;
        void left() {
          if (gone) return;
          gone = true;
          open--;
          socket.destroy();
        }

        socket.listen(
          (chunk) => received += chunk.length,
          onDone: left,
          onError: (_) => left(),
        );
      });
      final upNet = Net(
        baseUrl: 'http://127.0.0.1:${raw.port}',
        retry: const RetryPolicy(times: 0),
      );
      addTearDown(() async {
        upNet.close();
        await raw.close();
      });
      var bodyCancelled = false;
      late final StreamController<List<int>> source;
      Timer? pump;
      source = StreamController<List<int>>(
        onListen: () => pump = Timer.periodic(
          const Duration(milliseconds: 10),
          (_) => source.add(List.filled(65536, 1)),
        ),
        onCancel: () {
          bodyCancelled = true;
          pump?.cancel();
        },
      );
      addTearDown(() => pump?.cancel());
      final cancel = CancelToken();
      var sent = 0;
      final call = upNet.post<Object?>(
        '/upload',
        files: [
          FormFile.stream(
            'big',
            source.stream,
            100 * 1024 * 1024,
            filename: 'b',
          ),
        ],
        cancel: cancel,
        onSend: (s, _) => sent = s,
      );
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(open, 1);
      expect(sent, greaterThan(0));
      cancel.cancel();
      await expectLater(call, throwsA(isA<NetCancelled>()));
      for (var i = 0; i < 40 && (open > 0 || !bodyCancelled); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 25));
      }
      expect(open, 0);
      expect(bodyCancelled, isTrue);
      expect(received, greaterThan(0));
    },
  );

  test('cancelling a streamed download closes the connection', () async {
    final raw = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    var open = 0;
    raw.listen((socket) {
      open++;
      var gone = false;
      void left() {
        if (gone) return;
        gone = true;
        open--;
        socket.destroy();
      }

      socket.listen((_) {}, onDone: left, onError: (_) => left());
      () async {
        try {
          socket.write('HTTP/1.1 200 OK\r\ncontent-length: 10000000\r\n\r\n');
          for (var i = 0; i < 100 && !gone; i++) {
            socket.add(List.filled(65536, 32));
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } on Object {
          left();
        }
      }();
    });
    final dlNet = Net(
      baseUrl: 'http://127.0.0.1:${raw.port}',
      retry: const RetryPolicy(times: 0),
    );
    addTearDown(() async {
      dlNet.close();
      await raw.close();
    });
    final cancel = CancelToken();
    final response = await dlNet.stream(
      NetRequest('GET', '/big', cancel: cancel),
    );
    var got = 0;
    final done = response.body.forEach((c) => got += c.length);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(got, greaterThan(0));
    cancel.cancel();
    await expectLater(done, throwsA(isA<NetCancelled>()));
    for (var i = 0; i < 40 && open > 0; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    expect(open, 0);
  });
}
