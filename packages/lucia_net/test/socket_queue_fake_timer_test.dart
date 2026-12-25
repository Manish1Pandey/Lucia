import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

void main() {
  group('NetSocket queueLimit <= 0', () {
    test('queueLimit 0 drops messages sent while not open', () async {
      final s = NetSocket(Uri.parse('ws://127.0.0.1:1/x'), queueLimit: 0);
      expect(() => s.send('hi'), returnsNormally);
      expect(() => s.sendJson({'a': 1}), returnsNormally);
      await s.close();
    });

    test('a negative queueLimit drops messages too', () async {
      final s = NetSocket(Uri.parse('ws://127.0.0.1:1/x'), queueLimit: -1);
      expect(() => s.send('hi'), returnsNormally);
      await s.close();
    });
  });

  testWidgets('a cancelled delayed FakeResponse leaves no pending timer', (
    tester,
  ) async {
    final fake = FakeTransport()
      ..on(
        'GET',
        '/slow',
        (_) => FakeResponse.json({}, delay: const Duration(seconds: 10)),
      );
    final net = Net(
      baseUrl: 'https://api.test',
      transport: fake,
      retry: const RetryPolicy(times: 0),
    );
    final token = CancelToken();
    Object? err;
    unawaited(
      net
          .send(NetRequest('GET', '/slow', cancel: token))
          .then<void>((_) {}, onError: (Object e) => err = e),
    );
    await tester.pump(const Duration(milliseconds: 10));
    token.cancel();
    await tester.pump();
    await tester.pump();
    expect(err, isA<NetCancelled>());
    await tester.pumpWidget(const SizedBox());
  });

  test('a timed-out delayed FakeResponse cancels its delay timer', () async {
    // Net's timeouts run on a real clock, so this runs in real time and
    // watches the timers made in its zone.
    final timers = <Timer>[];
    await runZoned(
      () async {
        final fake = FakeTransport()
          ..on(
            'GET',
            '/slow',
            (_) => FakeResponse.json({}, delay: const Duration(seconds: 10)),
          );
        final net = Net(
          baseUrl: 'https://api.test',
          transport: fake,
          timeout: const Duration(milliseconds: 50),
          retry: const RetryPolicy(times: 0),
        );
        await expectLater(
          net.send(NetRequest('GET', '/slow')),
          throwsA(isA<NetTimeout>()),
        );
      },
      zoneSpecification: ZoneSpecification(
        createTimer: (self, parent, zone, duration, callback) {
          final timer = parent.createTimer(zone, duration, callback);
          if (duration == const Duration(seconds: 10)) timers.add(timer);
          return timer;
        },
      ),
    );
    expect(timers, hasLength(1));
    expect(timers.single.isActive, isFalse);
  });
}
