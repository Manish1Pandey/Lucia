// Security fixes on dart:io: gzip bodies against the size limit, stalled
// stream bodies, HttpOverrides per request, and NetSocket (late connect,
// reconnect jitter and attempt count, clear-text warning).
@TestOn('vm')
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/src/socket_io.dart' show connectSocket;

Future<void> until(bool Function() ok, [String what = 'condition']) async {
  for (var i = 0; i < 400; i++) {
    if (ok()) return;
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  fail('timed out waiting for $what');
}

class _CountingOverrides extends HttpOverrides {
  int clients = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    clients++;
    return super.createHttpClient(context);
  }
}

void main() {
  late HttpServer server;
  late MemorySink log;
  late Future<void> Function(HttpRequest request) handle;
  String base() => 'http://127.0.0.1:${server.port}';

  setUp(() async {
    log = MemorySink();
    Lucia.logger = Logger(level: LogLevel.debug, sinks: [log]);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) => handle(request));
  });

  tearDown(() => server.close(force: true));

  group('maxResponseBytes on decoded gzip', () {
    // 1 MiB of zeros gzips to about 1 KiB: the limit counts what comes out.
    final inflated = List<int>.filled(1 << 20, 0x20);
    final zipped = gzip.encode(inflated);

    setUp(() {
      handle = (request) async {
        request.response
          ..headers.set('content-encoding', 'gzip')
          ..headers.contentType = ContentType.binary
          ..contentLength = zipped.length
          ..add(zipped);
        await request.response.close();
      };
    });

    test('a small gzip body that inflates past the limit fails', () async {
      expect(zipped.length, lessThan(64 * 1024));
      final net = Net(baseUrl: base(), maxResponseBytes: 64 * 1024);
      await expectLater(
        net.send(NetRequest('GET', '/bomb')),
        throwsA(isA<NetTooLarge>()),
      );
      await expectLater(net.get<Object?>('/bomb'), throwsA(isA<NetTooLarge>()));
      net.close();
    });

    test('within the limit it is decoded whole', () async {
      final net = Net(baseUrl: base(), maxResponseBytes: 2 << 20);
      final response = await net.send(NetRequest('GET', '/bomb'));
      expect(response.bytes.length, inflated.length);
      net.close();
    });
  });

  test('a stalled stream body fails with NetTimeout', () async {
    final release = Completer<void>();
    handle = (request) async {
      request.response
        ..contentLength = 1 << 20
        ..add(List<int>.filled(1024, 1));
      await request.response.flush();
      await release.future; // never sends the rest
    };
    final net = Net(
      baseUrl: base(),
      timeout: const Duration(milliseconds: 300),
      retry: const RetryPolicy(times: 0),
    );
    final clock = Stopwatch()..start();
    final stream = await net.stream(NetRequest('GET', '/slow'));
    await expectLater(stream.body.drain<void>(), throwsA(isA<NetTimeout>()));
    expect(clock.elapsedMilliseconds, lessThan(3000));
    release.complete();
    net.close();
  });

  test('HttpOverrides set after the client was made are honoured', () async {
    handle = (request) async {
      request.response.headers.contentType = ContentType.json;
      request.response.write('{"a":1}');
      await request.response.close();
    };
    final net = Net(baseUrl: base(), retry: const RetryPolicy(times: 0));
    expect(await net.get<Object?>('/'), {'a': 1}); // own engine
    final overrides = _CountingOverrides();
    await HttpOverrides.runWithHttpOverrides(() async {
      expect(await net.get<Object?>('/'), {'a': 1});
    }, overrides);
    expect(overrides.clients, 1);
    net.close();
  });

  group('NetSocket', () {
    test('a connect that answers after the timeout is closed', () async {
      final closeCodes = <int?>[];
      handle = (request) async {
        await Future<void>.delayed(const Duration(milliseconds: 300));
        final ws = await WebSocketTransformer.upgrade(request);
        ws.listen(null, onDone: () => closeCodes.add(ws.closeCode));
      };
      await expectLater(
        connectSocket(
          Uri.parse('ws://127.0.0.1:${server.port}/ws'),
          protocols: null,
          headers: const {'authorization': 'Bearer secret'},
          pingInterval: null,
          connectTimeout: const Duration(milliseconds: 50),
        ),
        throwsA(isA<TimeoutException>()),
      );
      await until(() => closeCodes.isNotEmpty, 'late socket closed');
      expect(closeCodes.single, 1001);
    });

    test('a server that drops at once runs out the attempts', () async {
      var connections = 0;
      handle = (request) async {
        final ws = await WebSocketTransformer.upgrade(request);
        connections++;
        await ws.close(1011, 'bye');
      };
      final socket = NetSocket(
        Uri.parse('ws://127.0.0.1:${server.port}/ws'),
        reconnect: const RetryPolicy(
          times: 3,
          delay: Duration(milliseconds: 5),
        ),
        stableAfter: const Duration(hours: 1),
      );
      await until(() => socket.isClosed, 'gave up');
      expect(connections, 4);
    });

    test('a connection that stayed up starts the count over', () async {
      var connections = 0;
      handle = (request) async {
        final ws = await WebSocketTransformer.upgrade(request);
        connections++;
        await Future<void>.delayed(const Duration(milliseconds: 30));
        await ws.close(1011, 'bye');
      };
      final socket = NetSocket(
        Uri.parse('ws://127.0.0.1:${server.port}/ws'),
        reconnect: const RetryPolicy(
          times: 2,
          delay: Duration(milliseconds: 5),
        ),
        stableAfter: const Duration(milliseconds: 10),
      );
      await until(() => connections >= 6, 'kept reconnecting');
      expect(socket.isClosed, isFalse);
      socket.dispose();
    });

    test('reconnect waits are spread by the jitter', () async {
      handle = (request) async {
        request.response.statusCode = 403;
        await request.response.close();
      };
      final socket = NetSocket(
        Uri.parse('ws://127.0.0.1:${server.port}/ws'),
        reconnect: const RetryPolicy(
          times: 12,
          delay: Duration(milliseconds: 20),
        ),
        maxDelay: const Duration(milliseconds: 20),
      );
      await until(() => socket.isClosed, 'gave up');
      final waits = [
        for (final r in log.records)
          if (RegExp(r'reconnecting in (\d+) ms').firstMatch(r.message)
              case final m?)
            int.parse(m.group(1)!),
      ];
      expect(waits, hasLength(12));
      expect(waits.every((w) => w >= 10 && w <= 30), isTrue, reason: '$waits');
      expect(waits.toSet().length, greaterThan(1), reason: '$waits');
    });

    test('warns when credentials would go over ws:// to another host', () {
      NetSocket(
        Uri.parse('ws://lucia-test.invalid/ws'),
        headers: const {'Authorization': 'Bearer x'},
        reconnect: const RetryPolicy(times: 0),
      ).dispose();
      NetSocket(
        Uri.parse('ws://127.0.0.1:1/ws'),
        headers: const {'authorization': 'Bearer x'},
        reconnect: const RetryPolicy(times: 0),
      ).dispose();
      NetSocket(
        Uri.parse('wss://lucia-test.invalid/ws'),
        headers: const {'authorization': 'Bearer x'},
        reconnect: const RetryPolicy(times: 0),
      ).dispose();
      NetSocket(
        Uri.parse('ws://lucia-test.invalid/ws'),
        headers: const {'x-app': 'shop'},
        reconnect: const RetryPolicy(times: 0),
      ).dispose();
      final warnings = [
        for (final r in log.records)
          if (r.message.contains('clear text')) r,
      ];
      expect(warnings, hasLength(1));
      expect(warnings.single.level, LogLevel.warn);
      expect(warnings.single.message, contains('lucia-test.invalid'));
    });
  });
}
