// A gRPC-Web trailer frame is limited like HTTP/2 trailers (64 KiB): a
// prefix asking for more fails the call at once, before anything of it is
// buffered.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_grpc/lucia_grpc.dart';
import 'package:lucia_net/lucia_net.dart';

final _raw = Method<List<int>, List<int>>('/a/B', (r) => r, (b) => b);

final class _Fake implements Transport {
  _Fake(this.prefix, [this.tail = const []]);
  final List<int> prefix;
  final List<int> tail;
  int sent = 0;
  Timer? _timer;

  @override
  Future<TransportResponse> send(TransportRequest request) async {
    final body = StreamController<List<int>>();
    body.add(prefix);
    if (tail.isNotEmpty) {
      body.add(tail);
      unawaited(body.close());
    } else {
      _timer = Timer.periodic(const Duration(milliseconds: 5), (t) {
        if (body.isClosed || sent > (64 << 20)) {
          t.cancel();
          return;
        }
        body.add(List.filled(1 << 20, 0x41));
        sent += 1 << 20;
      });
    }
    return TransportResponse(
      status: 200,
      headers: {'content-type': 'application/grpc-web+proto'},
      body: body.stream,
    );
  }

  @override
  void close() => _timer?.cancel();
}

void main() {
  test('a 2 GiB trailer frame prefix fails with resourceExhausted', () async {
    final fake = _Fake([0x80, 0x7f, 0xff, 0xff, 0xf0]);
    final channel = GrpcWebChannel(Uri.parse('http://x'), http: fake);
    final sw = Stopwatch()..start();
    await expectLater(
      channel.unary<List<int>, List<int>>(_raw, const [
        1,
      ], options: const CallOptions(timeout: Duration(seconds: 5))),
      throwsA(
        isA<GrpcError>().having(
          (e) => e.code,
          'code',
          StatusCode.resourceExhausted,
        ),
      ),
    );
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));
    fake.close();
  });

  test('a normal trailer frame is still read', () async {
    final trailer = 'grpc-status: 0\r\n'.codeUnits;
    final message = [0, 0, 0, 0, 1, 7];
    final fake = _Fake([...message, 0x80, 0, 0, 0, trailer.length], trailer);
    final channel = GrpcWebChannel(Uri.parse('http://x'), http: fake);
    expect(await channel.unary<List<int>, List<int>>(_raw, const [1]), [7]);
  });
}
