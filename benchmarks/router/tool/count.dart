// Counts code lines (non-blank, not a // comment) and `class` declarations
// in each implementation and each test file.
//   dart run tool/count.dart
// ignore_for_file: avoid_print
import 'dart:io';

final _class = RegExp(
  r'^\s*(?:(?:abstract|final|sealed|base|interface)\s+)*class\s+\w+',
);

({int lines, int classes}) count(String path) {
  var lines = 0, classes = 0;
  for (final raw in File(path).readAsLinesSync()) {
    final line = raw.trim();
    if (line.isEmpty || line.startsWith('//')) continue;
    lines++;
    if (_class.hasMatch(raw)) classes++;
  }
  return (lines: lines, classes: classes);
}

void main() {
  const files = {
    'lucia_router': ('lib/lucia_app.dart', 'test/lucia_router_test.dart'),
    'go_router': ('lib/go_app.dart', 'test/go_router_test.dart'),
    'GetX': ('lib/getx_app.dart', 'test/getx_test.dart'),
  };
  print('| | app lines | app classes | test adapter lines |');
  print('|---|---|---|---|');
  for (final MapEntry(key: name, value: (app, test)) in files.entries) {
    final a = count(app), t = count(test);
    print('| $name | ${a.lines} | ${a.classes} | ${t.lines} |');
  }
  final shared = count('test/support/harness.dart');
  print('\nshared scenarios + timing harness: ${shared.lines} lines');
}
