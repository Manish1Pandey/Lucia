// FR-36: every ```dart block in the docs is a complete file that compiles
// without errors or warnings, and blocks that define tests pass.
// VM only: it reads the docs from disk and runs `dart analyze` and
// `flutter test` as processes.
@TestOn('vm')
@Timeout(Duration(minutes: 10))
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Doc files, relative to this package.
const _docs = [
  '../../README.md',
  '../../doc/guide.md',
  '../../doc/cookbook.md',
  '../../doc/migrating-from-bloc.md',
  '../../doc/migrate_from_getx.md',
  '../../doc/migrate_from_riverpod.md',
  '../../doc/migrate_from_provider.md',
  '../../doc/migrate_from_mobx.md',
  '../../doc/services.md',
  '../../doc/network.md',
  '../../doc/routing.md',
  '../../doc/migrate_from_grpc.md',
  '../lucia/README.md',
  '../flutter_lucia/README.md',
  '../lucia_test/README.md',
  '../lucia_net/README.md',
  '../lucia_grpc/README.md',
  '../lucia_router/README.md',
  '../lucia_paths/README.md',
  '../lucia_lint/README.md',
];

final _block = RegExp(r'```dart\n([\s\S]*?)```');

void main() {
  final flutterRoot = Platform.environment['FLUTTER_ROOT'];
  final flutter = flutterRoot == null ? 'flutter' : '$flutterRoot/bin/flutter';
  final dart = flutterRoot == null ? 'dart' : '$flutterRoot/bin/dart';
  // Outside test/, so a full `flutter test` run never discovers (and
  // races with) the generated snippet tests while this file rewrites them.
  final dir = Directory('tool/_doc_snippets');
  final sources = <String, String>{}; // file name -> doc location

  setUpAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
    dir.createSync(recursive: true);
    // The lucia_grpc docs import protoc output as apps do
    // (`src/generated/helloworld.pb.dart`): a stand-in with the same API.
    for (final at in ['src/generated', 'test/src/generated']) {
      File('${dir.path}/$at/helloworld.pb.dart')
        ..createSync(recursive: true)
        ..writeAsStringSync(_helloworldPb);
    }
    for (final doc in _docs) {
      final text = File(doc).readAsStringSync();
      var n = 0;
      for (final match in _block.allMatches(text)) {
        n++;
        final code = match[1]!;
        final line = '\n'.allMatches(text.substring(0, match.start)).length + 1;
        final isTest =
            code.contains('void main()') &&
            RegExp(r'\b(storeTest|testWidgets|test)\s*[<(]').hasMatch(code);
        final name =
            '${doc.replaceAll('../', '').replaceAll(RegExp(r'\W'), '_')}'
            '_$n${isTest ? '_test' : ''}.dart';
        // Test snippets go in a `test` folder, as in an app: the analyzer
        // then allows @visibleForTesting members (Scope.override, ...).
        File(
          '${dir.path}/${isTest ? 'test/' : ''}$name',
        ).createSync(recursive: true);
        File(
          '${dir.path}/${isTest ? 'test/' : ''}$name',
        ).writeAsStringSync(code);
        sources[name] = '$doc:$line';
      }
    }
  });

  tearDownAll(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  test('FR-36 every doc snippet compiles (no errors or warnings)', () async {
    expect(sources, isNotEmpty);
    final result = await Process.run(dart, [
      'analyze',
      '--format=machine',
      dir.path,
    ]);
    final problems = '${result.stdout}${result.stderr}'
        .split('\n')
        .where((l) => l.startsWith('ERROR|') || l.startsWith('WARNING|'))
        .map((l) {
          final parts = l.split('|');
          final file = parts[3].split('/').last;
          return '${sources[file]} (snippet line ${parts[4]}): ${parts[7]}';
        })
        .toList();
    expect(problems, isEmpty, reason: problems.join('\n'));
  });

  test('FR-36 doc snippets that define tests pass', () async {
    final tests = sources.keys.where((f) => f.endsWith('_test.dart')).toList();
    expect(tests, isNotEmpty);
    final result = await Process.run(flutter, [
      'test',
      for (final f in tests) '${dir.path}/test/$f',
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}\n${result.stderr}');
  });
}

/// A stand-in for `protoc --dart_out` output of helloworld.proto: the same
/// members the docs use (`HelloRequest()..name`, `writeToBuffer()`,
/// `HelloReply.fromBuffer`, `.message`, value equality), proto3 wire format.
const _helloworldPb = r'''
import 'dart:convert';

List<int> _field1(String s) {
  final b = utf8.encode(s);
  if (b.isEmpty) return const [];
  final out = <int>[0x0a];
  var n = b.length;
  while (n >= 0x80) {
    out.add((n & 0x7f) | 0x80);
    n >>= 7;
  }
  return out
    ..add(n)
    ..addAll(b);
}

String _read1(List<int> b) {
  var at = 0;
  while (at < b.length) {
    final tag = b[at++];
    var n = 0, shift = 0;
    while (true) {
      final x = b[at++];
      n |= (x & 0x7f) << shift;
      if (x < 0x80) break;
      shift += 7;
    }
    if (tag == 0x0a) return utf8.decode(b.sublist(at, at + n));
    at += n;
  }
  return '';
}

class HelloRequest {
  HelloRequest();
  factory HelloRequest.fromBuffer(List<int> b) =>
      HelloRequest()..name = _read1(b);
  String name = '';
  List<int> writeToBuffer() => _field1(name);
  @override
  bool operator ==(Object other) => other is HelloRequest && other.name == name;
  @override
  int get hashCode => name.hashCode;
}

class HelloReply {
  HelloReply();
  factory HelloReply.fromBuffer(List<int> b) => HelloReply()..message = _read1(b);
  String message = '';
  List<int> writeToBuffer() => _field1(message);
  @override
  bool operator ==(Object other) => other is HelloReply && other.message == message;
  @override
  int get hashCode => message.hashCode;
}
''';
