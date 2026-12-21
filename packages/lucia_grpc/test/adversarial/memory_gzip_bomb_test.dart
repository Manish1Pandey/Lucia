// A 512 KB gzip message that inflates to 512 MiB, under a 4 MiB receive
// limit: resourceExhausted without inflating it all (FR-GRPC-10: checked
// after decompression; it must stop at the limit, not after).
@TestOn('vm') // sockets, zlib or dart:io: not on the web
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/io.dart';

import 'support/hostile_server.dart';
import 'support/one_call.dart';

void main() {
  test(
    'gzip bomb (512 MiB inflated): resourceExhausted, peak RSS +<128 MiB',
    () async {
      final bomb = gzipZeros(512 << 20);
      expect(bomb.length, lessThan(4 << 20));
      final (server, channel) = await oneAnswer(
        block([
          [':status', '200'],
          ['content-type', 'application/grpc'],
          ['grpc-encoding', 'gzip'],
        ]),
        [grpcMessage(bomb, compressed: true)],
        trailers(),
      );
      final start = ProcessInfo.maxRss;
      try {
        await channel.unary<List<int>, List<int>>(rawMethod, const [1]);
        fail('succeeded');
      } on GrpcError catch (e) {
        expect(e.code, StatusCode.resourceExhausted, reason: '$e');
      }
      expect(peakGrowthMiB(start), lessThan(128));
      await channel.terminate();
      await server.close();
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
