// Regression tests for the fifth sweep of lucia_net fixes.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

void main() {
  test('close() from a reconnecting listener leaves no retry timer', () async {
    final retryTimers = <Timer>[];
    late NetSocket socket;
    await runZoned(
      () async {
        socket = NetSocket(
          Uri.parse('ws://127.0.0.1:1/x'),
          reconnect: const RetryPolicy(
            times: 5,
            delay: Duration(seconds: 20),
          ),
          reconnectJitter: 0,
        );
        socket.state.addListener(() {
          if (socket.state.peek == SocketState.reconnecting) {
            unawaited(socket.close());
          }
        });
        final deadline = DateTime.now().add(const Duration(seconds: 10));
        while (!socket.isClosed && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration == const Duration(seconds: 20)) retryTimers.add(timer);
          return timer;
        },
      ),
    );
    expect(socket.isClosed, isTrue);
    expect(
      retryTimers.where((t) => t.isActive),
      isEmpty,
      reason: 'retry timer left pending after close',
    );
  });
}
