// Regression tests for the fourth sweep of lucia_net fixes.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

/// Answers every call with [chunks], reporting [length] as the
/// content length (less than the bytes it sends).
final class _ShortLengthTransport implements Transport {
  _ShortLengthTransport(this.chunks, this.length);
  final List<List<int>> chunks;
  final int length;

  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      TransportResponse(
        status: 200,
        headers: const {'content-type': 'application/json'},
        body: Stream.fromIterable(chunks),
        contentLength: length,
      );

  @override
  void close() {}
}

void main() {
  group('typed call with a body longer than its content-length', () {
    Future<void> check(List<List<int>> chunks) async {
      final uncaught = <Object>[];
      Object? result;
      await runZonedGuarded(() async {
        final net = Net(
          baseUrl: 'https://x.test',
          transport: _ShortLengthTransport(chunks, 4),
          timeout: const Duration(seconds: 2),
          retry: const RetryPolicy(times: 0),
        );
        result = await net
            .get<Object?>('/x')
            .timeout(const Duration(seconds: 1));
      }, (e, s) => uncaught.add(e));
      expect(uncaught, isEmpty);
      expect(result, {'a': 1});
    }

    test('one chunk', () => check([utf8.encode('{"a":1}')]));
    test('split chunks', () => check([utf8.encode('{"a'), utf8.encode('":1}')]));
  });

  test('a quoted charset in content-type is used to decode the body', () {
    final r = NetResponse(
      request: NetRequest('GET', '/x'),
      url: Uri.parse('https://x.test/x'),
      status: 200,
      headers: const {'content-type': 'text/plain; charset="iso-8859-1"'},
      bytes: Uint8List.fromList([0x63, 0x61, 0x66, 0xe9]),
    );
    expect(r.text, 'café');
  });
}
