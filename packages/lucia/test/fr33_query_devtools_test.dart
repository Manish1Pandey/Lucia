// FR-33 DevTools support for CachedQuery and SyncQueue, over a real VM
// service connection, as the panel uses it: `ext.lucia.queries`,
// `ext.lucia.queryAction`, `ext.lucia.syncQueues`, `ext.lucia.syncAction`
// and the `lucia:queries` / `lucia:sync` events. Also checks that an app
// registers none of it before it makes a query or a queue, and that a
// release (AOT) build carries none of it.
@TestOn('vm')
// Starting the app compiles it from source, and the release check compiles
// an AOT executable: on a busy machine that alone can take a while.
@Timeout(Duration(minutes: 4))
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'dart_exe.dart';

void main() {
  late Process app;
  late Uri service;
  // Unknown until getVM answers (getVM itself is called without one).
  String? isolateId;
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

  Future<String> send(String commands) {
    app.stdin.writeln('$commands print');
    return nextLine((l) => l.startsWith('STATE'));
  }

  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, String> params = const {},
  ]) async {
    final uri = service.replace(
      path: '${service.path}$method',
      queryParameters: {'isolateId': ?isolateId, ...params},
    );
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(uri)).close();
      final body =
          jsonDecode(await response.transform(utf8.decoder).join())
              as Map<String, dynamic>;
      if (body['error'] != null) throw StateError('${body['error']}');
      return body['result'] as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  Future<List<String>> extensions() async =>
      ((await call('getIsolate'))['extensionRPCs'] as List).cast<String>();

  setUpAll(() async {
    app = await Process.start(dartExecutable(), [
      '--enable-vm-service=0',
      '--disable-service-auth-codes',
      'test/fixtures/query_devtools_app.dart',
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
    final vm = await call('getVM');
    isolateId = ((vm['isolates'] as List).first as Map)['id'] as String;
  });

  tearDownAll(() async {
    await app.stdin.close();
    app.kill();
  });

  Future<List<Map<String, dynamic>>> queries() async =>
      ((await call('ext.lucia.queries'))['queries'] as List)
          .cast<Map<String, dynamic>>();

  Future<Map<String, Map<String, dynamic>>> cells() async => {
    for (final cell
        in ((await queries()).single['cells'] as List)
            .cast<Map<String, dynamic>>())
      cell['key'] as String: cell,
  };

  test('FR-33 an app that made no query or queue registers nothing for '
      'them', () async {
    await send('');
    final names = await extensions();
    expect(names, isNot(contains('ext.lucia.queries')));
    expect(names, isNot(contains('ext.lucia.queryAction')));
    expect(names, isNot(contains('ext.lucia.syncQueues')));
    expect(names, isNot(contains('ext.lucia.syncAction')));
  });

  test('FR-33 ext.lucia.queries lists each query with its options and keys: '
      'status, data, age, listeners, last fetch time', () async {
    expect(await send('make watch-1 get-2'), contains('1:AsyncData<String>'));
    expect(
      await extensions(),
      containsAll(['ext.lucia.queries', 'ext.lucia.queryAction']),
    );
    final query = (await queries()).single;
    expect(query['label'], 'user');
    expect(query['type'], 'CachedQuery<int, String>');
    expect(query['staleAfterMs'], 30000);
    expect(query['keepForMs'], 300000);
    expect(query.containsKey('refetchEveryMs'), isFalse);
    expect(query['id'], isA<int>());
    final byKey = await cells();
    expect(byKey.keys, ['1', '2']);
    final one = byKey['1']!;
    expect(one['status'], 'fresh');
    expect(one['hasData'], isTrue);
    expect(one['data'], 'user 1');
    expect(one['listeners'], 1);
    expect(one['fetches'], 1);
    expect(one['failures'], 0);
    expect(one['lastFetchMs'] as num, greaterThanOrEqualTo(15));
    expect(one['ageMs'] as num, greaterThanOrEqualTo(0));
    expect(one['ageMs'] as num, lessThan(30000));
    expect(one['id'], isA<int>());
    expect(byKey['2']!['listeners'], 0);
    expect(byKey['2']!['status'], 'fresh');
  });

  test('FR-33 a failed fetch shows as error with its text', () async {
    await send('fail-3 get-3');
    final three = (await cells())['3']!;
    expect(three['status'], 'error');
    expect(three['error'], contains('user 3 is gone'));
    expect(three['hasData'], isFalse);
    expect(three['failures'], 1);
  });

  test('FR-33 queryAction: invalidate refetches a followed key and marks an '
      'unfollowed one stale; refetch fetches; remove forgets', () async {
    final query = (await queries()).single;
    final id = '${query['id']}';
    var byKey = await cells();
    await call('ext.lucia.queryAction', {
      'action': 'invalidate',
      'query': id,
      'cell': '${byKey['1']!['id']}',
    });
    await call('ext.lucia.queryAction', {
      'action': 'invalidate',
      'query': id,
      'cell': '${byKey['2']!['id']}',
    });
    await send('');
    byKey = await cells();
    expect(byKey['1']!['status'], 'fresh');
    expect(byKey['1']!['fetches'], 2);
    expect(byKey['2']!['status'], 'stale');
    expect(byKey['2']!['fetches'], 1);

    final answer = await call('ext.lucia.queryAction', {
      'action': 'refetch',
      'query': id,
      'cell': '${byKey['2']!['id']}',
    });
    // The answer is the query list, with the fetch running.
    final running =
        (((answer['queries'] as List).single as Map)['cells'] as List)
            .cast<Map<String, dynamic>>()
            .firstWhere((c) => c['key'] == '2');
    expect(running['status'], 'fetching');
    expect(running['fetchingMs'], isA<int>());
    await send('');
    expect((await cells())['2']!['status'], 'fresh');

    await call('ext.lucia.queryAction', {
      'action': 'remove',
      'query': id,
      'cell': '${byKey['2']!['id']}',
    });
    expect((await cells()).keys, ['1', '3']);
  });

  test('FR-33 queryAction on a whole query, and refetchStale', () async {
    final id = '${(await queries()).single['id']}';
    await call('ext.lucia.queryAction', {'action': 'refetch', 'query': id});
    await send('');
    expect((await cells())['1']!['fetches'], 3);
    await call('ext.lucia.queryAction', {'action': 'invalidate', 'query': id});
    await send('');
    // Followed: fetched again at once; it ends fresh.
    expect((await cells())['1']!['status'], 'fresh');
    expect((await cells())['1']!['fetches'], 4);
    await call('ext.lucia.queryAction', {'action': 'refetchStale'});
    await send('');
    expect((await cells())['1']!['fetches'], 4); // fresh: not fetched
  });

  test('FR-33 a bad query action is an error, not a crash', () async {
    expect(
      () => call('ext.lucia.queryAction', {'action': 'remove', 'query': '1'}),
      throwsA(isA<StateError>()),
    );
    final id = '${(await queries()).single['id']}';
    expect(
      () => call('ext.lucia.queryAction', {'action': 'explode', 'query': id}),
      throwsA(isA<StateError>()),
    );
    expect(
      () => call('ext.lucia.queryAction', {
        'action': 'refetch',
        'query': id,
        'cell': '12345',
      }),
      throwsA(isA<StateError>()),
    );
    expect(await send(''), contains('1:AsyncData<String>'));
  });

  test('FR-33 query changes are pushed as lucia:queries events once the '
      'panel has asked', () async {
    final socket = await WebSocket.connect(
      service.replace(scheme: 'ws', path: '${service.path}ws').toString(),
    );
    addTearDown(socket.close);
    final got = Completer<void>();
    socket.listen((message) {
      final json = jsonDecode(message as String) as Map<String, dynamic>;
      final event = (json['params'] as Map?)?['event'] as Map?;
      if (event?['extensionKind'] == 'lucia:queries' && !got.isCompleted) {
        got.complete();
      }
    });
    socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': '1',
        'method': 'streamListen',
        'params': {'streamId': 'Extension'},
      }),
    );
    await Future<void>.delayed(const Duration(milliseconds: 300));
    await send('get-4');
    await got.future.timeout(const Duration(seconds: 10));
  });

  test('FR-33 ext.lucia.syncQueues lists pending and failed jobs; '
      'syncAction flushes, retries and discards', () async {
    await send('queue add-ok add-bad');
    expect(
      await extensions(),
      containsAll(['ext.lucia.syncQueues', 'ext.lucia.syncAction']),
    );
    Future<Map<String, dynamic>> outbox() async =>
        ((await call('ext.lucia.syncQueues'))['queues'] as List).single
            as Map<String, dynamic>;
    var queue = await outbox();
    expect(queue['label'], 'outbox');
    expect(queue['key'], 'lucia.syncQueue');
    expect(queue['online'], isFalse);
    expect(queue['syncing'], isFalse);
    expect(queue['maxAttempts'], 1);
    final pending = (queue['pending'] as List).cast<Map<String, dynamic>>();
    expect(pending.map((j) => j['name']), ['ok', 'bad']);
    expect(pending.first['data'], '{"n":1}');
    expect(pending.first['attempts'], 0);
    expect(queue['failed'], isEmpty);

    // Offline: a flush sends nothing.
    final id = '${queue['id']}';
    await call('ext.lucia.syncAction', {'action': 'flush', 'queue': id});
    await send('');
    expect((await outbox())['pending'], hasLength(2));

    await send('online');
    queue = await outbox();
    expect(queue['online'], isTrue);
    expect(queue['pending'], isEmpty);
    final failed = (queue['failed'] as List).cast<Map<String, dynamic>>();
    expect(failed.single['name'], 'bad');
    expect(failed.single['attempts'], 1);
    expect(failed.single['lastError'], contains('server said no'));

    await call('ext.lucia.syncAction', {'action': 'retryFailed', 'queue': id});
    await send('');
    queue = await outbox();
    expect(queue['pending'], isEmpty);
    expect(((queue['failed'] as List).single as Map)['attempts'], 1); // again

    await call('ext.lucia.syncAction', {
      'action': 'discardFailed',
      'queue': id,
    });
    await send('');
    expect((await outbox())['failed'], isEmpty);

    expect(
      () => call('ext.lucia.syncAction', {'action': 'flush', 'queue': '1'}),
      throwsA(isA<StateError>()),
    );
  });

  test('FR-33 a release (AOT) build carries none of the query and queue '
      'DevTools support', () async {
    final dir = await Directory.systemTemp.createTemp('lucia_query_release');
    addTearDown(() => dir.delete(recursive: true));
    final exe = '${dir.path}/app${Platform.isWindows ? '.exe' : ''}';
    final result = await Process.run(dartExecutable(), [
      'compile',
      'exe',
      'test/fixtures/query_devtools_app.dart',
      '-o',
      exe,
    ]);
    expect(result.exitCode, 0, reason: '${result.stdout}${result.stderr}');
    final run = await Process.run(exe, ['release']);
    expect('${run.stdout}'.trim(), 'done user 1 0');
    final bytes = latin1.decode(await File(exe).readAsBytes());
    for (final text in [
      'queryAction',
      'lucia:queries',
      'lucia.queryStats',
      'syncQueues',
      'syncAction',
      'lucia:sync',
      'lucia.syncHooked',
    ]) {
      expect(bytes.contains(text), isFalse, reason: '"$text" in release');
    }
  });
}
