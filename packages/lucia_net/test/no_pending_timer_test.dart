// A finished call leaves no timer behind: Flutter's widget tests fail when
// a timer is still pending at the end of the test.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_net/lucia_net.dart';
import 'package:lucia_net/testing.dart';

void main() {
  testWidgets('a finished call leaves no pending timer', (tester) async {
    final fake = FakeTransport()
      ..on('GET', '/me', (_) => FakeResponse.json({'name': 'Ana'}));
    final net = Net(
      baseUrl: 'https://api.test',
      transport: fake,
      timeout: const Duration(seconds: 30),
    );
    await tester.pumpWidget(const SizedBox());
    final body = await net.get<Object?>('me');
    expect(body, {'name': 'Ana'});
  });

  testWidgets('a failed call leaves no pending timer', (tester) async {
    final fake = FakeTransport()
      ..on('GET', '/me', (_) => FakeResponse.json({}, status: 401));
    final net = Net(
      baseUrl: 'https://api.test',
      transport: fake,
      timeout: const Duration(seconds: 30),
    );
    Object? error;
    try {
      await net.get<Object?>('me');
    } catch (e) {
      error = e;
    }
    expect(error, isA<NetHttpError>());
  });

  testWidgets(
    'a pooled keep-alive connection closes in simulated time too',
    (tester) async {
      // Flutter's test binding answers every dart:io request with 400;
      // this test needs the real network (to a local server).
      final saved = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = saved);
      final server = await tester.runAsync(
        () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
      );
      server!.listen((req) {
        req.response
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'name': 'Ana'}))
          ..close();
      });
      final net = Net(baseUrl: 'http://127.0.0.1:${server.port}');
      // Started in the test's simulated zone, as a widget would, so the
      // pool's idle sweep timer is a simulated one.
      Object? body;
      unawaited(net.get<Object?>('me').then((b) => body = b));
      for (var i = 0; i < 100 && body == null; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(body, {'name': 'Ana'});
      // Past the 15 s idle limit: the connection closes and the sweep
      // timer ends, so no timer is left pending.
      await tester.pump(const Duration(seconds: 21));
      await tester.runAsync(() => server.close(force: true));
    },
    skip: kIsWeb, // a local socket server needs dart:io
  );
}
