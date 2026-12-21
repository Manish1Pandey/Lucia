// A proxy or captive portal answering 200 text/html: the first bytes
// "<htm" read as a gRPC prefix claim a 1.75 GB message. The call must fail
// (unknown, wrong content type) without allocating it.
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';

import 'support/hostile_server.dart';
import 'support/one_call.dart';

void main() {
  test('200 text/html body: unknown, peak RSS +<64 MiB, no hang', () async {
    final (server, channel) = await oneAnswer(
      okResponseHeaders(contentType: 'text/html; charset=utf-8'),
      [utf8.encode('<html><body>Please sign in to the Wi-Fi</body></html>')],
      null,
    );
    final start = ProcessInfo.maxRss;
    final sw = Stopwatch()..start();
    try {
      await channel.unary<List<int>, List<int>>(rawMethod, const [1]);
      fail('succeeded');
    } on GrpcError catch (e) {
      expect(e.code, StatusCode.unknown, reason: '$e');
    }
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    expect(peakGrowthMiB(start), lessThan(64));
    await channel.terminate();
    await server.close();
  }, timeout: const Timeout(Duration(seconds: 30)));
}
