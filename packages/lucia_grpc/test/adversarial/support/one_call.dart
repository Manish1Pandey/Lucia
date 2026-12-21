// Shared setup for the memory-bomb tests: one hostile answer, one call.
// Each bomb lives in its own test file because flutter test runs every file
// in its own process, so ProcessInfo.maxRss (the peak) is per bomb.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:lucia_grpc/io.dart';

import 'hostile_server.dart';

final rawMethod = Method<List<int>, List<int>>(
  '/adv.Svc/Call',
  (r) => r,
  (b) => b,
);

/// Starts a server answering the first call with [head] HEADERS, then each
/// of [data] as one or more DATA frames (split at 16 KB), then [tail]
/// trailers (none when null, leaving the stream open).
Future<(HostileServer, Http2Channel)> oneAnswer(
  List<int> head,
  List<List<int>> data,
  List<int>? tail,
) async {
  final server = await HostileServer.start((p) async {
    p.handshake();
    final req = await p.waitRequest();
    await p.requestEnd(req.stream);
    p.send(frame(Ft.headers, Ff.endHeaders, req.stream, head));
    for (final d in data) {
      for (var at = 0; at < d.length; at += 16384) {
        final end = at + 16384 < d.length ? at + 16384 : d.length;
        p.send(frame(Ft.data, 0, req.stream, d.sublist(at, end)));
      }
    }
    if (tail != null) {
      p.send(frame(Ft.headers, Ff.endHeaders | Ff.endStream, req.stream, tail));
    }
  });
  final channel = Http2Channel(
    '127.0.0.1',
    port: server.port,
    security: const ChannelSecurity.insecure(),
    connection: const ConnectionOptions(
      connectTimeout: Duration(seconds: 2),
      initialWindowSize: 16 << 20,
    ),
    options: const CallOptions(timeout: Duration(seconds: 6)),
  );
  return (server, channel);
}

/// gzip of [total] zero bytes, built in 1 MiB steps so building it does
/// not itself raise the peak RSS.
Uint8List gzipZeros(int total) {
  final out = BytesBuilder(copy: false);
  final sink = ByteConversionSink.withCallback(out.add);
  final enc = GZipCodec(level: 9).encoder.startChunkedConversion(sink);
  final chunk = Uint8List(1 << 20);
  for (var i = 0; i < total >> 20; i++) {
    enc.add(chunk);
  }
  enc.close();
  return out.takeBytes();
}

/// Peak RSS growth in MiB since [startMaxRss].
int peakGrowthMiB(int startMaxRss) => (ProcessInfo.maxRss - startMaxRss) >> 20;
