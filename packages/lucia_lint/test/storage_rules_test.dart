// lucia_storage_after_run_app, with the shared stand-ins plus `Lucia` and
// `runApp` (added here so support.dart stays as it is).
import 'package:analyzer_testing/analysis_rule/analysis_rule.dart';
import 'package:lucia_lint/main.dart';
import 'package:test/test.dart';

import 'support.dart';

class _StorageRuleTest extends AnalysisRuleTest {
  @override
  void setUp() {
    rule = StorageAfterRunApp();
    newPackage('lucia').addFile(
      'lib/lucia.dart',
      '$luciaMock\nabstract final class Lucia {\n'
          '  static Object? storage;\n  static Object? other;\n}\n',
    );
    newPackage(
      'flutter',
    ).addFile('lib/widgets.dart', '$flutterMock\nvoid runApp(Widget app) {}\n');
    newPackage('flutter_lucia')
        .addFile('lib/flutter_lucia.dart', flutterLuciaMock);
    super.setUp();
  }
}

const _source = r'''
import 'package:flutter/widgets.dart';
import 'package:flutter_lucia/flutter_lucia.dart';
Future<Object> open() async => Object();
void runAppLocal(Object o) {}
Future<void> good() async {
  Lucia.storage = await open();
  runApp(const SizedBox());
}
Future<void> bad() async {
  runApp(const SizedBox());
  Lucia.storage = await open();
}
void nested(bool debug) {
  runApp(const SizedBox());
  if (debug) {
    Lucia.storage = 1;
  }
}
void later() {
  runApp(const SizedBox());
  void Function() f = () { Lucia.storage = 2; };
}
Future<void> fine() async {
  runAppLocal(1);
  Lucia.other = 1;
  runApp(const SizedBox());
  Lucia.other = 2;
}
''';

void main() {
  test('flags Lucia.storage set after runApp in the same body', () async {
    final t = _StorageRuleTest()..setUp();
    try {
      await t.assertDiagnostics(_source, [
        t.lint(
          at(_source, 'Lucia.storage = await open();\n}\nvoid nested'),
          'Lucia.storage = await open()'.length,
        ),
        t.lint(at(_source, 'Lucia.storage = 1'), 'Lucia.storage = 1'.length),
      ]);
    } finally {
      await t.tearDown();
    }
  });
}
