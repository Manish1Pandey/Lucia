// Not counted: t7 on both sides against a real local server.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:get/get.dart';
import 'package:lucia_comparison/scorecard/getx/t7_api.dart' as g7;
import 'package:lucia_comparison/scorecard/lucia/t7_api.dart' as l7;

void main() {
  // Widget tests answer every HTTP call with 400; this test uses a real
  // local server.
  setUpAll(() => HttpOverrides.global = null);

  for (final (name, view) in [('Lucia', l7.meView), ('GetX', g7.meView)]) {
    for (final (label, token, shown) in [
      ('authorised', 'good', 'Ana'),
      ('refused', 'bad', 'Error'),
    ]) {
      testWidgets('$name t7 api: $label', (tester) async {
        final server = await tester.runAsync(
          () => HttpServer.bind(InternetAddress.loopbackIPv4, 0),
        );
        server!.listen((req) {
          final ok =
              req.uri.path == '/me' &&
              req.headers.value('authorization') == 'Bearer good';
          req.response
            ..statusCode = ok ? 200 : 401
            ..headers.contentType = ContentType.json
            ..write(jsonEncode(ok ? {'name': 'Ana'} : {'error': 'no'}))
            ..close();
        });
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: view('http://127.0.0.1:${server.port}', token),
          ),
        );
        expect(find.text('Loading'), findsOneWidget);
        for (var i = 0; i < 50 && find.text(shown).evaluate().isEmpty; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(find.text(shown), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        // Lets the HTTP client's 15 s keep-alive timer run out.
        await tester.pump(const Duration(seconds: 20));
        Get.reset();
        await tester.runAsync(() => server.close(force: true));
      });
    }
  }
}
