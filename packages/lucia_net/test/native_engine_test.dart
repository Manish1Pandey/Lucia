// The native socket engine (plain http on macOS, iOS, Android, Linux):
// fd leaks, cancels at every stage, resets, half-close, backpressure and
// huge headers. The cases that compare behaviour run on both engines.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'native_probe.dart';

final bool posix =
    Platform.isMacOS ||
    Platform.isLinux ||
    Platform.isAndroid ||
    Platform.isIOS;

/// Open fds of this process.
int openFds() => openFdCount();

/// A server whose [handle] gets every accepted socket.
final class Server {
  Server._(this._server);
  final ServerSocket _server;
  int accepted = 0;
  int closed = 0;
  late void Function(Socket socket) handle;

  static Future<Server> start(void Function(Socket socket) handle) async {
    final server = Server._(
      await ServerSocket.bind(InternetAddress.loopbackIPv4, 0),
    )..handle = handle;
    server._server.listen((socket) {
      server.accepted++;
      socket.done.then<void>(
        (_) => server.closed++,
        onError: (Object _) => server.closed++,
      );
      server.handle(socket);
    });
    return server;
  }

  String get base => 'http://127.0.0.1:${_server.port}';
  Future<void> close() => _server.close();
}

/// Reads requests on [socket] and calls [onHead] with each head.
void onRequests(Socket socket, void Function(String head) onHead) {
  final buf = <int>[];
  socket.listen(
    (data) {
      buf.addAll(data);
      while (true) {
        final text = latin1.decode(buf);
        final end = text.indexOf('\r\n\r\n');
        if (end < 0) return;
        final m = RegExp(
          r'content-length: (\d+)',
          caseSensitive: false,
        ).firstMatch(text.substring(0, end));
        final length = m == null ? 0 : int.parse(m[1]!);
        if (buf.length < end + 4 + length) return;
        buf.removeRange(0, end + 4 + length);
        onHead(text.substring(0, end));
      }
    },
    onError: (Object _) {},
    onDone: () => socket.destroy(),
  );
}

const ok = 'HTTP/1.1 200 OK\r\ncontent-length: 2\r\n\r\nok';

Future<String> text(Net net, String path) async =>
    (await net.send(NetRequest('GET', path))).text;

Future<void> until(bool Function() test, String what) async {
  for (var i = 0; i < 400; i++) {
    if (test()) return;
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('timed out waiting for $what');
}

void main() {
  setUpAll(() => Lucia.logger = Logger(level: LogLevel.off));

  test('plain http uses dart:io sockets by default', () async {
    expect(HttpTransport.useNativeSockets, isFalse);
    final server = await Server.start(
      (s) => onRequests(s, (_) => s.add(utf8.encode(ok))),
    );
    final before = nativeLiveCount() ?? 0;
    final net = Net(baseUrl: server.base);
    expect(await text(net, '/'), 'ok');
    expect(nativeLiveCount() ?? 0, before);
    net.close();
    await server.close();
  });

  test('the opt-in uses the native engine on POSIX', () async {
    final server = await Server.start(
      (s) => onRequests(s, (_) => s.add(utf8.encode(ok))),
    );
    HttpTransport.useNativeSockets = true;
    addTearDown(() => HttpTransport.useNativeSockets = false);
    final net = Net(baseUrl: server.base);
    expect(await text(net, '/'), 'ok');
    if (posix) {
      // The pooled connection is a native one.
      expect(nativeLiveCount(), 1);
    }
    net.close();
    await server.close();
    if (posix) expect(nativeLiveCount(), 0);
  });

  for (final native in [true, false]) {
    final engine = native ? 'native' : 'dart:io';
    group('$engine engine', () {
      setUp(() => HttpTransport.useNativeSockets = native);
      tearDown(() => HttpTransport.useNativeSockets = false);

      test('no fd leak over 10,000 connections', () async {
        final server = await Server.start(
          (s) => onRequests(s, (_) {
            s.add(
              utf8.encode(
                'HTTP/1.1 200 OK\r\nconnection: close\r\ncontent-length: 2\r\n\r\nok',
              ),
            );
            unawaited(s.close());
          }),
        );
        final net = Net(baseUrl: server.base);
        // Warm up (the poller's own fds, the first connection).
        for (var i = 0; i < 20; i++) {
          await text(net, '/');
        }
        await until(() => server.closed == server.accepted, 'warm-up closes');
        final before = openFds();
        for (var i = 0; i < 10000; i++) {
          expect(await text(net, '/'), 'ok');
        }
        await until(() => server.closed == server.accepted, 'all closes');
        await Future<void>.delayed(const Duration(milliseconds: 100));
        final after = openFds();
        expect(server.accepted, 10020);
        expect(
          after - before,
          lessThanOrEqualTo(2),
          reason: '$before → $after',
        );
        if (posix) expect(nativeLiveCount() ?? 0, 0);
        net.close();
        await server.close();
      }, timeout: const Timeout(Duration(minutes: 3)));

      test('cancel during connect', () async {
        // A non-routable address: the connect stays in progress (or fails
        // fast on networks that reject it at once).
        final net = Net(baseUrl: 'http://10.255.255.1:81');
        final token = CancelToken();
        final fdsBefore = openFds();
        final call = net.get<Object?>('/', cancel: token);
        await Future<void>.delayed(const Duration(milliseconds: 30));
        token.cancel();
        final sw = Stopwatch()..start();
        await expectLater(
          call,
          throwsA(anyOf(isA<NetCancelled>(), isA<NetOffline>())),
        );
        expect(sw.elapsedMilliseconds, lessThan(1000));
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(openFds(), lessThanOrEqualTo(fdsBefore));
        net.close();
      });

      test('cancel during read: the server sees the close', () async {
        final server = await Server.start(
          (s) => onRequests(
            s,
            (_) => s.add(
              utf8.encode('HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\npart'),
            ),
          ),
        );
        final net = Net(baseUrl: server.base);
        final token = CancelToken();
        final response = await net.stream(
          NetRequest('GET', '/', cancel: token),
        );
        final got = <int>[];
        final body = response.body.listen(got.addAll, onError: (Object _) {});
        await until(() => got.length == 4, 'first bytes');
        token.cancel();
        await until(() => server.closed == 1, 'server sees close');
        await body.cancel();
        net.close();
        await server.close();
      });

      test('cancel during write (server never reads)', () async {
        var got = 0;
        var ended = false;
        final held = <StreamSubscription<Uint8List>>[];
        final server = await Server.start((s) {
          // Not read until the cancel: the client's send buffer fills.
          held.add(
            s.listen(
              (d) => got += d.length,
              onError: (Object _) {
                ended = true;
                s.destroy();
              },
              onDone: () {
                ended = true;
                s.destroy();
              },
            )..pause(),
          );
        });
        final live = nativeLiveCount() ?? 0;
        final net = Net(baseUrl: server.base);
        final token = CancelToken();
        final call = net.post<Object?>(
          '/',
          bytes: Uint8List(64 << 20),
          cancel: token,
        );
        await Future<void>.delayed(const Duration(milliseconds: 200));
        token.cancel();
        await expectLater(call, throwsA(isA<NetCancelled>()));
        // The server reads now: what was sent, then the end.
        for (final sub in held) {
          sub.resume();
        }
        await until(() => ended, 'server sees close');
        // The send buffer held the rest back: far from 64 MiB went out.
        expect(got, lessThan(64 << 20));
        expect(nativeLiveCount() ?? 0, live);
        net.close();
        await server.close();
      });

      test('close with a pooled idle connection', () async {
        final server = await Server.start(
          (s) => onRequests(s, (_) => s.add(utf8.encode(ok))),
        );
        final net = Net(baseUrl: server.base);
        expect(await text(net, '/'), 'ok');
        expect(await text(net, '/'), 'ok');
        expect(server.accepted, 1);
        net.close();
        await until(() => server.closed == 1, 'server sees close');
        await server.close();
      });

      test('peer reset fails the call as offline', () async {
        final server = await Server.start((s) {
          onRequests(s, (_) {
            // SO_LINGER 0: close sends a reset.
            final darwin = Platform.isMacOS || Platform.isIOS;
            final linger = Uint8List(8)..[0] = 1;
            s.setRawOption(
              RawSocketOption(darwin ? 0xffff : 1, darwin ? 0x80 : 13, linger),
            );
            s.add(
              utf8.encode('HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\n'),
            );
            Timer(const Duration(milliseconds: 20), s.destroy);
          });
        });
        final net = Net(baseUrl: server.base);
        await expectLater(net.get<Object?>('/'), throwsA(isA<NetError>()));
        net.close();
        await server.close();
      });

      test('half-close: a body read until the server closes', () async {
        final server = await Server.start(
          (s) => onRequests(s, (_) {
            s.add(utf8.encode('HTTP/1.1 200 OK\r\nconnection: close\r\n\r\n'));
            s.add(utf8.encode('until-close body'));
            unawaited(s.close()); // FIN only; the server still reads
          }),
        );
        final net = Net(baseUrl: server.base);
        expect(await text(net, '/'), 'until-close body');
        net.close();
        await server.close();
      });

      test('huge headers: 60 KiB pass, past 64 KiB fail', () async {
        var size = 60 * 1024;
        final server = await Server.start(
          (s) => onRequests(s, (_) {
            s.add(
              utf8.encode(
                'HTTP/1.1 200 OK\r\nx-big: ${'a' * size}\r\n'
                'content-length: 2\r\n\r\nok',
              ),
            );
          }),
        );
        final net = Net(baseUrl: server.base);
        final r = await net.send(NetRequest('GET', '/'));
        expect(r.text, 'ok');
        expect(r.headers['x-big']!.length, size);
        size = 70 * 1024;
        await expectLater(text(net, '/again'), throwsA(isA<NetError>()));
        net.close();
        await server.close();
      });

      test('connection refused fails as offline', () async {
        final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
        final port = s.port;
        await s.close();
        final net = Net(baseUrl: 'http://127.0.0.1:$port');
        await expectLater(
          net.get<Object?>('/'),
          throwsA(
            isA<NetOffline>().having(
              (e) => '$e',
              'text',
              contains('Connection refused'),
            ),
          ),
        );
        net.close();
      });

      test('IPv6 loopback', () async {
        final ServerSocket s;
        try {
          s = await ServerSocket.bind(InternetAddress.loopbackIPv6, 0);
        } on SocketException {
          markTestSkipped('no IPv6 here');
          return;
        }
        s.listen((c) => onRequests(c, (_) => c.add(utf8.encode(ok))));
        final net = Net(baseUrl: 'http://[::1]:${s.port}');
        expect(await text(net, '/'), 'ok');
        net.close();
        await s.close();
      });
    });
  }
}
