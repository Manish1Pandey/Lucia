// Release builds: the production default logger writes nowhere, so Lucia's
// own code skips it until the app sets up logging, crash reporting, an
// observer or another environment. Each setup still gets what it asked
// for. Compiles one AOT executable (VM only).
@TestOn('vm')
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_exe.dart';

void main() {
  late Directory dir;
  late String exe;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('lucia_release');
    exe = '${dir.path}/app${Platform.isWindows ? '.exe' : ''}';
    final result = await Process.run(dartExecutable(), [
      'compile',
      'exe',
      'test/fixtures/release_logging_app.dart',
      '-o',
      exe,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
  });

  tearDownAll(() => dir.delete(recursive: true));

  Future<List<String>> run(String mode) async {
    final result = await Process.run(exe, [mode]);
    expect(result.exitCode, 0, reason: '${result.stderr}');
    return [
      for (final line in '${result.stdout}'.split('\n'))
        if (line.trim().isNotEmpty) line.trim(),
    ];
  }

  test('nothing set up: nothing is printed, the app runs as usual', () async {
    expect(await run('plain'), ['caught', 'state 1']);
  });

  test('crash reporting gets store errors', () async {
    expect(await run('crashes'), [
      'crash Cart.fail failed',
      'caught',
      'state 1',
    ]);
  });

  test('crash reports carry earlier store errors as breadcrumbs', () async {
    expect(await run('crumbs'), [
      'crumbs [fail failed]',
      'crumbs [fail failed, fail failed]',
      'caught',
      'state 1',
    ]);
  });

  test('staging set at run time prints the error line', () async {
    final lines = await run('staging');
    expect(
      lines.where((l) => l.contains('ERROR') && l.contains('[Cart]')),
      hasLength(1),
    );
    expect(lines, containsAll(['caught', 'state 1']));
  });

  test('a sink the app adds gets the error line', () async {
    expect(await run('logger'), ['sink fail failed', 'caught', 'state 1']);
  });

  test('an observer hears changes', () async {
    expect(await run('observer'), contains('observer add'));
  });
}
