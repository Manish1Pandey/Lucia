// Guards the core `part` library against accidental private-name
// shadowing (the `_version` bug): a private member of a class or mixin
// with the same name as a private member of a supertype, an applied mixin
// or an implemented interface, when it is not a deliberate `@override`;
// an extension member with the name of a member of a related class or
// extension; a top-level private name that is also a member name.
//
// Plain text scanning with dart:io (no analyzer): comments and strings are
// removed, then only the text at brace depth 0 of each body is read.
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Removes comments and string contents, crudely but enough for this code.
String _strip(String s) => s
    .replaceAll(RegExp(r'//[^\n]*'), '')
    .replaceAll(RegExp(r'/\*.*?\*/', dotAll: true), '')
    .replaceAll(RegExp(r"r?'''.*?'''", dotAll: true), '""')
    .replaceAll(RegExp(r'r?""".*?"""', dotAll: true), '""')
    .replaceAll(RegExp(r"'(?:\\.|[^'\\\n])*'"), "''")
    .replaceAll(RegExp(r'"(?:\\.|[^"\\\n])*"'), '""');

/// The text of [body] at depth 0: a `(` stays as `(`, a `{` becomes `;`,
/// and everything inside brackets is dropped.
String _depthZero(String body) {
  final out = StringBuffer();
  var depth = 0;
  for (var i = 0; i < body.length; i++) {
    final c = body[i];
    if (c == '{' || c == '(') {
      if (depth == 0) out.write(c == '(' ? '(' : ';');
      depth++;
    } else if (c == '}' || c == ')') {
      depth--;
    } else if (depth == 0) {
      out.write(c);
    }
  }
  return out.toString();
}

final _arrowBody = RegExp(r'=>[^;]*;');
final _memberDecl = RegExp(
  r'(?:^|;)\s*(?:@\w+\s+)*(?:static\s+|late\s+|final\s+|const\s+|var\s+'
  r'|external\s+)*(?:[\w$]+(?:<[^;]*?>)?\??\s+)?(_[a-z]\w*)\s*(?:[=;,(]|$)',
  multiLine: true,
);
final _accessorDecl = RegExp(r'\b(?:get|set)\s+(_[a-z]\w*)');
final _topDecl = RegExp(
  r'(?:^|;)\s*(?:@\w+\s+)*(?:const\s+|final\s+|late\s+|var\s+)*'
  r'(?:[\w$]+(?:<[^;]*?>)?\??\s+)?(?:get\s+)?(_[a-z]\w*)\s*(?:[=;(]|$)',
  multiLine: true,
);
final _header = RegExp(
  r'^((?:abstract |base |final |sealed |interface |mixin )*)'
  r'(class|mixin|extension) (\w+)(<[^{]*?>)?([^{]*)\{',
  multiLine: true,
);

/// Whether the declaration of the name at [at] in [text] carries
/// `@override` (annotations sit between the previous `;` and the name).
bool _isOverride(String text, int at) {
  final start = text.lastIndexOf(';', at - 1) + 1;
  return text.substring(start, at).contains('@override');
}

/// Private member names of a body, each mapped to whether every
/// declaration of it is marked `@override`.
Map<String, bool> _members(String top) {
  final members = <String, bool>{};
  void add(String text, RegExpMatch m) {
    final name = m.group(1)!;
    final at = m.start + m.group(0)!.lastIndexOf(name);
    final override = _isOverride(text, at);
    members[name] = (members[name] ?? true) && override;
  }

  final noArrows = top.replaceAll(_arrowBody, ';');
  for (final m in _memberDecl.allMatches(noArrows)) {
    add(noArrows, m);
  }
  for (final m in _accessorDecl.allMatches(top)) {
    add(top, m);
  }
  return members;
}

class _Type {
  _Type(this.file, this.members, this.supers);
  final String file;
  final Map<String, bool> members;
  final List<String> supers;
}

class _Extension {
  _Extension(this.file, this.members, this.on);
  final String file;
  final Map<String, bool> members;
  final String? on;
}

void main() {
  test('the core part library has no accidental private-name shadowing', () {
    final library = File('lib/src/core.dart');
    final parts = [
      for (final m in RegExp(
        r'''^part\s+'([^']+)'\s*;''',
        multiLine: true,
      ).allMatches(library.readAsStringSync()))
        File('lib/src/${m.group(1)}'),
    ];
    expect(parts, isNotEmpty);
    final (:types, :problems, :overrides) = _scan({
      for (final file in [library, ...parts])
        file.path.split('/').last: file.readAsStringSync(),
    });
    expect(types, greaterThan(50), reason: 'the scan found the types');
    expect(problems, isEmpty, reason: problems.join('\n'));
    // The deliberate overrides (`_ensureFresh`, `_ownerVersion`, ...) were
    // seen, so the scan still reads the code.
    expect(overrides, greaterThan(10));
  });

  test('the scan catches each kind of shadowing', () {
    final (:types, :problems, :overrides) = _scan({
      'a.dart': '''
abstract class _Base {
  int _version = 0;
  void _hook() {}
  void _kept() {}
}
mixin _Counting on _Base {
  int _version = 1; // hides _Base._version
}
final class Thing extends _Base with _Counting {
  @override
  void _kept() {}
  void _hook() {} // no @override
}
extension _Extra on _Base {
  void _kept() {}
}
int _thingCount = 0;
class Other { int get _thingCount => 1; }
''',
    });
    expect(types, 4);
    expect(overrides, 1);
    expect(problems, hasLength(5), reason: problems.join('\n'));
    expect(
      problems.join('\n'),
      allOf(
        contains('_Counting._version'),
        contains('Thing._hook'),
        contains('extension _Extra._kept'),
        contains('top-level _thingCount'),
      ),
    );
  });
}

/// Scans [files] (name to source) of one library.
({int types, List<String> problems, int overrides}) _scan(
  Map<String, String> files,
) {
  final sources = {
    for (final MapEntry(:key, :value) in files.entries) key: _strip(value),
  };
  final types = <String, _Type>{};
  final extensions = <String, _Extension>{};
  final tops = <String>{};
  for (final MapEntry(key: file, value: s) in sources.entries) {
    for (final m in _header.allMatches(s)) {
      final name = m.group(3)!;
      final kind = m.group(2)!;
      var rest = m.group(5)!;
      var depth = 1;
      var j = m.end;
      while (depth > 0 && j < s.length) {
        final c = s[j];
        if (c == '{') depth++;
        if (c == '}') depth--;
        j++;
      }
      final members = _members(_depthZero(s.substring(m.end, j - 1)));
      if (kind == 'extension') {
        final on = RegExp(r'\bon\s+(\w+)').firstMatch(rest)?.group(1);
        extensions[name] = _Extension(file, members, on);
        continue;
      }
      rest = rest.replaceAll(RegExp(r'<[^<>]*>'), '');
      rest = rest.replaceAll(RegExp(r'<[^<>]*>'), '');
      final supers = <String>[];
      for (final keyword in ['extends', 'on', 'with', 'implements']) {
        final clause = RegExp(
          '\\b$keyword\\s+(.*?)(?=\\b(?:extends|on|with|implements)\\b|\$)',
        ).firstMatch(rest);
        if (clause != null) {
          supers.addAll(
            RegExp(r'\w+').allMatches(clause.group(1)!).map((x) => x[0]!),
          );
        }
      }
      types[name] = _Type(file, members, supers);
    }
    final top = _depthZero(s).replaceAll(_arrowBody, ';');
    tops.addAll(_topDecl.allMatches(top).map((m) => m.group(1)!));
  }

  Set<String> ancestors(String name, [Set<String>? seen]) {
    seen ??= {};
    for (final parent in types[name]?.supers ?? const <String>[]) {
      if (types.containsKey(parent) && seen.add(parent)) {
        ancestors(parent, seen);
      }
    }
    return seen;
  }

  bool related(String a, String b) =>
      a == b || ancestors(a).contains(b) || ancestors(b).contains(a);

  final problems = <String>[];
  var checkedOverrides = 0;
  for (final MapEntry(key: name, value: type) in types.entries) {
    for (final ancestor in ancestors(name)) {
      final base = types[ancestor]!.members;
      for (final MapEntry(key: member, value: override)
          in type.members.entries) {
        if (!base.containsKey(member)) continue;
        if (override) {
          checkedOverrides++;
        } else {
          problems.add(
            '$name.$member (${type.file}) hides $ancestor.$member '
            '(${types[ancestor]!.file}) without @override',
          );
        }
      }
    }
  }
  final extensionList = extensions.entries.toList();
  for (final (i, MapEntry(key: name, value: ext)) in extensionList.indexed) {
    final on = ext.on;
    if (on == null) continue;
    for (final MapEntry(key: typeName, value: type) in types.entries) {
      if (!related(typeName, on)) continue;
      for (final member in ext.members.keys) {
        if (type.members.containsKey(member)) {
          problems.add(
            'extension $name.$member (${ext.file}) is hidden by '
            '$typeName.$member (${type.file})',
          );
        }
      }
    }
    for (final MapEntry(key: other, value: ext2) in extensionList.take(i)) {
      final on2 = ext2.on;
      if (on2 == null || !related(on, on2)) continue;
      for (final member in ext.members.keys) {
        if (ext2.members.containsKey(member)) {
          problems.add('extensions $name and $other both declare $member');
        }
      }
    }
  }
  final memberOwners = <String, List<String>>{};
  for (final MapEntry(key: name, value: type) in types.entries) {
    for (final member in type.members.keys) {
      (memberOwners[member] ??= []).add(name);
    }
  }
  for (final MapEntry(key: name, value: ext) in extensions.entries) {
    for (final member in ext.members.keys) {
      (memberOwners[member] ??= []).add('extension $name');
    }
  }
  for (final top in tops) {
    final owners = memberOwners[top];
    if (owners != null) {
      problems.add('top-level $top has the name of a member of $owners');
    }
  }

  return (types: types.length, problems: problems, overrides: checkedOverrides);
}
