// Micro-benchmark: Lucia's one-pass JSON decoder vs the SDK's fused decoder
// on the /big.json body, alternating, 15 runs per round.
import 'dart:convert';

import 'package:lucia_net/src/json_fast.dart';

import '../bin/fast_server.dart' show bigJsonBody;

final _sdk = utf8.decoder.fuse(const JsonDecoder());

void main() {
  final b = bigJsonBody();
  print('bytes ${b.length}');
  for (var r = 0; r < 5; r++) {
    final xs = <double>[], ys = <double>[];
    for (var k = 0; k < 15; k++) {
      var s = Stopwatch()..start();
      final a = _sdk.convert(b);
      xs.add(s.elapsedMicroseconds / 1000);
      s = Stopwatch()..start();
      final f = fastJsonDecode(b);
      ys.add(s.elapsedMicroseconds / 1000);
      if (identical(f, jsonFallback) || (f! as List).length != (a! as List).length) {
        throw StateError('bad');
      }
    }
    xs.sort();
    ys.sort();
    print('sdk ${xs[7]} (min ${xs[0]})   lucia ${ys[7]} (min ${ys[0]})');
  }
}
