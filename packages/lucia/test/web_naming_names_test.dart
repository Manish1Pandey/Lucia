// FR-03 on the web: Lucia's frames are told apart by name there, so every
// class, mixin, extension and top-level function of the core library must
// be known to naming.dart, and so must every member of Lucia's final store
// classes (Safari and Firefox frames have no class name). Reads the
// sources, so VM only.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia/lucia.dart';
// ignore: implementation_imports
import 'package:lucia/src/core.dart' show debugCallerName;

final _type = RegExp(
  r'^(?:(?:abstract|final|base|sealed|interface|mixin)\s+)*'
  r'(?:class|mixin|enum|extension type|extension)\s+(\w+)',
);
final _function = RegExp(
  r'^[\w<>?,\s\[\]]*?\b(?:get\s+)?(\w+)(?:<[^>]*>)?\s*(?:\(|=>|\{)',
);
final _notFunction = RegExp(
  r'^(part|import|export|library|typedef|const|final|var|late|@)\b',
);

/// Names declared at the top level of the core library's sources.
({Set<String> types, Set<String> functions}) _declared() {
  final types = <String>{};
  final functions = <String>{};
  final files = [
    File('lib/src/core.dart'),
    ...Directory('lib/src/core').listSync().whereType<File>().where(
      (f) => f.path.endsWith('.dart') && !f.path.endsWith('annotations.dart'),
    ),
  ];
  for (final file in files) {
    for (final line in file.readAsLinesSync()) {
      final type = _type.firstMatch(line);
      if (type != null) {
        types.add(type.group(1)!);
        continue;
      }
      if (!RegExp('^[A-Za-z_]').hasMatch(line) || _notFunction.hasMatch(line)) {
        continue;
      }
      final function = _function.firstMatch(line);
      if (function == null) continue;
      final name = function.group(1)!;
      // `void Function()? onRunCancel(...)`: the name follows `Function`.
      if (name == 'Function') {
        final real = RegExp(r'\)\??\s+(\w+)\(').firstMatch(line);
        if (real != null) functions.add(real.group(1)!);
        continue;
      }
      if (line.split(name).first.contains('=')) continue;
      functions.add(name);
    }
  }
  return (types: types, functions: functions);
}

String _wasmTrace(String luciaFrame) =>
    '''
    at M._callerName (http://h/main.dart.wasm:wasm-function[1]:0x1)
    at M.$luciaFrame (http://h/main.dart.wasm:wasm-function[2]:0x2)
    at M.AppStore.save (http://h/main.dart.wasm:wasm-function[3]:0x3)
''';

/// The members declared in the body of class or mixin [name] in [path], as
/// dart2js names them in a Safari or Firefox frame: `add$0`, `get$length`,
/// `set$length`, `$index`, `$indexSet`, and `$set$1` for `set` (as
/// recorded in Safari).
Set<String> _jsMembers(String path, String name) {
  final lines = File(path).readAsLinesSync();
  final start = lines.indexWhere(
    (l) => RegExp('^[a-z ]*(?:class|mixin) $name\\b').hasMatch(l),
  );
  expect(start, isNot(-1), reason: '$name in $path');
  final members = <String>{};
  for (var i = start + 1; i < lines.length && lines[i] != '}'; i++) {
    final line = lines[i];
    if (!RegExp(r'^  [^ /@})]').hasMatch(line)) continue; // not a declaration
    final trimmed = line.trim();
    // A constructor (factories too: dart2js names their frames as it
    // names constructors), a field or an abstract member.
    if (trimmed.startsWith(name) || trimmed.startsWith('factory $name')) {
      continue;
    }
    if (trimmed.endsWith(';') && !trimmed.contains('=>')) continue;
    final paren = trimmed.indexOf('(');
    if (trimmed.contains(' = ') &&
        (paren < 0 || trimmed.indexOf(' = ') < paren)) {
      continue;
    }
    final operator = RegExp(r'\boperator\s*(\[\]=?)').firstMatch(trimmed);
    final getter = RegExp(r'\bget\s+(\w+)\s*(?:=>|\{)').firstMatch(trimmed);
    final setter = RegExp(r'\bset\s+(\w+)\s*\(').firstMatch(trimmed);
    final method = RegExp(r'(\w+)\s*(?:<[^>]*>)?\s*\(').firstMatch(trimmed);
    if (operator != null) {
      members.add(operator[1] == '[]' ? r'$index' : r'$indexSet');
    } else if (getter != null) {
      members.add('get\$${getter[1]}');
    } else if (setter != null) {
      members.add('set\$${setter[1]}');
    } else if (method != null) {
      final m = method[1]!;
      members.add(m == 'set' ? r'$set$1' : '$m\$0');
    }
  }
  return members;
}

String _safariTrace(String member) =>
    '''
StackTrace_current@http://h/main.dart.js:1:1
_callerName@http://h/main.dart.js:2:1
$member@http://h/main.dart.js:3:1
save\$0@http://h/main.dart.js:4:1
''';

void main() {
  test('every core type and top-level function is skipped as Lucia\'s own '
      'in web traces', () {
    // timing.dart is never between an app frame and `_callerName`: it
    // reads no name (the store method `runTask` does, and is listed) and
    // changes no store itself, so its frames sit below the app's. Leaving
    // its names out keeps every app's web build free of their strings.
    final timing = File('lib/src/core/timing.dart').readAsStringSync();
    expect(
      RegExp(r'\b(_nameNow|_traceNow|_callerName|_methodName|set|update)\(')
          .hasMatch(timing.replaceAll(RegExp(r'//[^\n]*'), '')),
      isFalse,
      reason: 'timing.dart now reads names or changes stores: list its '
          'names in _luciaNames and drop this exemption',
    );
    final (:types, :functions) = (
      types: {
        for (final t in _declared().types)
          if (!RegExp('\\b(?:class|mixin|enum) \\b$t\\b').hasMatch(timing)) t,
      },
      functions: {
        for (final f in _declared().functions)
          if (!RegExp('^\\w[\\w<>?, ]*\\b$f(?:<[^>]*>)?\\(', multiLine: true)
              .hasMatch(timing))
            f,
      },
    );
    expect(types, contains('_StoreCore'));
    expect(functions, containsAll(['batch', '_callerName', 'onRunCancel']));
    final missing = [
      for (final type in types)
        if (debugCallerName(_wasmTrace('$type.run')) != 'save') type,
      for (final function in functions)
        if (debugCallerName(_wasmTrace(function)) != 'save') function,
    ];
    expect(missing, isEmpty, reason: 'add these to _luciaNames');
  });

  test('every member of Lucia\'s final store classes is skipped as Lucia\'s '
      'own in Safari and Firefox traces', () {
    const lib = 'lib/src/core';
    final classes = <(String, String, Object)>[
      ('$lib/collections.dart', '_InPlace', ListCell<int>()),
      ('$lib/collections.dart', '_InPlace', MapCell<int, int>()),
      ('$lib/collections.dart', '_InPlaceUpdate', SetCell<int>()),
      ('$lib/collections.dart', 'ListCell', ListCell<int>()),
      ('$lib/collections.dart', 'ItemsCell', ItemsCell<int>()),
      ('$lib/collections.dart', 'SetCell', SetCell<int>()),
      ('$lib/collections.dart', 'MapCell', MapCell<int, int>()),
      ('$lib/extras.dart', 'Cell', Cell<int>(0)),
      ('$lib/queue_cell.dart', 'QueueCell', QueueCell<int>()),
      ('$lib/extras.dart', 'Mutation', Mutation<int>()),
      ('$lib/async.dart', 'AsyncCell', AsyncCell<int>()),
    ];
    final missing = <String>[];
    for (final (path, name, store) in classes) {
      final members = _jsMembers(path, name);
      expect(members, isNotEmpty, reason: name);
      for (final member in members) {
        if (debugCallerName(_safariTrace(member), store) != 'save') {
          missing.add('$name.$member');
        }
      }
    }
    expect(missing, isEmpty, reason: 'add these to the sets in naming.dart');
    // The parse sees what it should.
    expect(
      _jsMembers('$lib/collections.dart', 'ListCell'),
      containsAll([r'add$0', r'get$length', r'set$length', r'$indexSet']),
    );
  });
}
