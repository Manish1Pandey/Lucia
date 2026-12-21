// Verifies doc/start.md: every ```dart block in it is the exact text of a
// file in test/start/, those files compile (analyzer), and they do what the
// text around them says.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'start/step1.dart' as step1;
import 'start/step2.dart' as step2;
import 'start/step3.dart' as step3;

/// The ```dart blocks of start.md, in order.
List<String> docBlocks() {
  final text = File('../../doc/start.md').readAsStringSync();
  return RegExp(
    r'```dart\n(.*?)```',
    dotAll: true,
  ).allMatches(text).map((m) => m.group(1)!).toList();
}

/// A sample file as the doc shows it: the analyzer-only
/// `ignore_for_file` line is dropped and the test's own import of step3 is
/// the doc's import of the reader's `main.dart`.
String asShown(String path) => File(path)
    .readAsStringSync()
    .replaceFirst(RegExp(r'// ignore_for_file:.*\n'), '')
    .replaceFirst("import 'step3.dart';", "import 'package:my_app/main.dart';");

void main() {
  test('start.md shows exactly the verified sample files', () {
    final blocks = docBlocks();
    final files = [
      'test/start/step1.dart',
      'test/start/step2.dart',
      'test/start/step3.dart',
      'test/start/step4_test.dart',
    ];
    expect(blocks.length, files.length);
    for (var i = 0; i < files.length; i++) {
      expect(blocks[i], asShown(files[i]), reason: 'block ${i + 1}');
    }
    // Reads the doc and sample files from disk: VM only (the steps below
    // run in the browser too).
  }, testOn: 'vm');

  test('step 1 prints 0 then 5', () {
    final lines = <String>[];
    runZoned(
      step1.main,
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) => lines.add(line),
      ),
    );
    expect(lines, ['0', '5']);
  });

  testWidgets('step 2 shows the number and follows changes', (tester) async {
    step2.count.value = 0;
    await tester.pumpWidget(const step2.CounterApp());
    expect(find.text('Count: 0'), findsOneWidget);
    step2.count.value = 7;
    await tester.pump();
    expect(find.text('Count: 7'), findsOneWidget);
  });

  testWidgets('step 3 adds one on each tap', (tester) async {
    step3.count.value = 0;
    await tester.pumpWidget(const step3.CounterApp());
    await tester.tap(find.text('Add one'));
    await tester.tap(find.text('Add one'));
    await tester.pump();
    expect(find.text('Count: 2'), findsOneWidget);
    expect(find.byType(Text), findsNWidgets(2));
  });
}
