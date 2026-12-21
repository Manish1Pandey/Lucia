// Floor client for the ping-pong row (109): the least work any Dart client
// can do per round trip against the same package:grpc server. It speaks
// raw HTTP/2 on a RawSocket: one pre-built DATA frame out, read until one
// DATA frame comes back. No HPACK state, no protobuf, no streams, no
// futures beyond one Completer per round trip. Same method and output as
// client_bench.dart's `pingpong` (2,000 warm-up + 10,000 timed, p50/p99).
// Mode `cancel` (row 112): opens a Hold call, waits the same 20 ms, writes
// RST_STREAM straight to the socket and reads the server's stamp with
// LastCancel, exactly like client_bench.dart's `cancel` (60 calls, first
// 10 warm-up, medians).
//
//   dart run bin/tiesc_floor.dart <port> [pingpong|cancel]
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Uint8List _frame(int type, int flags, int stream, List<int> payload) {
  final b = BytesBuilder(copy: false)
    ..add([
      (payload.length >> 16) & 0xff,
      (payload.length >> 8) & 0xff,
      payload.length & 0xff,
      type,
      flags,
      (stream >> 24) & 0x7f,
      (stream >> 16) & 0xff,
      (stream >> 8) & 0xff,
      stream & 0xff,
    ])
    ..add(payload);
  return b.takeBytes();
}

List<int> _str(String s) {
  final b = ascii.encode(s);
  return [b.length, ...b];
}

List<int> _u32(int v) =>
    [(v >> 24) & 0x7f, (v >> 16) & 0xff, (v >> 8) & 0xff, v & 0xff];

Future<void> main(List<String> args) async {
  final port = int.parse(args[0]);
  final raw = await RawSocket.connect('127.0.0.1', port);
  raw.setOption(SocketOption.tcpNoDelay, true);

  final mode = args.length > 1 ? args[1] : 'pingpong';
  List<int> headersFor(String path) => <int>[
    0x83, // :method POST
    0x86, // :scheme http
    0x04, ..._str(path), // :path
    0x01, ..._str('127.0.0.1:$port'), // :authority
    0x00, ..._str('content-type'), ..._str('application/grpc'),
    0x00, ..._str('te'), ..._str('trailers'),
  ];
  final headers = headersFor('/bench.Bench/PingPong');
  // Payload{body: 16 zero bytes}, gRPC prefix, DATA frame on stream 1.
  final message = [0, 0, 0, 0, 18, 0x0a, 16, ...List.filled(16, 0)];
  final data = _frame(0, 0, 1, message);

  void write(List<int> bytes) {
    var off = 0;
    while (off < bytes.length) {
      off += raw.write(bytes, off);
    }
  }

  write([
    ...ascii.encode('PRI * HTTP/2.0\r\n\r\nSM\r\n\r\n'),
    ..._frame(4, 0, 0, const []),
    ..._frame(8, 0, 0, _u32(1 << 30)),
    if (mode == 'pingpong') ...[
      ..._frame(1, 4, 1, headers),
      ..._frame(8, 0, 1, _u32(1 << 30)),
    ],
  ]);

  var buf = Uint8List(0);
  Completer<void>? waiting;
  final dataWaiters = <int, Completer<Uint8List>>{};
  raw.listen((e) {
    if (e != RawSocketEvent.read) return;
    final got = raw.read();
    if (got == null) return;
    final all = Uint8List(buf.length + got.length)
      ..setRange(0, buf.length, buf)
      ..setRange(buf.length, buf.length + got.length, got);
    var at = 0;
    var replies = 0;
    while (all.length - at >= 9) {
      final len = (all[at] << 16) | (all[at + 1] << 8) | all[at + 2];
      if (all.length - at < 9 + len) break;
      final type = all[at + 3], flags = all[at + 4];
      if (type == 4 && flags & 1 == 0) write(_frame(4, 1, 0, const []));
      if (type == 6 && flags & 1 == 0) {
        write(_frame(6, 1, 0, all.sublist(at + 9, at + 9 + len)));
      }
      if (type == 7) throw StateError('server sent GOAWAY');
      if (type == 0 && len > 0) {
        final sid = ((all[at + 5] & 0x7f) << 24) | (all[at + 6] << 16) |
            (all[at + 7] << 8) | all[at + 8];
        final w = dataWaiters.remove(sid);
        if (w != null) {
          w.complete(Uint8List.fromList(all.sublist(at + 9, at + 9 + len)));
        } else {
          replies++;
        }
      }
      at += 9 + len;
    }
    buf = Uint8List.sublistView(all, at);
    for (var i = 0; i < replies; i++) {
      final w = waiting;
      waiting = null;
      w?.complete();
    }
  });

  if (mode == 'cancel') {
    var sid = 1;
    final empty = [0, 0, 0, 0, 0];
    Future<int> lastCancel() async {
      final s = sid += 2;
      final c = dataWaiters[s] = Completer<Uint8List>();
      write([
        ..._frame(1, 4, s, headersFor('/bench.Bench/LastCancel')),
        ..._frame(0, 1, s, empty),
      ]);
      final d = await c.future; // gRPC prefix, then Stamp{micros: varint}
      var v = 0, shift = 0, i = 6;
      if (d.length <= 5) return 0;
      while (true) {
        final b = d[i++];
        v |= (b & 0x7f) << shift;
        if (b < 0x80) break;
        shift += 7;
      }
      return v;
    }

    final fails = <int>[], seen = <int>[];
    for (var i = 0; i < 60; i++) {
      final s = sid += 2;
      write([
        ..._frame(1, 4, s, headersFor('/bench.Bench/Hold')),
        ..._frame(0, 1, s, empty),
      ]);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final t0 = DateTime.now().microsecondsSinceEpoch;
      final sw = Stopwatch()..start();
      write(_frame(3, 0, s, _u32(8))); // RST_STREAM CANCEL
      final f = sw.elapsedMicroseconds;
      var stamp = 0;
      for (var k = 0; k < 100 && stamp < t0; k++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
        stamp = await lastCancel();
      }
      if (i < 10) continue;
      fails.add(f);
      if (stamp >= t0) seen.add(stamp - t0);
    }
    if (seen.length < fails.length ~/ 2) throw StateError('server never saw cancels');
    double median(List<int> xs) => (([...xs]..sort())[xs.length ~/ 2]).toDouble();
    stdout.writeln(jsonEncode({
      'scenario': 'cancel',
      'fail_us': median(fails),
      'server_us': median(seen),
    }));
    exit(0);
  }

  Future<int> once() async {
    final sw = Stopwatch()..start();
    final c = waiting = Completer<void>();
    write(data);
    await c.future;
    return sw.elapsedMicroseconds;
  }

  for (var i = 0; i < 2000; i++) {
    await once();
  }
  const n = 10000;
  final lat = [for (var i = 0; i < n; i++) await once()]..sort();
  double pct(double p) => lat[((n - 1) * p).round()].toDouble();
  stdout.writeln(jsonEncode({
    'scenario': 'pingpong',
    'p50_us': pct(.5),
    'p99_us': pct(.99),
  }));
  exit(0);
}
