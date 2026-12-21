// FR-33 Queries and Sync queue tabs end to end against a real running app:
// the panel's own ServiceConnection (dart:io WebSocket transport) talks to
// the VM service of `packages/lucia/test/fixtures/query_devtools_app.dart`
// started with `dart --enable-vm-service`.
@TestOn('vm')
@Timeout(Duration(minutes: 3))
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
  late FakeWindow window;
  late DevToolsHost host;
  late ServiceConnection connection;
  var panelStarted = false;
  final seen = <String>[];
  var read = 0;
  final lines = StreamController<String>.broadcast();

  Future<String> nextLine(bool Function(String) match) async {
    final deadline = DateTime.now().add(const Duration(seconds: 90));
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
      'test/fixtures/query_devtools_app.dart',
    ], workingDirectory: lucia);
    app.stdout.transform(utf8.decoder).transform(const LineSplitter()).listen((line) {
      seen.add(line);
      lines.add(line);
    });
    app.stderr.transform(utf8.decoder).listen(stderr.write);
    final listening = await nextLine((l) => l.contains('listening on'));
    final service = Uri.parse(RegExp(r'http://\S+').firstMatch(listening)![0]!);
    await nextLine((l) => l == 'READY');

    window = FakeWindow();
    host = DevToolsHost(window)..start();
    connection = ServiceConnection(host, openTransport);
    panelStarted = true;
    final connected = Completer<void>();
    void onStatus() {
      if (connection.status.value.state == LinkState.connected && !connected.isCompleted) {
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

  test('no query or queue yet: both tabs are told so, not an error', () async {
    expect((await connection.queries()).available, isFalse);
    expect((await connection.syncQueues()).available, isFalse);
  });

  test('the queries, their keys and actions; changes reach the panel', () async {
    await send('make watch-1 get-2 fail-3 get-3');
    final list = await connection.queries();
    expect(list.available, isTrue);
    final query = list.queries.single;
    expect(query.name, 'user');
    expect(query.staleAfterMs, 30000);
    final byKey = {for (final c in query.cells) c.key: c};
    expect(byKey.keys, ['1', '2', '3']);
    expect(byKey['1']!.status, QueryStatus.fresh);
    expect(byKey['1']!.data, 'user 1');
    expect(byKey['1']!.listeners, 1);
    expect(byKey['1']!.lastFetchMs, greaterThan(0));
    expect(byKey['3']!.status, QueryStatus.error);
    expect(byKey['3']!.error, contains('user 3 is gone'));

    final changes = <void>[];
    final subscription = connection.changes.listen(changes.add);
    addTearDown(subscription.cancel);
    await connection.queryAction(QueryAction.invalidate, query: query.id, cell: byKey['1']!.id);
    await send('');
    expect(changes, isNotEmpty); // lucia:queries
    final after = await connection.queryAction(QueryAction.remove, query: query.id, cell: byKey['2']!.id);
    expect(after.queries.single.cells.map((c) => c.key), ['1', '3']);
    expect(after.queries.single.cells.first.fetches, 2);

    await expectLater(
      connection.queryAction(QueryAction.refetch, query: query.id, cell: byKey['2']!.id),
      throwsA(isA<StateError>().having((e) => e.message, 'message', contains('no longer cached'))),
    );
  });

  test('the sync queue: waiting and failed jobs; retry and discard', () async {
    await send('queue add-ok add-bad');
    var queue = (await connection.syncQueues()).queues.single;
    expect(queue.name, 'outbox');
    expect(queue.online, isFalse);
    expect(queue.pending.map((j) => j.name), ['ok', 'bad']);
    await send('online');
    queue = (await connection.syncQueues()).queues.single;
    expect(queue.pending, isEmpty);
    expect(queue.failed.single.lastError, contains('server said no'));
    await connection.syncAction(SyncAction.discardFailed, queue.id);
    await send('');
    expect((await connection.syncQueues()).queues.single.failed, isEmpty);
  });
}
