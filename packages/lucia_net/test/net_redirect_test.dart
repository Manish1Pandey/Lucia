// Net(allowHttpsToHttpRedirect:): an https call redirected to plain http
// fails by default and is followed only when the option is on.
@TestOn('vm')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
import 'package:lucia_net/lucia_net.dart';

import 'tls_test_cert.dart';

void main() {
  late HttpServer plain;
  late HttpServer https;
  var plainHits = 0;

  setUpAll(() async {
    Lucia.logger = Logger(level: LogLevel.off);
    // Net's default transport uses the default TLS context: trust the test
    // CA there (this test process only).
    SecurityContext.defaultContext.setTrustedCertificatesBytes(
      utf8.encode(testCaCertificate),
    );
    plain = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    plain.listen((request) async {
      plainHits++;
      request.response
        ..headers.contentType = ContentType.json
        ..write('{"ok":true}');
      await request.response.close();
    });
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(testCertificate))
      ..usePrivateKeyBytes(utf8.encode(testPrivateKey));
    https = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      context,
    );
    https.listen((request) async {
      if (request.uri.path == '/direct') {
        request.response
          ..headers.contentType = ContentType.json
          ..write('{"direct":true}');
      } else {
        request.response
          ..statusCode = 302
          ..headers.set('location', 'http://127.0.0.1:${plain.port}/');
      }
      await request.response.close();
    });
  });

  tearDownAll(() async {
    await https.close(force: true);
    await plain.close(force: true);
  });

  String base() => 'https://127.0.0.1:${https.port}';

  test('https works with the test CA trusted', () async {
    final net = Net(baseUrl: base());
    expect(await net.get<Map<String, dynamic>>('/direct'), {'direct': true});
    net.close();
  });

  test('an https to http redirect fails by default', () async {
    final net = Net(baseUrl: base(), retry: const RetryPolicy(times: 0));
    plainHits = 0;
    await expectLater(net.get<Object?>('/moved'), throwsA(isA<NetOffline>()));
    expect(plainHits, 0, reason: 'nothing was sent in the clear');
    net.close();
  });

  test('allowHttpsToHttpRedirect: true follows it', () async {
    final net = Net(baseUrl: base(), allowHttpsToHttpRedirect: true);
    plainHits = 0;
    expect(await net.get<Map<String, dynamic>>('/moved'), {'ok': true});
    expect(plainHits, 1);
    net.close();
  });

  test('HttpTransport(allowHttpsToHttpRedirect:) does the same', () async {
    final strict = Net(
      baseUrl: base(),
      transport: HttpTransport(),
      retry: const RetryPolicy(times: 0),
    );
    await expectLater(
      strict.get<Object?>('/moved'),
      throwsA(isA<NetOffline>()),
    );
    strict.close();
    final lax = Net(
      baseUrl: base(),
      transport: HttpTransport(allowHttpsToHttpRedirect: true),
    );
    expect(await lax.get<Map<String, dynamic>>('/moved'), {'ok': true});
    lax.close();
  });
}
