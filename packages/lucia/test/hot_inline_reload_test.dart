// Hot reload of inline Derived(() => ...) formulas, over a real VM service:
// the test edits a copy of test/fixtures/hot_inline_app.dart, reloads it
// with `reloadSources` (through DDS, as `flutter run` does) and runs what
// flutter_lucia runs after a reload.
// Lucia then compiles the edited literal through the VM service and gives
// the Derived its new code, with the state kept.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_exe.dart';

void main() {
  late Process app;
  late Uri service;
  late String isolateId;
  late File copy;
  final seen = <String>[];
  var read = 0;
  final lines = StreamController<String>.broadcast();

  Future<String> nextLine(bool Function(String) match) async {
    final deadline = DateTime.now().add(const Duration(minutes: 2));
    while (true) {
      while (read < seen.length) {
        final line = seen[read++];
        if (match(line)) return line;
      }
      await lines.stream.first.timeout(deadline.difference(DateTime.now()));
    }
  }

  Future<Map<String, dynamic>> rpc(
    String method, [
    Map<String, Object?> params = const {},
  ]) async {
    final socket = await WebSocket.connect(
      service.replace(scheme: 'ws', path: '${service.path}ws').toString(),
    );
    try {
      socket.add(
        jsonEncode({
          'jsonrpc': '2.0',
          'id': '1',
          'method': method,
          'params': params,
        }),
      );
      final reply = await socket
          .map((m) => jsonDecode(m as String) as Map<String, dynamic>)
          .firstWhere((m) => m['id'] == '1')
          .timeout(const Duration(seconds: 60));
      if (reply['error'] != null) throw StateError('${reply['error']}');
      return reply['result'] as Map<String, dynamic>;
    } finally {
      await socket.close();
    }
  }

  Future<String> state() async {
    app.stdin.writeln('print');
    return (await nextLine((l) => l.startsWith('STATE '))).substring(6);
  }

  // Edits the copy, hot reloads it, runs the reassemble step and waits for
  // the formulas to settle on [expected].
  Future<String> reload(String Function(String) edit, String expected) async {
    copy.writeAsStringSync(edit(copy.readAsStringSync()));
    final result = await rpc('reloadSources', {'isolateId': isolateId});
    expect(result['success'], isTrue, reason: '$result');
    app.stdin.writeln('reassemble');
    final until = DateTime.now().add(const Duration(seconds: 30));
    var now = await state();
    while (now != expected && DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      now = await state();
    }
    return now;
  }

  setUpAll(() async {
    copy =
        File(
          'test/fixtures/_hot_inline_copy_${DateTime.now().microsecondsSinceEpoch}.dart',
        )..writeAsStringSync(
          File('test/fixtures/hot_inline_app.dart').readAsStringSync(),
        );
    // `dart run` starts the Dart Development Service in front of the VM
    // service, as `flutter run` does: the app still reaches the VM service.
    app = await Process.start(dartExecutable(), [
      'run',
      '--enable-asserts',
      '--enable-vm-service=0',
      '--disable-service-auth-codes',
      copy.path,
    ]);
    app.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((
      line,
    ) {
      seen.add(line);
      lines.add(line);
    });
    app.stderr.transform(utf8.decoder).listen(stderr.write);
    final listening = await nextLine((l) => l.contains('listening on'));
    service = Uri.parse(RegExp(r'http://\S+').firstMatch(listening)![0]!);
    await nextLine((l) => l == 'READY');
    final vm = await rpc('getVM');
    isolateId = ((vm['isolates'] as List).first as Map)['id'] as String;
  });

  tearDownAll(() async {
    await app.stdin.close();
    app.kill();
    if (copy.existsSync()) copy.deleteSync();
  });

  test('edited inline formulas show at once, state kept', () async {
    // doubled, blocky, torn, total, count, shadowed, panel, shaded, twin
    expect(await state(), '10 105 4 30 5 7000 44 3 35');
    app.stdin.writeln('inc');
    expect(await state(), '12 106 5 30 6 7000 44 3 35');

    final after = await reload(
      (s) => s
          .replaceFirst('count.state * 2', 'count.state * 3')
          .replaceFirst('v + 100', 'v + 200')
          .replaceFirst('count.state - 1', 'count.state - 2')
          .replaceFirst('items.state * 10', 'items.state * 20')
          // Reads a parameter that shadows the top-level `count`: kept,
          // not recompiled to read the top-level cell (6 * 8 = 48).
          .replaceFirst('count.state * 7', 'count.state * 8')
          // Reads only `this`, next to a parameter another closure
          // captured: reloads (4 * 12 = 48).
          .replaceFirst('items.state * 11', 'items.state * 12')
          // Reads a parameter that shadows the field `items`: kept (not
          // 2000 * 4).
          .replaceFirst('items.state * 3', 'items.state * 4')
          // Reads a parameter of its own class, not `this`: kept (not
          // the field `peer`, 100 * 6).
          .replaceFirst('peer.n.state * 5', 'peer.n.state * 6')
          // A line added above every formula: they are found again anyway.
          .replaceFirst(
            'final count = Cell(5);',
            '// moved\nfinal count = Cell(5);',
          ),
      '18 206 4 60 6 7000 48 3 35',
    );
    expect(after, '18 206 4 60 6 7000 48 3 35');

    // Still following their sources after the swap.
    app.stdin.writeln('inc');
    expect(await state(), '21 207 5 60 7 7000 48 3 35');

    // A second edit of the same formulas.
    final again = await reload(
      (s) => s
          .replaceFirst('count.state * 3', 'count.state * 4')
          .replaceFirst('items.state * 20', 'items.state * 30')
          .replaceFirst('items.state * 12', 'items.state * 13'),
      '28 207 5 90 7 7000 52 3 35',
    );
    expect(again, '28 207 5 90 7 7000 52 3 35');
  });
}
