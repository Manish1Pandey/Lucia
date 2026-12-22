// Counts setup code between `// setup:begin` and `// setup:end`:
// non-blank, non-comment lines, and declared classes/mixins.
// Run: dart run tool/count_setup.dart
import 'dart:io';

const options = {
  'lucia': ['lucia_stack.dart'],
  'lucia + Crashlytics adapter (extra)': ['lucia_crashlytics_adapter.dart'],
  'bloc+logger': ['bloc_logger_stack.dart'],
  'bloc+talker': ['bloc_talker_stack.dart', 'talker_common.dart'],
  'riverpod+logging': ['riverpod_logging_stack.dart', 'riverpod_app.dart'],
  'riverpod+talker': [
    'riverpod_talker_stack.dart',
    'talker_common.dart',
    'riverpod_app.dart',
  ],
  'getx': ['getx_stack.dart'],
  'bloc+sentry': ['bloc_sentry_stack.dart'],
  'bloc+crashlytics': ['bloc_crashlytics_stack.dart'],
  'provider+logging': ['provider_stack.dart', 'logging_common.dart'],
  'mobx+logging': ['mobx_stack.dart', 'logging_common.dart'],
  'signals+logging': ['signals_stack.dart', 'logging_common.dart'],
  'redux+logging': ['redux_stack.dart', 'logging_common.dart'],
};

final _decl = RegExp(r'^\s*(abstract |final |base |sealed |interface )*(class|mixin) ');

(int, int) count(String file) {
  var inside = false;
  var lines = 0;
  var classes = 0;
  for (final raw in File('lib/stacks/$file').readAsLinesSync()) {
    final l = raw.trim();
    if (l == '// setup:begin') inside = true;
    if (l == '// setup:end') inside = false;
    if (!inside || l.isEmpty || l.startsWith('//')) continue;
    lines++;
    if (_decl.hasMatch(raw)) classes++;
  }
  return (lines, classes);
}

void main() {
  final rows = [
    '| Option | setup lines | classes/mixins |',
    '|---|---:|---:|',
  ];
  options.forEach((name, files) {
    var l = 0, c = 0;
    for (final f in files) {
      final (a, b) = count(f);
      l += a;
      c += b;
    }
    rows.add('| $name | $l | $c |');
  });
  final table = rows.join('\n');
  stdout.writeln(table);
  Directory('results').createSync();
  File('results/setup_lines.md').writeAsStringSync('$table\n');
}
