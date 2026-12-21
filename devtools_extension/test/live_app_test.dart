// FR-33 end to end against a real running app: the panel's own connection
// code (ServiceConnection, StoreFinder, the dart:io WebSocket transport)
// talks to the VM service of `packages/lucia/test/fixtures/devtools_app.dart`
// started with `dart --enable-vm-service`. Every store there is made before
// the panel connects; the app keeps no store registry.
@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:lucia_devtools_extension/src/connection.dart';
import 'package:lucia_devtools_extension/src/host/host.dart';
import 'package:lucia_devtools_extension/src/model.dart';
import 'package:lucia_devtools_extension/src/service_connection.dart';
import 'package:lucia_devtools_extension/src/vm/transport.dart';

import 'host_test.dart' show FakeWindow;

/// The `dart` executable: under `flutter test` the running executable is
/// the Flutter tester, which must not be started as `dart`.
String _dart() {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root != null && root.isNotEmpty) return '$root/bin/dart';
  final exe = Platform.resolvedExecutable;
  final cache = exe.indexOf(
    '${Platform.pathSeparator}bin'
    '${Platform.pathSeparator}cache${Platform.pathSeparator}',
  );
  if (cache >= 0) return '${exe.substring(0, cache)}/bin/dart';
  return exe;
}

void main() {
  late Process app;
  late Uri service;
  late FakeWindow window;
  late DevToolsHost host;
  late ServiceConnection connection;
  var panelStarted = false;
  // Every line the app printed, read in order: a line printed before
  // anyone waits for it (READY right after the VM service line) is kept.
  final seen = <String>[];
  var read = 0;
  final lines = StreamController<String>.broadcast();

  Future<String> nextLine(bool Function(String) match) async {
    final deadline = DateTime.now().add(const Duration(seconds: 60));
    while (true) {
      while (read < seen.length) {
        final line = seen[read++];
        if (match(line)) return line;
      }
      await lines.stream.first.timeout(deadline.difference(DateTime.now()));
    }
  }

  Future<void> send(String commands) async {
    app.stdin.writeln('$commands print');
    await nextLine((l) => l.startsWith('STATE'));
  }

  setUpAll(() async {
    final lucia = Directory('../packages/lucia').absolute.path;
    app = await Process.start(_dart(), [
      '--enable-vm-service=0',
      '--disable-service-auth-codes',
      'test/fixtures/devtools_app.dart',
    ], workingDirectory: lucia);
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

    window = FakeWindow();
    host = DevToolsHost(window)..start();
    connection = ServiceConnection(host, openTransport);
    panelStarted = true;
    final connected = Completer<void>();
    void onStatus() {
      if (connection.status.value.state == LinkState.connected &&
          !connected.isCompleted) {
        connected.complete();
      }
    }

    connection.status.addListener(onStatus);
    window.receive({
      'type': 'vmServiceConnection',
      'data': {'uri': '$service'},
    });
    await connected.future.timeout(const Duration(seconds: 30));
    connection.status.removeListener(onStatus);
  });

  tearDownAll(() async {
    if (panelStarted) {
      await connection.dispose();
      host.dispose();
    }
    await app.stdin.close();
    app.kill();
    await app.exitCode;
  });

  Map<String, StoreInfo> byName(StoreList list) => {
    for (final s in list.stores) s.label ?? s.type: s,
  };

  test(
    'lists the stores the app made before the panel connected, with state and labels',
    () async {
      final list = await connection.stores();
      expect(list.complete, isTrue);
      final stores = byName(list);
      expect(
        stores.keys,
        containsAll(['CounterStore', 'name', 'count', 'ids']),
      );
      expect(stores['CounterStore']!.state, 0);
      expect(stores['CounterStore']!.label, isNull);
      expect(stores['name']!.type, 'NameStore');
      expect(stores['name']!.state, 'ana');
      expect(stores['count']!.type, 'Cell<int>');
      expect(stores['count']!.state, 5);
      expect(stores['ids']!.type, 'ListCell<int>');
      expect(stores['ids']!.state, [1]);
    },
  );

  test('stores made later appear; disposed ones leave', () async {
    await send('late temp');
    expect(
      byName(await connection.stores()).keys,
      containsAll(['LateStore', 'TempStore']),
    );
    await send('dispose-temp');
    expect(
      byName(await connection.stores()).keys,
      isNot(contains('TempStore')),
    );
  });

  test('a long store list (1000 more cells) is read in full', () async {
    await send('many');
    final list = await connection.stores();
    expect(list.stores.where((s) => s.type == 'Cell<int>'), hasLength(1001));
  });

  test('the timeline names a Cell change from app code set / update', () async {
    await connection.enable();
    await send('inc cell-set cell-update');
    final log = await connection.log();
    expect(log.entries.map((e) => '${e.store}.${e.method}'), [
      'CounterStore.increment',
      'Cell<int>.set',
      'Cell<int>.update',
    ]);
    final ids = {for (final s in (await connection.stores()).stores) s.id};
    expect(log.entries.map((e) => e.storeId), everyElement(isIn(ids)));
  });
}
