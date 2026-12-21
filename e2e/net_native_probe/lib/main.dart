// lucia_net's native socket engine on a device: plain http to a server in
// this app (loopback), so no host server is needed. Prints one
// `NATIVE_E2E ...` line per check, then `NATIVE_E2E DONE pass=<n> fail=<n>`,
// and exits.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
// ignore: implementation_imports
import 'package:lucia_net/src/native_poller.dart';
import 'package:lucia_net/src/native_posix.dart';

const ok = 'HTTP/1.1 200 OK\r\ncontent-length: 2\r\n\r\nok';
var passed = 0, failed = 0;

void check(String what, bool good, [String detail = '']) {
  good ? passed++ : failed++;
  // ignore: avoid_print
  print('NATIVE_E2E ${good ? 'PASS' : 'FAIL'} $what $detail');
}

/// Open fds: every fd below 65536 that fcntl(F_GETFL) accepts (listing
/// /dev/fd stats each entry and fails on the listing's own fd).
int openFds() {
  var count = 0;
  for (var fd = 0; fd < 65536; fd++) {
    if (sysFcntl(fd, Posix.fGetfl, 0) != -1) count++;
  }
  return count;
}

Future<ServerSocket> serve(
  String? Function(String head) answer, {
  void Function(int micros)? closedAt,
  void Function(Socket socket)? onAccept,
}) async {
  final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((s) {
    s.setOption(SocketOption.tcpNoDelay, true);
    onAccept?.call(s);
    final buf = <int>[];
    s.listen(
      (data) {
        buf.addAll(data);
        while (true) {
          final text = latin1.decode(buf);
          final end = text.indexOf('\r\n\r\n');
          if (end < 0) return;
          final m = RegExp(r'content-length: (\d+)', caseSensitive: false)
              .firstMatch(text.substring(0, end));
          final length = m == null ? 0 : int.parse(m[1]!);
          if (buf.length < end + 4 + length) return;
          buf.removeRange(0, end + 4 + length);
          final reply = answer(text.substring(0, end));
          if (reply != null) s.add(utf8.encode(reply));
        }
      },
      onError: (Object _) {},
      onDone: () {
        closedAt?.call(DateTime.now().microsecondsSinceEpoch);
        s.destroy();
      },
    );
  });
  return server;
}

Future<String> text(Net net, String path) async =>
    (await net.send(NetRequest('GET', path))).text;

double median(List<double> xs) => (xs..sort())[xs.length ~/ 2];

Future<double> cancelClose(int n) async {
  int? closed;
  final server = await serve((_) => null, closedAt: (t) => closed = t);
  final net = Net(baseUrl: 'http://127.0.0.1:${server.port}');
  final xs = <double>[];
  for (var i = 0; i < n; i++) {
    closed = null;
    final token = CancelToken();
    final call = net.get<Object?>('/hang', cancel: token);
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final at = DateTime.now().microsecondsSinceEpoch;
    token.cancel();
    try {
      await call;
    } on NetCancelled {
      // expected
    }
    while (closed == null) {
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    xs.add((closed! - at) / 1000);
  }
  net.close();
  await server.close();
  return median(xs);
}

Future<void> run() async {
  Lucia.logger = Logger(level: LogLevel.off);
  check('dart:io is the default', !HttpTransport.useNativeSockets);
  HttpTransport.useNativeSockets = true;

  // Requests, keep-alive, chunked, upload.
  var connections = 0;
  final server = await serve(
    (head) {
      if (head.startsWith('POST')) {
        return 'HTTP/1.1 200 OK\r\ncontent-length: 4\r\n\r\ndone';
      }
      if (head.contains('/chunked')) {
        return 'HTTP/1.1 200 OK\r\ntransfer-encoding: chunked\r\n\r\n'
            '5\r\nhello\r\n6\r\n world\r\n0\r\n\r\n';
      }
      return ok;
    },
    onAccept: (_) => connections++,
  );
  final net = Net(baseUrl: 'http://127.0.0.1:${server.port}');
  var all = true;
  for (var i = 0; i < 20; i++) {
    all &= await text(net, '/') == 'ok';
  }
  check('20 GETs', all);
  check('keep-alive: one connection', connections == 1, '$connections');
  check(
    'the pooled connection is native',
    NativePoller.existing?.liveCount == 1,
    '${NativePoller.existing?.liveCount}',
  );
  check('chunked body', await text(net, '/chunked') == 'hello world');
  var sent = 0;
  final up = await net.send(
    NetRequest(
      'POST',
      '/up',
      bytes: Uint8List(3 << 20),
      onSend: (done, _) => sent = done,
    ),
  );
  check('3 MiB upload', up.text == 'done' && sent == 3 << 20, '$sent');
  net.close();
  await server.close();
  check('closed: no native sockets left', NativePoller.existing?.liveCount == 0);

  // fd leak.
  final closing = await serve(
    (_) => 'HTTP/1.1 200 OK\r\nconnection: close\r\ncontent-length: 2\r\n'
        '\r\nok',
  );
  final net2 = Net(baseUrl: 'http://127.0.0.1:${closing.port}');
  for (var i = 0; i < 20; i++) {
    await text(net2, '/');
  }
  await Future<void>.delayed(const Duration(milliseconds: 200));
  final before = openFds();
  all = true;
  for (var i = 0; i < 2000; i++) {
    all &= await text(net2, '/') == 'ok';
  }
  await Future<void>.delayed(const Duration(milliseconds: 300));
  final after = openFds();
  check('2,000 connections answered', all);
  check('no fd leak', after - before <= 4, 'fds $before -> $after');
  net2.close();
  await closing.close();

  // Cancel, timeout, refused.
  int? closed;
  final hang = await serve((_) => null, closedAt: (t) => closed = t);
  final net3 = Net(baseUrl: 'http://127.0.0.1:${hang.port}');
  final token = CancelToken();
  final call = net3.get<Object?>('/hang', cancel: token);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  token.cancel();
  Object? error;
  try {
    await call;
  } catch (e) {
    error = e;
  }
  check('cancel fails the call', error is NetCancelled, '$error');
  for (var i = 0; i < 100 && closed == null; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
  check('cancel closes the socket', closed != null);
  error = null;
  try {
    await net3.get<Object?>('/hang', timeout: const Duration(milliseconds: 100));
  } catch (e) {
    error = e;
  }
  check('timeout', error is NetTimeout, '$error');
  net3.close();
  final port = hang.port;
  await hang.close();
  final refused = Net(
    baseUrl: 'http://127.0.0.1:$port',
    retry: const RetryPolicy(times: 0),
  );
  error = null;
  try {
    await refused.get<Object?>('/');
  } catch (e) {
    error = e;
  }
  check('refused is offline', error is NetOffline, '$error');
  refused.close();

  // Cancel → server sees close, both engines, interleaved.
  final native = <double>[], io = <double>[];
  for (var round = 0; round < 5; round++) {
    HttpTransport.useNativeSockets = true;
    native.add(await cancelClose(21));
    HttpTransport.useNativeSockets = false;
    io.add(await cancelClose(21));
  }
  HttpTransport.useNativeSockets = true;
  // ignore: avoid_print
  print(
    'NATIVE_E2E ROW76 ${Platform.operatingSystem} ms, median of 5 rounds '
    '(21 cancels each): native ${median([...native]).toStringAsFixed(3)} '
    '[${native.map((x) => x.toStringAsFixed(3)).join(' ')}] dart:io '
    '${median([...io]).toStringAsFixed(3)} '
    '[${io.map((x) => x.toStringAsFixed(3)).join(' ')}]',
  );
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Directionality(
    textDirection: TextDirection.ltr,
    child: Center(child: Text('lucia_net native probe')),
  ));
  try {
    await run();
  } catch (e, s) {
    check('no exception', false, '$e\n$s');
  }
  // ignore: avoid_print
  print('NATIVE_E2E DONE pass=$passed fail=$failed');
  await Future<void>.delayed(const Duration(seconds: 1));
  exit(failed == 0 ? 0 : 1);
}
