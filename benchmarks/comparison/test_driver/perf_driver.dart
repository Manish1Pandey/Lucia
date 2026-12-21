// Writes the stress report to results/stress_<lib>.json.
import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
      responseDataCallback: (data) async {
        if (data == null) return;
        Directory('results').createSync(recursive: true);
        final name = data['out'] ?? 'stress_${data['lib']}';
        File('results/$name.json')
            .writeAsStringSync(const JsonEncoder.withIndent('  ').convert(data));
      },
    );
