import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The rules DevTools applies when it reads an extension's config.yaml
/// (required keys, valid package name, semantic version, icon code point).
void main() {
  final file = File('../packages/lucia/extension/devtools/config.yaml');
  final config = <String, String>{
    for (final line in file.readAsLinesSync())
      if (line.trim().isNotEmpty && !line.trimLeft().startsWith('#'))
        line.substring(0, line.indexOf(':')).trim():
            line.substring(line.indexOf(':') + 1).trim().replaceAll(RegExp(r"^'|'$"), ''),
  };
  final pubspec = File('../packages/lucia/pubspec.yaml').readAsStringSync();

  test('config.yaml has the keys DevTools requires', () {
    expect(config.keys, containsAll(['name', 'issueTracker', 'version', 'materialIconCodePoint']));
    expect(config.keys.toSet().difference({'name', 'issueTracker', 'version', 'materialIconCodePoint', 'requiresConnection'}), isEmpty);
  });

  test('name is the parent package; version is semantic and matches it', () {
    expect(config['name'], matches(RegExp(r'^[a-z0-9_]+$')));
    expect(pubspec, contains('name: ${config['name']}\n'));
    expect(config['version'], matches(RegExp(
      r'^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?(\+[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?$',
    )));
    expect(pubspec, contains('version: ${config['version']}\n'));
    expect(File('pubspec.yaml').readAsStringSync(), contains('version: ${config['version']}\n'));
  });

  test('icon code point parses; the panel needs a running app', () {
    expect(int.tryParse(config['materialIconCodePoint']!), isNotNull);
    expect(config['requiresConnection'], 'true');
  });

  test('the extension depends on the Flutter SDK only', () {
    final deps = File('pubspec.yaml').readAsStringSync();
    final names = RegExp(r'^  ([a-z_]+):', multiLine: true).allMatches(deps).map((m) => m[1]).toSet();
    expect(names.difference({'sdk', 'flutter', 'flutter_test'}), isEmpty);
  });
}
