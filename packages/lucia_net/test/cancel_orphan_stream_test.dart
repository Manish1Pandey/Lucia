// A cancel that lands after the attempt already produced its NetStream, but
// before the caller's future (Net._run's `out`) completed, gives the caller
// NetCancelled while the NetStream is dropped. Nobody can end that stream,
// so its _Call stays in Net._timeouts and the 30 s deadline timer stays
// active (a Flutter widget test then fails with "A Timer is still pending").
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_net/lucia_net.dart';

final class _Instant implements Transport {
  @override
  Future<TransportResponse> send(TransportRequest request) async =>
      TransportResponse(
        status: 200,
        headers: const {},
        body: StreamController<List<int>>().stream,
      );
  @override
  void close() {}
}

void main() {
  for (var k = 0; k < 8; k++) {
    test('cancel after $k microtask hops leaves no active timer', () async {
      final timers = <Timer>[];
      Object? result;
      await runZoned(
        () async {
          final net = Net(
            baseUrl: 'https://api.test',
            transport: _Instant(),
            timeout: const Duration(seconds: 30),
          );
          final token = CancelToken();
          final future = net.stream(NetRequest('GET', 'x', cancel: token));
          for (var i = 0; i < k; i++) {
            await Future<void>.microtask(() {});
          }
          token.cancel();
          try {
            result = await future;
          } catch (e) {
            result = e;
          }
          if (result is NetStream) {
            await (result! as NetStream).body
                .listen(null, onError: (_) {})
                .cancel();
          }
          // Let the idle checks (32 microtask hops) run
          await Future<void>.delayed(const Duration(milliseconds: 50));
        },
        zoneSpecification: ZoneSpecification(
          createTimer: (self, parent, zone, d, f) {
            final t = parent.createTimer(zone, d, f);
            if (d.inSeconds >= 1) timers.add(t);
            return t;
          },
        ),
      );
      final active = timers.where((t) => t.isActive).length;
      for (final t in timers) {
        t.cancel();
      }
      // ignore: avoid_print
      print('k=$k -> ${result.runtimeType}, active long timers: $active');
      expect(active, 0, reason: 'result was ${result.runtimeType}');
    });
  }
}
