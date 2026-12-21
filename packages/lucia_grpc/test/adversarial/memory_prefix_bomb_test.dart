// A length prefix of 2^31-1 (the largest a server can claim) must fail the
// call with resourceExhausted from the prefix alone: no 2 GiB allocation,
// no wait for bytes that never come (FR-GRPC-10).
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';

import 'support/hostile_server.dart';
import 'support/one_call.dart';

void main() {
  test('2 GiB length prefix: resourceExhausted, peak RSS +<64 MiB', () async {
    final (server, channel) = await oneAnswer(okResponseHeaders(), [
      grpcMessage(List.filled(10, 1), lengthOverride: 0x7fffffff),
    ], null);
    final start = ProcessInfo.maxRss;
    final sw = Stopwatch()..start();
    try {
      await channel.unary<List<int>, List<int>>(rawMethod, const [1]);
      fail('succeeded');
    } on GrpcError catch (e) {
      expect(e.code, StatusCode.resourceExhausted, reason: '$e');
    }
    expect(sw.elapsed, lessThan(const Duration(seconds: 3)));
    expect(peakGrowthMiB(start), lessThan(64));
    await channel.terminate();
    await server.close();
  }, timeout: const Timeout(Duration(seconds: 30)));
}
