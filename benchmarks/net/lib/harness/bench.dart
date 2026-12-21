// Benchmark workloads, shared by the JIT (flutter test) and AOT (dart compile exe) runs.
import 'dart:async';

import 'dart:typed_data';

import 'package:lucia_net/lucia_net.dart';

import 'contract.dart';

double median(List<double> xs) {
  final s = [...xs]..sort();
  return s[s.length ~/ 2];
}

Future<double> sequentialRps(ApiClient c, int n) async {
  final clock = Stopwatch()..start();
  for (var i = 0; i < n; i++) {
    await c.getItem(1);
  }
  return n / (clock.elapsedMicroseconds / 1e6);
}

Future<double> parallelRps(ApiClient c, int n, int pool) async {
  var next = 0;
  final clock = Stopwatch()..start();
  Future<void> worker() async {
    while (next < n) {
      next++;
      await c.getItem(1);
    }
  }

  await Future.wait([for (var i = 0; i < pool; i++) worker()]);
  return n / (clock.elapsedMicroseconds / 1e6);
}

Future<double> downloadMs(ApiClient c) async {
  final clock = Stopwatch()..start();
  await c.download();
  return clock.elapsedMicroseconds / 1000;
}

/// Median of [runs] after one warm-up run.
Future<Map<String, double>> benchClient(ApiClient c, {int runs = 5}) async {
  await sequentialRps(c, 200);
  await parallelRps(c, 200, 16);
  await downloadMs(c);
  final seq = <double>[], par = <double>[], dl = <double>[];
  for (var r = 0; r < runs; r++) {
    seq.add(await sequentialRps(c, 1000));
    par.add(await parallelRps(c, 1000, 16));
    dl.add(await downloadMs(c));
  }
  return {
    'seq_rps': median(seq),
    'par_rps': median(par),
    'download_ms': median(dl),
  };
}

/// lucia_net's streaming path (net.stream + BytesBuilder), for comparison
/// with its default send() download.
Future<double> luciaStreamDownloadMs(String baseUrl, {int runs = 5}) async {
  final net = Net(baseUrl: baseUrl);
  Future<double> once() async {
    final clock = Stopwatch()..start();
    final res = await net.stream(NetRequest('GET', '/large'));
    final b = BytesBuilder(copy: false);
    await res.body.forEach(b.add);
    if (b.length != 5 * 1024 * 1024) throw StateError('short');
    return clock.elapsedMicroseconds / 1000;
  }

  await once();
  final xs = [for (var i = 0; i < runs; i++) await once()];
  net.close();
  return median(xs);
}
