// Writes the session's report to build/scale_<app>.json.
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
      responseDataCallback: (data) async {
        if (data == null) return;
        final name = data['app'] ?? 'unknown';
        Directory('build').createSync(recursive: true);
        File('build/scale_$name.json').writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
      },
    );
